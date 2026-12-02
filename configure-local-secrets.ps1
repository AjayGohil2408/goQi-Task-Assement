param([switch]$AssumeFreshDatabase)

$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot

$envPath = Join-Path $PSScriptRoot '.env'
$ignorePath = Join-Path $PSScriptRoot '.gitignore'
if (-not (Test-Path -LiteralPath $envPath)) { throw 'Create .env from .env.example first.' }
if (-not (Test-Path -LiteralPath $ignorePath) -or -not (Select-String -Path $ignorePath -Pattern '^\.env$' -Quiet)) {
    throw '.env is not confirmed in .gitignore. Add it there before generating local secrets.'
}

$lines = [System.Collections.Generic.List[string]]::new()
[System.IO.File]::ReadAllLines($envPath) | ForEach-Object { $lines.Add($_) }
$settings = @{}
foreach ($line in $lines) {
    if ($line -match '^\s*([A-Z0-9_]+)=(.*)$') { $settings[$Matches[1]] = $Matches[2].Trim().Trim('"').Trim("'") }
}

if ($settings['MYSQL_DATABASE'] -ne $settings['DB_NAME'] -or $settings['MYSQL_USER'] -ne $settings['DB_USER']) {
    throw 'MYSQL_DATABASE/DB_NAME and MYSQL_USER/DB_USER must match for the Compose connection.'
}
if ($settings['DB_HOST'] -ne 'db') { throw 'This script configures the Docker Compose database host `db`; it does not configure XAMPP/MySQL on localhost.' }

$placeholders = @{
    MYSQL_PASSWORD = 'change-this-password'
    MYSQL_ROOT_PASSWORD = 'change-root-password'
    DB_PASSWORD = 'change-this-password'
    PG_VARIANT_PASSWORD = 'change-this-postgres-password'
    VARIANT_JWT_SECRET = 'replace-with-a-different-long-random-secret'
}
foreach ($name in $placeholders.Keys) {
    if ($settings[$name] -and $settings[$name] -ne $placeholders[$name]) {
        throw "$name already contains a non-placeholder value. Refusing to rotate a password without updating an initialized database."
    }
}

# Avoid rotating credentials underneath an already initialized persistent DB volume.
$docker = Get-Command docker -ErrorAction SilentlyContinue
if (-not $docker) { throw 'Docker CLI was not found. Start Docker Desktop before running this Compose secret setup.' }
$composeConfig = (& docker compose config --format json 2>$null | ConvertFrom-Json)
if ($LASTEXITCODE -ne 0 -or -not $composeConfig.name) { throw 'Could not read the Compose project name.' }
$knownVolumes = @(& docker volume ls -q 2>$null)
if ($LASTEXITCODE -ne 0) {
    if (-not $AssumeFreshDatabase) {
        throw 'Docker Desktop Linux engine is not running, so existing database volumes cannot be checked. Start Docker Desktop and rerun. If you are certain this project has never initialized its MySQL/PostgreSQL volumes, rerun with -AssumeFreshDatabase. No .env values were changed.'
    }
    Write-Warning 'Proceeding without volume inspection because -AssumeFreshDatabase was supplied. Existing database volumes may require password rotation before the app can connect.'
    $knownVolumes = @()
}
$existingVolumes = @("$($composeConfig.name)_db_data","$($composeConfig.name)_pg_variant_data") | Where-Object { $knownVolumes -contains $_ }
if ($existingVolumes.Count -gt 0) {
    throw "Existing database volume detected ($($existingVolumes -join ', ')). Refusing to change passwords because the stored database accounts would need coordinated SQL rotation. No .env values were changed."
}

function New-Secret([int]$Bytes = 32) {
    $buffer = New-Object byte[] $Bytes
    $generator = [System.Security.Cryptography.RandomNumberGenerator]::Create()
    try { $generator.GetBytes($buffer) } finally { $generator.Dispose() }
    return [Convert]::ToBase64String($buffer).TrimEnd('=').Replace('+','-').Replace('/','_')
}

$newAppPassword = New-Secret 32
$newRootPassword = New-Secret 32
$newPostgresPassword = New-Secret 32
$newJwtSecret = New-Secret 48
$updates = @{
    MYSQL_PASSWORD = $newAppPassword
    DB_PASSWORD = $newAppPassword
    MYSQL_ROOT_PASSWORD = $newRootPassword
    PG_VARIANT_PASSWORD = $newPostgresPassword
    VARIANT_JWT_SECRET = $newJwtSecret
}

foreach ($name in $updates.Keys) {
    $found = $false
    for ($i=0; $i -lt $lines.Count; $i++) {
        if ($lines[$i] -match "^\s*$name=") { $lines[$i] = "$name=$($updates[$name])"; $found = $true; break }
    }
    if (-not $found) { $lines.Add("$name=$($updates[$name])") }
}

$utf8NoBom = [System.Text.UTF8Encoding]::new($false)
[System.IO.File]::WriteAllLines($envPath, $lines, $utf8NoBom)
Write-Host 'Generated and saved local secrets in .env. Secret values were not printed.'
Write-Host "MySQL app connection: DB_HOST=$($settings['DB_HOST']); DB_NAME=$($settings['DB_NAME']); DB_USER=$($settings['DB_USER'])"
Write-Host 'MYSQL_PASSWORD and DB_PASSWORD now match; root, PostgreSQL, and JWT secrets are separate.'
Write-Host 'Next run: docker compose up --build -d'
Write-Host 'The database volumes were checked and are not initialized; MySQL and PostgreSQL will create accounts using these new secrets.'
if (-not $settings['GEMINI_API_KEY']) { Write-Host 'GEMINI_API_KEY is blank. Add your Google AI Studio key directly to .env if you want to use Gemini.' }
