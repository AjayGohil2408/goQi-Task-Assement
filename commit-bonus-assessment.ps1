$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot

$gitCommand = Get-Command git.exe -ErrorAction SilentlyContinue
$gitExe = if ($gitCommand) { $gitCommand.Source } else { $null }
if (-not $gitExe) {
    foreach ($candidate in @(
        "$env:ProgramFiles\Git\cmd\git.exe",
        "$env:ProgramFiles\Git\bin\git.exe",
        "${env:ProgramFiles(x86)}\Git\cmd\git.exe",
        "$env:LOCALAPPDATA\Programs\Git\cmd\git.exe"
    )) {
        if (Test-Path -LiteralPath $candidate) { $gitExe = $candidate; break }
    }
}
if (-not $gitExe) { throw 'Git was not found. Install Git for Windows or add git.exe to PATH.' }

function Invoke-Git {
    $gitArgs = $args
    & $script:gitExe @gitArgs
    if ($LASTEXITCODE -ne 0) { throw "git $($gitArgs -join ' ') failed with exit code $LASTEXITCODE" }
}

$branch = (& $gitExe branch --show-current).Trim()
if ($branch -ne 'main') { throw "Expected branch 'main' but found '$branch'. Switch to the assessment branch before running." }
$remoteUrl = 'https://github.com/AjayGohil2408/goQi-Task-Assement.git'
& $gitExe remote get-url origin *> $null
if ($LASTEXITCODE -eq 0) { Invoke-Git remote set-url origin $remoteUrl }
else { Invoke-Git remote add origin $remoteUrl }

Write-Host 'Creating the Task 5 Node.js/PostgreSQL commit...'
Invoke-Git add -- backend/public/index.php frontend/vite.config.js frontend/nginx.conf docker-compose.yml .env.example node-variant README.md verify-assessment.ps1 configure-local-secrets.ps1
Invoke-Git commit -m 'feat(task-5): add authenticated PostgreSQL task listing variant' -m 'Add an Express endpoint backed by PostgreSQL, a connection pool, parameterized filtering and pagination, and admin/user authorization. Bridge the PHP session login with a short-lived signed token. Document the separate variant database and its synchronization boundary. Include a repeatable API verification script.'

Write-Host 'Creating the Task 6 cloud deployment plan commit...'
Invoke-Git add -- cloud/README.md
Invoke-Git commit -m 'docs(task-6): add AWS deployment and release plan' -m 'Document the ECS, ECR, RDS, Secrets Manager, HTTPS, observability, and GitHub OIDC release path. Mark deployment as not executed because cloud account access is unavailable.'

Write-Host 'Creating the Task 7 Gemini priority suggestion commit...'
Invoke-Git add -- backend/public/ai.php backend/public/.htaccess backend/router.php frontend/index.html frontend/package.json frontend/src/main.jsx frontend/src/main-v2.jsx frontend/src/forms.css frontend/src/feedback.css frontend/src/table.css frontend/src/links.css AI_FEATURE.md README.md .env.example docker-compose.yml configure-gemini-key.ps1
Invoke-Git commit -m 'feat(task-7): add user-approved Gemini priority suggestions' -m 'Send the task title and description to Gemini only after an authenticated user requests a suggestion. Validate the structured priority response server-side and require explicit apply action in the UI.'

Write-Host 'Pushing completed commits...'
Invoke-Git push -u origin main
Write-Host 'Recent commit history:'
Invoke-Git log -6 --oneline
Write-Host 'Working tree status:'
Invoke-Git status --short --branch
