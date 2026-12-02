$ErrorActionPreference = 'Stop'

Set-Location $PSScriptRoot

# Git may be installed without being added to this PowerShell session's PATH.
$gitCommand = Get-Command git.exe -ErrorAction SilentlyContinue
$gitExe = if ($gitCommand) { $gitCommand.Source } else { $null }
if (-not $gitExe) {
    $gitCandidates = @(
        "$env:ProgramFiles\Git\cmd\git.exe",
        "$env:ProgramFiles\Git\bin\git.exe",
        "${env:ProgramFiles(x86)}\Git\cmd\git.exe",
        "$env:LOCALAPPDATA\Programs\Git\cmd\git.exe"
    )
    foreach ($candidate in $gitCandidates) {
        if (Test-Path -LiteralPath $candidate) {
            $gitExe = $candidate
            break
        }
    }
}
if (-not $gitExe) {
    throw 'Git was not found. Install Git for Windows or add git.exe to PATH, then run this script again.'
}
Write-Host "Using Git: $gitExe"

function Invoke-Git {
    $gitArgs = $args
    & $script:gitExe @gitArgs
    if ($LASTEXITCODE -ne 0) {
        throw "git $($gitArgs -join ' ') failed with exit code $LASTEXITCODE"
    }
}

Write-Host "Starting repository in $PWD"
Invoke-Git init
Invoke-Git branch -M main

# Preserve the existing configured identity. Fill it in only when Git has none.
$gitName = (& $gitExe config user.name 2>$null)
$gitEmail = (& $gitExe config user.email 2>$null)
if (-not $gitName) { Invoke-Git config user.name 'Ajay Gohil' }
if (-not $gitEmail) { Invoke-Git config user.email 'ajay.backendbrains@gmail.com' }

# Task 1: Full-stack task workflows. The API and React entry point are integrated
# with the session and ownership checks required by Task 2.
Invoke-Git add -- backend/public/index.php frontend/index.html frontend/package.json frontend/vite.config.js frontend/src/main.jsx frontend/src/main-v2.jsx frontend/src/forms.css frontend/src/feedback.css frontend/src/table.css frontend/src/links.css frontend/src/style.css
Invoke-Git commit -m 'feat(task-1): build full-stack task manager CRUD' -m 'Add the PHP task API and React workspace for creating, listing, editing, changing status, and deleting tasks. Include status filters, bounded pagination, validation, and loading and error states. The integrated API is session-protected and applies task ownership checks.'

# Task 2: Authentication and authorization walkthrough.
Invoke-Git add -- AUTHORIZATION.md
Invoke-Git commit -m 'docs(task-2): explain authentication and authorization' -m 'Document password hashing, expiring HttpOnly sessions, CSRF protection, role boundaries, owner checks, and the safe admin promotion procedure for the interview walkthrough.'

# Task 3: Relational schema, indexes, representative queries, and assessment notes.
Invoke-Git add -- backend/schema.sql README.md
Invoke-Git commit -m 'feat(task-3): add indexed schema and database design notes' -m 'Define users, roles, and tasks with foreign keys and constraints. Document the queries used by the API, index choices, EXPLAIN rationale, run instructions, and bonus-task scope.'

# Task 4: Container build and local orchestration.
Invoke-Git add -- backend/Dockerfile backend/public/.htaccess frontend/Dockerfile frontend/nginx.conf docker-compose.yml .env.example .gitignore commit-assessment.ps1 configure-local-secrets.ps1
Invoke-Git commit -m 'feat(task-4): add Docker Compose development setup' -m 'Containerize the PHP API and React frontend, wire them to MySQL, add health checks and persistent storage, and provide environment-based database configuration.'

$remoteUrl = 'https://github.com/AjayGohil2408/goQi-Task-Assement.git'
& $gitExe remote get-url origin *> $null
if ($LASTEXITCODE -eq 0) {
    Invoke-Git remote set-url origin $remoteUrl
} else {
    Invoke-Git remote add origin $remoteUrl
}

Write-Host "Checking remote main branch..."
& $gitExe ls-remote --heads origin main
if ($LASTEXITCODE -ne 0) { throw 'Could not read the remote. Check GitHub connectivity and authentication.' }

Write-Host "Pushing task commits to origin/main..."
Invoke-Git push -u origin main

Write-Host "Completed commit history:"
Invoke-Git log -4 --oneline
Write-Host "Final working tree status:"
Invoke-Git status --short --branch
