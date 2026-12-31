param(
    [Parameter(Mandatory)]
    [ValidateSet('sessionStart', 'sessionEnd', 'userPromptSubmitted')]
    [string]$EventName
)

$ErrorActionPreference = 'Stop'
if ($env:SKIP_LOGGING -ceq 'true') { return }

$root = (Get-Location).ProviderPath
$directory = Join-Path $root 'logs\copilot'
$record = [ordered]@{
    timestamp = [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ', [Globalization.CultureInfo]::InvariantCulture)
    event = $EventName
}
$file = 'session.log'
if ($EventName -eq 'sessionStart') {
    $record.cwd = $root
} elseif ($EventName -eq 'userPromptSubmitted') {
    $record.level = if ($env:LOG_LEVEL) { $env:LOG_LEVEL } else { 'INFO' }
    $file = 'prompts.log'
}

[void][IO.Directory]::CreateDirectory($directory)
$line = ConvertTo-Json -InputObject $record -Compress
[IO.File]::AppendAllText((Join-Path $directory $file), $line + [Environment]::NewLine)
