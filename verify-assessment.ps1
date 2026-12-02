$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot

function Invoke-Docker {
    $dockerArgs = $args
    & docker @dockerArgs
    if ($LASTEXITCODE -ne 0) { throw "docker $($dockerArgs -join ' ') failed with exit code $LASTEXITCODE" }
}

function Invoke-Api {
    param(
        [Parameter(Mandatory=$true)][string]$Path,
        [Parameter(Mandatory=$true)][Microsoft.PowerShell.Commands.WebRequestSession]$Session,
        [string]$Method = 'GET',
        [object]$Data,
        [string]$Csrf,
        [int]$TimeoutSec = 15
    )
    $request = @{ Uri = "http://localhost:8080$Path"; Method = $Method; WebSession = $Session; TimeoutSec = $TimeoutSec }
    if ($null -ne $Data) { $request.ContentType = 'application/json'; $request.Body = $Data | ConvertTo-Json -Depth 8 -Compress }
    if ($Csrf) { $request.Headers = @{ 'X-CSRF-Token' = $Csrf } }
    Invoke-RestMethod @request
}

function Invoke-MySqlSql {
    param([Parameter(Mandatory=$true)][string]$Sql)
    $encodedSql = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($Sql))
    $containerCommand = 'echo ' + $encodedSql + ' | base64 -d | MYSQL_PWD="$MYSQL_ROOT_PASSWORD" mysql -uroot task_manager'
    Invoke-Docker compose exec -T db sh -lc $containerCommand
}

function Assert-ExpectedStatus {
    param([scriptblock]$Action,[int]$Expected,[string]$Label)
    try { & $Action | Out-Null; throw "$Label`: expected HTTP $Expected but the request succeeded." }
    catch {
        $response = $_.Exception.Response
        if ($null -eq $response -or [int]$response.StatusCode -ne $Expected) { throw }
        Write-Host "PASS $Label (HTTP $Expected)"
    }
}

if (-not (Test-Path .env)) { throw 'Copy .env.example to .env and set the database/JWT secrets first.' }
Write-Host 'Building and starting Docker services...'
Invoke-Docker compose up --build -d

$sessionA = New-Object Microsoft.PowerShell.Commands.WebRequestSession
$sessionB = New-Object Microsoft.PowerShell.Commands.WebRequestSession
$duplicateSession = New-Object Microsoft.PowerShell.Commands.WebRequestSession
$invalidLoginSession = New-Object Microsoft.PowerShell.Commands.WebRequestSession
$suffix = [guid]::NewGuid().ToString('N').Substring(0,10)
$emailA = "verify-a-$suffix@example.test"
$emailB = "verify-b-$suffix@example.test"
$password = "GoQiTest-$suffix!234"
$userAId = $null
$userBId = $null

try {
    $ready = $false
    for ($i=0; $i -lt 30; $i++) {
        try { $null = Invoke-Api -Path '/api/auth/me' -Session $sessionA; $ready=$true; break }
        catch { Start-Sleep -Seconds 2 }
    }
    if (-not $ready) { throw 'API did not become ready at http://localhost:8080.' }

    Assert-ExpectedStatus -Label 'Unauthenticated task listing is rejected' -Expected 401 -Action {
        Invoke-Api -Path '/api/tasks' -Session (New-Object Microsoft.PowerShell.Commands.WebRequestSession)
    }
    Assert-ExpectedStatus -Label 'Malformed JSON body is rejected' -Expected 400 -Action {
        Invoke-RestMethod -Uri 'http://localhost:8080/api/auth/login' -Method POST -ContentType 'application/json' -Body '{"email":' -TimeoutSec 15
    }

    $authA = Invoke-Api -Path '/api/auth/register' -Method POST -Session $sessionA -Data @{ name='Verification User A'; email=$emailA; password=$password }
    $userAId = [int]$authA.user.id
    $csrfA = $authA.csrf
    if (-not $csrfA) { throw 'Registration did not return a CSRF token.' }
    if (-not $authA.variant_token) { throw 'Registration did not return a PostgreSQL variant token. Check VARIANT_JWT_SECRET in .env.' }

    Assert-ExpectedStatus -Label 'Duplicate email registration is rejected' -Expected 409 -Action {
        Invoke-Api -Path '/api/auth/register' -Method POST -Session $duplicateSession -Data @{ name='Duplicate Verification User'; email=$emailA; password=$password }
    }
    Assert-ExpectedStatus -Label 'Invalid password login is rejected' -Expected 401 -Action {
        Invoke-Api -Path '/api/auth/login' -Method POST -Session $invalidLoginSession -Data @{ email=$emailA; password='Wrong-password-123!' }
    }
    Assert-ExpectedStatus -Label 'Regular users cannot list accounts' -Expected 403 -Action {
        Invoke-Api -Path '/api/users' -Session $sessionA
    }

    Assert-ExpectedStatus -Label 'Malformed task ID is not treated as a task list' -Expected 404 -Action {
        Invoke-Api -Path '/api/tasks/not-an-id' -Session $sessionA
    }

    Assert-ExpectedStatus -Label 'Mutation without CSRF token is rejected' -Expected 403 -Action {
        Invoke-Api -Path '/api/tasks' -Method POST -Session $sessionA -Data @{ title='Missing CSRF' }
    }
    Assert-ExpectedStatus -Label 'Invalid status filter is rejected' -Expected 422 -Action {
        Invoke-Api -Path '/api/tasks?status=invalid' -Session $sessionA
    }
    Assert-ExpectedStatus -Label 'Oversized task title is rejected' -Expected 422 -Action {
        Invoke-Api -Path '/api/tasks' -Method POST -Session $sessionA -Csrf $csrfA -Data @{ title=('x' * 161) }
    }
    Assert-ExpectedStatus -Label 'Invalid task status is rejected' -Expected 422 -Action {
        Invoke-Api -Path '/api/tasks' -Method POST -Session $sessionA -Csrf $csrfA -Data @{ title='Invalid status'; status='blocked' }
    }
    Assert-ExpectedStatus -Label 'Invalid calendar date is rejected' -Expected 422 -Action {
        Invoke-Api -Path '/api/tasks' -Method POST -Session $sessionA -Csrf $csrfA -Data @{ title='Invalid date'; due_date='2026-02-30' }
    }

    $taskA = Invoke-Api -Path '/api/tasks' -Method POST -Session $sessionA -Csrf $csrfA -Data @{ title='Verification task A'; description='temporary API verification'; status='todo'; priority='medium'; due_date=$null }
    $taskAId = [int]$taskA.task.id
    $readA = Invoke-Api -Path "/api/tasks/$taskAId" -Session $sessionA
    if ($readA.task.title -ne 'Verification task A') { throw 'User A could not read its own task.' }
    $taskBAuth = Invoke-Api -Path '/api/auth/register' -Method POST -Session $sessionB -Data @{ name='Verification User B'; email=$emailB; password=$password }
    $userBId = [int]$taskBAuth.user.id
    $taskB = Invoke-Api -Path '/api/tasks' -Method POST -Session $sessionB -Csrf $taskBAuth.csrf -Data @{ title='Verification task B'; description='temporary ownership check'; status='todo'; priority='high'; due_date=$null }
    $taskBId = [int]$taskB.task.id
    Assert-ExpectedStatus -Label 'User cannot assign a task to another owner' -Expected 403 -Action {
        Invoke-Api -Path '/api/tasks' -Method POST -Session $sessionA -Csrf $csrfA -Data @{ title='Forbidden owner assignment'; user_id=$userBId }
    }

    $pgCheck = "SELECT COUNT(*) FROM users WHERE id IN ($userAId,$userBId);"
    $pgExisting = (& docker compose exec -T postgres-variant psql -U variant_app -d task_manager_variant -At -c $pgCheck).Trim()
    if ($LASTEXITCODE -ne 0) { throw 'Could not inspect PostgreSQL variant data.' }
    if ($pgExisting -ne '0') { throw "A PostgreSQL test user id already exists; refusing to overwrite variant data. Run this verification with fresh app account IDs." }
    $pgSeed = "INSERT INTO users(id,role_id,name,email) VALUES($userAId,1,'Verification User A','$emailA'),($userBId,1,'Verification User B','$emailB'); SELECT setval(pg_get_serial_sequence('users','id'),GREATEST((SELECT MAX(id) FROM users),1)); INSERT INTO tasks(user_id,title,description,status,priority) VALUES($userAId,'Verification PostgreSQL task A','temporary variant check','todo','low'),($userBId,'Verification PostgreSQL task B','temporary cross-owner check','todo','high');"
    & docker compose exec -T postgres-variant psql -U variant_app -d task_manager_variant -v ON_ERROR_STOP=1 -c $pgSeed
    if ($LASTEXITCODE -ne 0) { throw 'Could not add the temporary PostgreSQL variant row.' }
    $userVariant = Invoke-RestMethod -Uri 'http://localhost:8080/variant/tasks?page=1&limit=5' -Headers @{ Authorization="Bearer $($authA.variant_token)" } -TimeoutSec 15
    if (@($userVariant.tasks | Where-Object { $_.title -eq 'Verification PostgreSQL task A' }).Count -ne 1) { throw 'Regular-user PostgreSQL token could not list its own task.' }
    if (@($userVariant.tasks | Where-Object { $_.title -eq 'Verification PostgreSQL task B' }).Count -ne 0) { throw 'Regular-user PostgreSQL token could see another user task.' }

    $ownList = Invoke-Api -Path '/api/tasks?status=todo&page=1&limit=5' -Session $sessionA
    if (@($ownList.tasks | Where-Object { [int]$_.id -eq $taskAId }).Count -ne 1) { throw 'User A task list did not return its own task.' }
    if ($ownList.page -ne 1 -or $ownList.limit -ne 5) { throw 'Task list pagination metadata is incorrect.' }
    Write-Host 'PASS User task list, status filter, and pagination'

    Assert-ExpectedStatus -Label 'Cross-user task read is forbidden' -Expected 403 -Action {
        Invoke-Api -Path "/api/tasks/$taskBId" -Session $sessionA
    }

    $updated = Invoke-Api -Path "/api/tasks/$taskAId" -Method PUT -Session $sessionA -Csrf $csrfA -Data @{ title='Verification task A'; description='updated'; status='done'; priority='high'; due_date=$null }
    $doneList = Invoke-Api -Path '/api/tasks?status=done' -Session $sessionA
    if (@($doneList.tasks | Where-Object { [int]$_.id -eq $taskAId }).Count -ne 1) { throw 'Updated task was not returned by the done filter.' }
    Write-Host 'PASS Task update and status-filtered listing'

    Invoke-MySqlSql -Sql "UPDATE users SET role_id=(SELECT id FROM roles WHERE name='admin') WHERE id=$userAId;"
    $null = Invoke-Api -Path '/api/auth/logout' -Method POST -Session $sessionA -Csrf $csrfA
    $admin = Invoke-Api -Path '/api/auth/login' -Method POST -Session $sessionA -Data @{ email=$emailA; password=$password }
    $csrfA = $admin.csrf
    if ($admin.user.role -ne 'admin') { throw 'Promoted user did not receive the admin role on next login.' }
    $users = Invoke-Api -Path '/api/users' -Session $sessionA
    if (-not ($users.users | Where-Object { [int]$_.id -eq $userBId })) { throw 'Admin user listing did not return User B.' }
    Assert-ExpectedStatus -Label 'Admin cannot assign a task to a missing owner' -Expected 422 -Action {
        Invoke-Api -Path '/api/tasks' -Method POST -Session $sessionA -Csrf $csrfA -Data @{ title='Invalid owner'; user_id=999999999999 }
    }
    $assignedTask = Invoke-Api -Path '/api/tasks' -Method POST -Session $sessionA -Csrf $csrfA -Data @{ title='Admin assigned task'; description='temporary owner assignment check'; status='todo'; priority='medium'; user_id=$userBId }
    $assignedForUserB = Invoke-Api -Path "/api/tasks/$($assignedTask.task.id)" -Session $sessionB
    if ($assignedForUserB.task.title -ne 'Admin assigned task') { throw 'Admin task assignment did not set the requested owner.' }
    $null = Invoke-Api -Path "/api/tasks/$($assignedTask.task.id)" -Method DELETE -Session $sessionA -Csrf $csrfA
    $null = Invoke-Api -Path "/api/tasks/$taskBId" -Session $sessionA
    $null = Invoke-Api -Path "/api/tasks/$taskBId" -Method PUT -Session $sessionA -Csrf $csrfA -Data @{ title='Admin updated User B task'; description='admin edit'; status='in-progress'; priority='medium'; due_date=$null }
    $null = Invoke-Api -Path "/api/tasks/$taskBId" -Method DELETE -Session $sessionA -Csrf $csrfA
    Assert-ExpectedStatus -Label 'Admin-deleted task is not found' -Expected 404 -Action { Invoke-Api -Path "/api/tasks/$taskBId" -Session $sessionA }
    Write-Host 'PASS Admin can list users and read, update, and delete another owner task'

    $variantReady = $false
    for ($i=0; $i -lt 20; $i++) {
        try { $null = Invoke-RestMethod -Uri 'http://localhost:8080/variant/health' -TimeoutSec 5; $variantReady=$true; break }
        catch { Start-Sleep -Seconds 2 }
    }
    if (-not $variantReady) { throw 'Node/PostgreSQL variant did not become ready.' }
    Assert-ExpectedStatus -Label 'PostgreSQL endpoint rejects missing bearer token' -Expected 401 -Action {
        Invoke-RestMethod -Uri 'http://localhost:8080/variant/tasks' -TimeoutSec 15
    }
    $me = Invoke-Api -Path '/api/auth/me' -Session $sessionA
    if (-not $me.variant_token) { throw 'PHP auth response did not issue a PostgreSQL variant token. Check VARIANT_JWT_SECRET in .env.' }
    $variant = Invoke-RestMethod -Uri 'http://localhost:8080/variant/tasks?page=1&limit=5' -Headers @{ Authorization="Bearer $($me.variant_token)" } -TimeoutSec 15
    if ($variant.page -ne 1 -or $variant.limit -ne 5) { throw 'PostgreSQL variant pagination metadata is incorrect.' }
    if (@($variant.tasks | Where-Object { $_.title -eq 'Verification PostgreSQL task A' }).Count -ne 1) { throw "Node/PostgreSQL endpoint did not return the seeded user's task." }
    $variantAdmin = Invoke-RestMethod -Uri 'http://localhost:8080/variant/tasks?page=1&limit=50' -Headers @{ Authorization="Bearer $($me.variant_token)" } -TimeoutSec 15
    if (@($variantAdmin.tasks | Where-Object { $_.title -eq 'Verification PostgreSQL task B' }).Count -ne 1) { throw 'Admin PostgreSQL token could not see another user task.' }
    Write-Host 'PASS Authenticated PostgreSQL task-list endpoint and user/admin scope'

    $geminiLine = Get-Content .env | Where-Object { $_ -match '^GEMINI_API_KEY=' } | Select-Object -First 1
    if ($geminiLine -and $geminiLine.Substring('GEMINI_API_KEY='.Length).Trim('"').Trim("'")) {
        $suggestion = Invoke-Api -Path '/api/ai/suggest-priority' -Method POST -Session $sessionA -Csrf $csrfA -TimeoutSec 45 -Data @{ title='Verification task for priority suggestion'; description='A short fictional assessment check with no real personal information.' }
        if ($suggestion.priority -notin @('low','medium','high')) { throw 'Gemini returned a priority outside the supported enum.' }
        Write-Host 'PASS Gemini priority suggestion and response validation'
    } else {
        Assert-ExpectedStatus -Label 'AI endpoint reports missing API key clearly' -Expected 503 -Action {
            Invoke-Api -Path '/api/ai/suggest-priority' -Method POST -Session $sessionA -Csrf $csrfA -Data @{ title='Verification task'; description='No provider request is made without a configured key.' }
        }
        Write-Host 'SKIP Gemini provider call (GEMINI_API_KEY is blank)'
    }

    $null = Invoke-Api -Path "/api/tasks/$taskAId" -Method DELETE -Session $sessionA -Csrf $csrfA
    Assert-ExpectedStatus -Label 'Deleted task is not found' -Expected 404 -Action { Invoke-Api -Path "/api/tasks/$taskAId" -Session $sessionA }
    Write-Host 'PASS Task deletion'
    Invoke-MySqlSql -Sql "UPDATE users SET role_id=(SELECT id FROM roles WHERE name='user') WHERE id=$userAId;"
    $refreshedSession = Invoke-Api -Path '/api/auth/me' -Session $sessionA
    if ($refreshedSession.user.role -ne 'user') { throw 'Session retained a stale role after the account role changed.' }
    Assert-ExpectedStatus -Label 'Demoted administrator loses admin access in the active session' -Expected 403 -Action {
        Invoke-Api -Path '/api/users' -Session $sessionA
    }
    Write-Host 'PASS Session permissions refresh after an account role change'
    $null = Invoke-Api -Path '/api/auth/logout' -Method POST -Session $sessionA -Csrf $csrfA
    Assert-ExpectedStatus -Label 'Logout clears task API access' -Expected 401 -Action { Invoke-Api -Path '/api/tasks' -Session $sessionA }
}
finally {
    $pgCleanup = @()
    if ($userAId) { $pgCleanup += "(id=$userAId AND email='$emailA')" }
    if ($userBId) { $pgCleanup += "(id=$userBId AND email='$emailB')" }
    if ($pgCleanup.Count -gt 0) { & docker compose exec -T postgres-variant psql -U variant_app -d task_manager_variant -c "DELETE FROM users WHERE $($pgCleanup -join ' OR ');" 2>$null }
    if ($userAId -or $userBId) {
        $ids = @($userAId,$userBId) | Where-Object { $_ }
        $cleanupSql = "DELETE FROM users WHERE id IN ($($ids -join ','));"
        try { Invoke-MySqlSql -Sql $cleanupSql | Out-Null }
        catch { Write-Warning 'Could not clean up temporary MySQL test users. Remove the generated verify-* accounts manually.' }
    }
}

Write-Host 'All available automated API checks passed. Task 6 cloud deployment is not exercised; Gemini is skipped when no API key is configured.'
