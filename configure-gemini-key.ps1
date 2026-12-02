$ErrorActionPreference = 'Stop'

$envPath = Join-Path $PSScriptRoot '.env'
if (-not (Test-Path -LiteralPath $envPath -PathType Leaf)) {
    throw 'Create the project .env file first, then run this script again.'
}

$secureKey = Read-Host 'Paste your Google AI Studio API key' -AsSecureString
$keyPointer = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secureKey)
try {
    $apiKey = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($keyPointer)
}
finally {
    [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($keyPointer)
}

if ([string]::IsNullOrWhiteSpace($apiKey) -or $apiKey -match '[\r\n]') {
    throw 'The Gemini API key cannot be empty or contain line breaks.'
}

$original = [IO.File]::ReadAllText($envPath)
$lines = [System.Collections.Generic.List[string]]::new()
if ($original.Length -gt 0) {
    foreach ($line in ($original -split "`r?`n")) {
        $lines.Add($line)
    }
}

$updated = [System.Collections.Generic.List[string]]::new()
$keyWritten = $false
foreach ($line in $lines) {
    if ($line -match '^\s*GEMINI_API_KEY\s*=') {
        if (-not $keyWritten) {
            $updated.Add("GEMINI_API_KEY=$apiKey")
            $keyWritten = $true
        }
        continue
    }
    $updated.Add($line)
}

if (-not $keyWritten) {
    $updated.Add("GEMINI_API_KEY=$apiKey")
}

$newline = [Environment]::NewLine
$content = [string]::Join($newline, $updated.ToArray())
if ($original.EndsWith("`n") -or $original.EndsWith("`r")) {
    $content += $newline
}
[IO.File]::WriteAllText($envPath, $content, [Text.UTF8Encoding]::new($false))

Write-Host 'Gemini API key saved to .env. The key was not printed.'
