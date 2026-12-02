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
        [string]$Csrf
    )
    $request = @{ Uri = "http://localhost:8080$Path"; Method = $Method; WebSession = $Session; TimeoutSec = 15 }
    if ($null -ne $Data) { $request.ContentType = 'application/json'; $request.Body = $Data | ConvertTo-Json -Depth 8 -Compress }
    if ($Csrf) { $request.Headers = @{ 'X-CSRF-Token' = $Csrf } }
    Invoke-RestMethod @request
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

    $authA = Invoke-Api -Path '/api/auth/register' -Method POST -Session $sessionA -Data @{ name='Verification User A'; email=$emailA; password=$password }
    $userAId = [int]$authA.user.id
    $csrfA = $authA.csrf
    if (-not $csrfA) { throw 'Registration did not return a CSRF token.' }
    if (-not $authA.variant_token) { throw 'Registration did not return a PostgreSQL variant token. Check VARIANT_JWT_SECRET in .env.' }

    Assert-ExpectedStatus -Label 'Mutation without CSRF token is rejected' -Expected 403 -Action {
        Invoke-Api -Path '/api/tasks' -Method POST -Session $sessionA -Data @{ title='Missing CSRF' }
    }
    Assert-ExpectedStatus -Label 'Invalid status filter is rejected' -Expected 422 -Action {
        Invoke-Api -Path '/api/tasks?status=invalid' -Session $sessionA
    }
    Assert-ExpectedStatus -Label 'Oversized task title is rejected' -Expected 422 -Action {
        Invoke-Api -Path '/api/tasks' -Method POST -Session $sessionA -Csrf $csrfA -Data @{ title=('x' * 161) }
    }

    $taskA = Invoke-Api -Path '/api/tasks' -Method POST -Session $sessionA -Csrf $csrfA -Data @{ title='Verification task A'; description='temporary API verification'; status='todo'; priority='medium'; due_date=$null }
    $taskAId = [int]$taskA.task.id
    $readA = Invoke-Api -Path "/api/tasks/$taskAId" -Session $sessionA
    if ($readA.task.title -ne 'Verification task A') { throw 'User A could not read its own task.' }
    $taskBAuth = Invoke-Api -Path '/api/auth/register' -Method POST -Session $sessionB -Data @{ name='Verification User B'; email=$emailB; password=$password }
    $userBId = [int]$taskBAuth.user.id
    $taskB = Invoke-Api -Path '/api/tasks' -Method POST -Session $sessionB -Csrf $taskBAuth.csrf -Data @{ title='Verification task B'; description='temporary ownership check'; status='todo'; priority='high'; due_date=$null }
    $taskBId = [int]$taskB.task.id

    $pgCheck = "SELECT COUNT(*) FROM users WHERE id=$userAId;"
    $pgExisting = (& docker compose exec -T postgres-variant psql -U variant_app -d task_manager_variant -At -c $pgCheck).Trim()
    if ($LASTEXITCODE -ne 0) { throw 'Could not inspect PostgreSQL variant data.' }
    if ($pgExisting -ne '0') { throw "PostgreSQL test user id $userAId already exists; refusing to overwrite variant data. Run this verification with a fresh app account sequence." }
    $pgSeed = "INSERT INTO users(id,role_id,name,email) VALUES($userAId,1,'Verification User A','$emailA'); SELECT setval(pg_get_serial_sequence('users','id'),GREATEST((SELECT MAX(id) FROM users),1)); INSERT INTO tasks(user_id,title,description,status,priority) VALUES($userAId,'Verification PostgreSQL task','temporary variant check','todo','low');"
    & docker compose exec -T postgres-variant psql -U variant_app -d task_manager_variant -v ON_ERROR_STOP=1 -c $pgSeed
    if ($LASTEXITCODE -ne 0) { throw 'Could not add the temporary PostgreSQL variant row.' }
    $userVariant = Invoke-RestMethod -Uri 'http://localhost:8080/variant/tasks?page=1&limit=5' -Headers @{ Authorization="Bearer $($authA.variant_token)" } -TimeoutSec 15
    if (@($userVariant.tasks | Where-Object { $_.title -eq 'Verification PostgreSQL task' }).Count -ne 1) { throw 'Regular-user PostgreSQL token could not list its own task.' }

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

    $rootLine = Get-Content .env | Where-Object { $_ -match '^MYSQL_ROOT_PASSWORD=' } | Select-Object -First 1
    if (-not $rootLine) { throw 'MYSQL_ROOT_PASSWORD is missing from .env.' }
    $rootPassword = $rootLine.Substring('MYSQL_ROOT_PASSWORD='.Length).Trim('"').Trim("'")
    $sql = "UPDATE users SET role_id=2 WHERE id=$userAId;"
    Invoke-Docker exec -T db mysql -uroot "-p$rootPassword" task_manager -e $sql
    $null = Invoke-Api -Path '/api/auth/logout' -Method POST -Session $sessionA -Csrf $csrfA
    $admin = Invoke-Api -Path '/api/auth/login' -Method POST -Session $sessionA -Data @{ email=$emailA; password=$password }
    $csrfA = $admin.csrf
    if ($admin.user.role -ne 'admin') { throw 'Promoted user did not receive the admin role on next login.' }
    $users = Invoke-Api -Path '/api/users' -Session $sessionA
    if (-not ($users.users | Where-Object { [int]$_.id -eq $userBId })) { throw 'Admin user listing did not return User B.' }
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
    if (@($variant.tasks | Where-Object { $_.title -eq 'Verification PostgreSQL task' }).Count -ne 1) { throw "Node/PostgreSQL endpoint did not return the seeded user's task." }
    Write-Host 'PASS Authenticated PostgreSQL task-list endpoint and user/admin scope'

    $geminiLine = Get-Content .env | Where-Object { $_ -match '^GEMINI_API_KEY=' } | Select-Object -First 1
    if ($geminiLine -and $geminiLine.Substring('GEMINI_API_KEY='.Length).Trim('"').Trim("'")) {
        $suggestion = Invoke-Api -Path '/api/ai/suggest-priority' -Method POST -Session $sessionA -Csrf $csrfA -Data @{ title='Verification task for priority suggestion'; description='A short fictional assessment check with no real personal information.' }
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
    $null = Invoke-Api -Path '/api/auth/logout' -Method POST -Session $sessionA -Csrf $csrfA
    Assert-ExpectedStatus -Label 'Logout clears task API access' -Expected 401 -Action { Invoke-Api -Path '/api/tasks' -Session $sessionA }
}
finally {
    if ($userAId) {
        & docker compose exec -T postgres-variant psql -U variant_app -d task_manager_variant -c "DELETE FROM users WHERE id=$userAId AND email='$emailA';" 2>$null
    }
    if ($userAId -or $userBId) {
        $rootLine = Get-Content .env | Where-Object { $_ -match '^MYSQL_ROOT_PASSWORD=' } | Select-Object -First 1
        if ($rootLine) {
            $rootPassword = $rootLine.Substring('MYSQL_ROOT_PASSWORD='.Length).Trim('"').Trim("'")
            $ids = @($userAId,$userBId) | Where-Object { $_ }
            $cleanupSql = "DELETE FROM users WHERE id IN ($($ids -join ','));"
            & docker compose exec -T db mysql -uroot "-p$rootPassword" task_manager -e $cleanupSql 2>$null
        }
    }
}

Write-Host 'All available automated API checks passed. Task 6 cloud deployment is not exercised; Gemini is skipped when no API key is configured.'
