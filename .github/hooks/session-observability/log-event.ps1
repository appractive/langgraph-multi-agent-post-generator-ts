param(
    [Parameter(Mandatory)]
    [ValidateSet('sessionStart', 'sessionEnd', 'userPromptSubmitted', 'preToolUse', 'postToolUse', 'errorOccurred')]
    [string]$EventName
)

$ErrorActionPreference = 'Stop'
if ($env:SKIP_LOGGING -ceq 'true' -and $EventName -ne 'preToolUse') { return }

function Read-HookPayload {
    try {
        if (-not [Console]::IsInputRedirected) { return $null }
        $raw = [Console]::In.ReadToEnd()
        if ([string]::IsNullOrWhiteSpace($raw)) { return $null }
        return $raw | ConvertFrom-Json
    } catch {
        return $null
    }
}

function Get-PropValue {
    param(
        [object]$Object,
        [string[]]$Names
    )

    if ($null -eq $Object) { return $null }
    foreach ($name in $Names) {
        $prop = $Object.PSObject.Properties[$name]
        if ($null -ne $prop -and $null -ne $prop.Value) {
            return $prop.Value
        }
    }
    return $null
}

function Redact-Secrets {
    param([string]$Text)

    if ([string]::IsNullOrEmpty($Text)) { return '' }

    $redacted = $Text
    $patterns = @(
        '(?i)\b(Bearer\s+)[A-Za-z0-9._~+/=-]{8,}',
        '(?i)\b(Authorization\s*:\s*(?:Bearer\s+|Basic\s+|Token\s+)?)[^\s"'';,]+',
        '(?i)\b([A-Z0-9_]*(?:API_KEY|SECRET|TOKEN|PASSWORD|PASSWD|PRIVATE_KEY)\s*[=:]\s*["'']?)[^\s"'';,]+'
    )
    foreach ($pattern in $patterns) {
        $redacted = [regex]::Replace($redacted, $pattern, '$1[REDACTED]')
    }

    $standalonePatterns = @(
        '\bsk-(?:proj-|live-|test-)?[A-Za-z0-9_-]{16,}\b',
        '\bgh[pousr]_[A-Za-z0-9]{20,}\b',
        '\bgithub_pat_[A-Za-z0-9_]{20,}\b',
        '\bAKIA[0-9A-Z]{16}\b',
        '\bAIza[0-9A-Za-z_-]{20,}\b'
    )
    foreach ($pattern in $standalonePatterns) {
        $redacted = [regex]::Replace($redacted, $pattern, '[REDACTED]')
    }

    return $redacted
}

function Format-Preview {
    param(
        [string]$Text,
        [int]$MaxLength = 80
    )

    if ([string]::IsNullOrWhiteSpace($Text)) { return '' }
    $normalized = ([regex]::Replace($Text, '\s+', ' ')).Trim()
    $scrubbed = Redact-Secrets -Text $normalized
    if ($scrubbed.Length -le $MaxLength) { return $scrubbed }
    return $scrubbed.Substring(0, $MaxLength - 3) + '...'
}

function ConvertTo-ArgsText {
    param([object]$ToolArgs)

    if ($null -eq $ToolArgs) { return '' }
    if ($ToolArgs -is [string]) { return $ToolArgs }
    try {
        return ConvertTo-Json -InputObject $ToolArgs -Compress -Depth 6
    } catch {
        return [string]$ToolArgs
    }
}

function Get-GitBranch {
    try {
        $branch = & git rev-parse --abbrev-ref HEAD 2>$null
        if ($LASTEXITCODE -eq 0 -and -not [string]::IsNullOrWhiteSpace($branch)) {
            return ($branch | Select-Object -First 1).Trim()
        }
    } catch {
        return $null
    }
    return $null
}

function Get-TargetArgsText {
    param(
        [string]$ToolName,
        [object]$ToolArgs,
        [string]$FallbackText
    )

    if ($null -eq $ToolArgs -or $ToolArgs -is [string]) { return $FallbackText }
    if ($ToolName -match '(?i)(?:shell|bash|terminal|exec|cmd|run)') { return $FallbackText }

    $targetPropNames = @('path', 'paths', 'filePath', 'file_path', 'target', 'targetPath', 'file', 'files', 'directory', 'dir', 'uri', 'command', 'cmd')
    $parts = New-Object System.Collections.Generic.List[string]
    foreach ($name in $targetPropNames) {
        $prop = $ToolArgs.PSObject.Properties[$name]
        if ($null -ne $prop -and $null -ne $prop.Value) {
            $text = ConvertTo-ArgsText -ToolArgs $prop.Value
            if (-not [string]::IsNullOrWhiteSpace($text)) {
                $parts.Add($text)
            }
        }
    }

    if ($parts.Count -gt 0) { return ($parts -join ' ') }
    return $FallbackText
}

function Get-GuardrailMatches {
    param(
        [string]$ToolName,
        [string]$ArgsText,
        [object]$ToolArgs
    )

    $triggered = New-Object System.Collections.Generic.List[string]
    if ([string]::IsNullOrWhiteSpace($ArgsText)) { return $triggered }

    $targetText = Get-TargetArgsText -ToolName $ToolName -ToolArgs $ToolArgs -FallbackText $ArgsText

    $destructivePatterns = @(
        '(?i)\brm\s+-(?:[a-z]*r[a-z]*f|[a-z]*f[a-z]*r)\b',
        '(?i)\bRemove-Item\b(?=.*-(?:Recurse|r)\b)(?=.*-(?:Force|fo)\b)',
        '(?i)\bgit\s+reset\s+--hard\b',
        '(?i)\bgit\s+clean\s+-[a-z]*f[a-z]*d',
        '(?i)\bgit\s+clean\s+-[a-z]*d[a-z]*f',
        '(?i)\bFormat-Volume\b',
        '(?i)\b(?:del|erase)\s+(?:/[a-z]\s+)*(/s\b.*/q\b|/q\b.*/s\b)',
        '(?i)\b(?:rmdir|rd)\s+(?:/[a-z]\s+)*(/s\b.*/q\b|/q\b.*/s\b)'
    )
    foreach ($pattern in $destructivePatterns) {
        if ($targetText -match $pattern) {
            $triggered.Add('destructive-shell')
            break
        }
    }

    # Exclude .env.example while catching .env, .env.local, .env.production, private keys, and SSH keys
    $argsWithoutEnvExample = [regex]::Replace($targetText, '(?i)\.env\.example\b', '')
    $secretFilePatterns = @(
        '(?i)(?:^|[\s"'':/\\])\.env(?:\.[A-Za-z0-9_-]+)?(?=$|[\s"'',;}\]])',
        '(?i)(?:^|[\s"'':/\\])[^\s"'':/\\]+\.(?:pem|key|p12|pfx)(?=$|[\s"'',;}\]])',
        '(?i)(?:^|[\s"'':/\\])id_(?:rsa|ed25519|ecdsa|dsa)(?:\.pub)?(?=$|[\s"'',;}\]])'
    )
    foreach ($pattern in $secretFilePatterns) {
        if ($argsWithoutEnvExample -match $pattern) {
            $triggered.Add('secret-files')
            break
        }
    }

    $prodDbMention = $targetText -match '(?i)data[/\\]+editorial\.sqlite(?:-(?:wal|shm))?\b'
    $prodDbWriteAction = ($ToolName -match '(?i)(?:edit|create|write|delete|remove|patch|apply)') -or
        ($targetText -match '(?i)\b(?:rm|del|erase|Remove-Item|Clear-Content|Set-Content|Out-File|mv|Move-Item|cp|Copy-Item|truncate)\b|(?:\s>>?\s*["'']?[^\s"'']*editorial\.sqlite)')
    if ($prodDbMention -and $prodDbWriteAction) {
        $triggered.Add('prod-data-writes')
    }

    return $triggered
}

function Write-JsonLogLine {
    param(
        [string]$Directory,
        [string]$FileName,
        [System.Collections.IDictionary]$Record
    )

    [void][IO.Directory]::CreateDirectory($Directory)
    $line = ConvertTo-Json -InputObject $Record -Compress -Depth 6
    [IO.File]::AppendAllText((Join-Path $Directory $FileName), $line + [Environment]::NewLine)
}

$root = (Get-Location).ProviderPath
$directory = Join-Path $root 'logs\copilot'
$payload = Read-HookPayload
$timestamp = [DateTimeOffset]::Now.ToString('yyyy-MM-ddTHH:mm:sszzz', [Globalization.CultureInfo]::InvariantCulture)
$sessionId = Get-PropValue -Object $payload -Names @('sessionId', 'session_id')

$record = [ordered]@{
    timestamp = $timestamp
    event = $EventName
}
if (-not [string]::IsNullOrWhiteSpace([string]$sessionId)) {
    $record.sessionId = [string]$sessionId
}

switch ($EventName) {
    'sessionStart' {
        $record.cwd = $root
        $branch = Get-GitBranch
        if ($branch) { $record.branch = $branch }
        $source = Get-PropValue -Object $payload -Names @('source')
        if ($source) { $record.source = [string]$source }
        Write-JsonLogLine -Directory $directory -FileName 'session.log' -Record $record
    }
    'sessionEnd' {
        $reason = Get-PropValue -Object $payload -Names @('reason')
        if ($reason) { $record.reason = [string]$reason }
        Write-JsonLogLine -Directory $directory -FileName 'session.log' -Record $record
    }
    'userPromptSubmitted' {
        $record.level = if ($env:LOG_LEVEL) { $env:LOG_LEVEL } else { 'INFO' }
        $prompt = [string](Get-PropValue -Object $payload -Names @('prompt', 'message', 'text'))
        if (-not [string]::IsNullOrEmpty($prompt)) {
            $trimmed = $prompt.Trim()
            $record.charLength = $prompt.Length
            $record.wordCount = if ([string]::IsNullOrEmpty($trimmed)) { 0 } else { ([regex]::Split($trimmed, '\s+')).Count }
            $record.preview = Format-Preview -Text $prompt -MaxLength 80
        }
        Write-JsonLogLine -Directory $directory -FileName 'prompts.log' -Record $record
    }
    'preToolUse' {
        $toolName = [string](Get-PropValue -Object $payload -Names @('toolName', 'tool_name', 'name'))
        $toolArgs = Get-PropValue -Object $payload -Names @('toolArgs', 'tool_args', 'arguments', 'input')
        $argsText = ConvertTo-ArgsText -ToolArgs $toolArgs
        $triggeredRules = Get-GuardrailMatches -ToolName $toolName -ArgsText $argsText -ToolArgs $toolArgs
        if ($triggeredRules.Count -gt 0) {
            if ($env:SKIP_LOGGING -cne 'true') {
                foreach ($rule in $triggeredRules) {
                    $denyRecord = [ordered]@{
                        timestamp = $timestamp
                        event = 'preToolUse'
                        level = 'WARN'
                        severity = 'HIGH'
                        action = 'deny'
                        rule = $rule
                    }
                    if (-not [string]::IsNullOrWhiteSpace([string]$sessionId)) {
                        $denyRecord.sessionId = [string]$sessionId
                    }
                    if (-not [string]::IsNullOrWhiteSpace($toolName)) {
                        $denyRecord.toolName = $toolName
                    }
                    $denyRecord.targetPreview = Format-Preview -Text $argsText -MaxLength 160
                    Write-JsonLogLine -Directory $directory -FileName 'guardrails.log' -Record $denyRecord
                }
            }

            $decision = [ordered]@{
                permissionDecision = 'deny'
                permissionDecisionReason = "Blocked by preToolUse guardrail ($($triggeredRules -join ', '))."
            }
            Write-Output (ConvertTo-Json -InputObject $decision -Compress)
        }
    }
    'postToolUse' {
        $toolName = [string](Get-PropValue -Object $payload -Names @('toolName', 'tool_name', 'name'))
        if (-not [string]::IsNullOrWhiteSpace($toolName)) {
            $record.toolName = $toolName
        }

        $toolResult = Get-PropValue -Object $payload -Names @('toolResult', 'tool_result', 'result')
        $resultType = Get-PropValue -Object $toolResult -Names @('resultType', 'result_type', 'status')
        if ($null -eq $resultType) {
            $resultType = Get-PropValue -Object $payload -Names @('resultType', 'result_type', 'status')
        }
        if ($null -ne $resultType) {
            $record.resultType = [string]$resultType
        }

        $success = Get-PropValue -Object $payload -Names @('success')
        if ($null -ne $success) {
            $record.success = [bool]$success
        }

        $durationMs = Get-PropValue -Object $payload -Names @('durationMs', 'duration_ms', 'duration')
        if ($null -ne $durationMs) {
            $record.durationMs = $durationMs
        }

        $toolArgs = Get-PropValue -Object $payload -Names @('toolArgs', 'tool_args', 'arguments', 'input')
        $argsText = ConvertTo-ArgsText -ToolArgs $toolArgs
        if (-not [string]::IsNullOrWhiteSpace($argsText)) {
            $record.argsPreview = Format-Preview -Text $argsText -MaxLength 120
        }

        Write-JsonLogLine -Directory $directory -FileName 'tools.log' -Record $record
    }
    'errorOccurred' {
        $record.level = 'ERROR'
        $errorObj = Get-PropValue -Object $payload -Names @('error')
        $errorName = Get-PropValue -Object $errorObj -Names @('name', 'type', 'code')
        if ($null -eq $errorName) {
            $errorName = Get-PropValue -Object $payload -Names @('errorName', 'errorType', 'name', 'code')
        }
        if ($null -ne $errorName) {
            $record.errorName = [string]$errorName
        }

        $errorMessage = Get-PropValue -Object $errorObj -Names @('message')
        if ($null -eq $errorMessage) {
            $errorMessage = Get-PropValue -Object $payload -Names @('message', 'errorMessage')
        }
        if ($null -eq $errorMessage -and $errorObj -is [string]) {
            $errorMessage = $errorObj
        }
        if (-not [string]::IsNullOrWhiteSpace([string]$errorMessage)) {
            $record.message = Format-Preview -Text ([string]$errorMessage) -MaxLength 300
        }

        Write-JsonLogLine -Directory $directory -FileName 'errors.log' -Record $record
    }
}
