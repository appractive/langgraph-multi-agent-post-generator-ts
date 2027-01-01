# Copilot session observability

[Repository hooks](../hooks.json) record Copilot lifecycle, prompt, tool, error, and enforcing guardrail events locally on Windows using native PowerShell ([`log-event.ps1`](./log-event.ps1)). Start a new trusted Copilot session after updating hook configuration.

| File (relative to repository root) | Events and fields |
| --- | --- |
| `logs/copilot/session.log` | Local ISO-8601 timestamp (with offset), optional `sessionId`, `sessionStart` (with `cwd`, current Git `branch`, and optional `source`), or `sessionEnd` (with optional `reason`) |
| `logs/copilot/prompts.log` | Local ISO-8601 timestamp (with offset), optional `sessionId`, `userPromptSubmitted`, log `level` (`INFO`), `charLength`, `wordCount`, and a redacted 80-character `preview` |
| `logs/copilot/tools.log` | Local ISO-8601 timestamp (with offset), optional `sessionId`, `postToolUse`, `toolName`, `resultType` / `success`, `durationMs` (when provided), and a redacted `argsPreview` |
| `logs/copilot/errors.log` | Local ISO-8601 timestamp (with offset), optional `sessionId`, `errorOccurred`, `level` (`ERROR`), `errorName`, and a redacted `message` |
| `logs/copilot/guardrails.log` | Local ISO-8601 timestamp (with offset), optional `sessionId`, `preToolUse`, `level` (`WARN`), `severity` (`HIGH`), `action` (`deny`), `rule`, `toolName`, and a redacted `targetPreview` |

## Guardrail rules (enforce/deny)

`preToolUse` inspects `toolName` and `toolArgs`. When a rule matches, it logs the denial to `logs/copilot/guardrails.log` (unless `SKIP_LOGGING=true`) and outputs `{"permissionDecision":"deny","permissionDecisionReason":"..."}` to block execution:

- `destructive-shell`: blocks destructive shell commands such as `rm -rf`, `Remove-Item -Recurse -Force`, `git reset --hard`, `git clean -fd`, `Format-Volume`, `del /s /q`, and `rmdir /s /q`.
- `secret-files`: blocks access to `.env` (excluding `.env.example`), `.env.*`, `*.pem`, `*.key`, `*.p12`, `*.pfx`, and SSH key files (`id_rsa`, `id_ed25519`, `id_ecdsa`, `id_dsa`).
- `prod-data-writes`: blocks file writes or shell delete/overwrite/move operations targeting `data/editorial.sqlite` (including `-wal` and `-shm` sidecars).

## Privacy and opt-out

Each line is a compact JSON record. Prompt previews, tool argument previews, and error messages scrub common secret patterns (`sk-...`, `ghp_...`, `Bearer ...`, `*_API_KEY=...`, `*_TOKEN=...`, `*_SECRET=...`, `*_PASSWORD=...`) before writing. The existing `*.log` ignore rule keeps all files under `logs/copilot/` out of Git; because paths and previews can still be sensitive, keep the logs private. Set `SKIP_LOGGING=true` in the environment before starting Copilot to disable hook logging (guardrail enforcement in `preToolUse` remains active).

## Local verification

Pipe synthetic JSON payloads into [`log-event.ps1`](./log-event.ps1) to verify event delivery without waiting for a full session:

```powershell
'{"sessionId":"test-1","prompt":"Summarize architecture with sk-test1234567890abcdef1234"}' | .\.github\hooks\session-observability\log-event.ps1 userPromptSubmitted
'{"sessionId":"test-1","toolName":"powershell","toolArgs":{"command":"git reset --hard"}}' | .\.github\hooks\session-observability\log-event.ps1 preToolUse
```
