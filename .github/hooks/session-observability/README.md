# Copilot session observability

[Repository hooks](../hooks.json) record Copilot lifecycle, prompt, tool, error, and warn-only guardrail events locally on Windows using native PowerShell ([`log-event.ps1`](./log-event.ps1)). Start a new trusted Copilot session after updating hook configuration.

| File (relative to repository root) | Events and fields |
| --- | --- |
| `logs/copilot/session.log` | UTC timestamp, optional `sessionId`, `sessionStart` (with `cwd`, current Git `branch`, and optional `source`), or `sessionEnd` (with optional `reason`) |
| `logs/copilot/prompts.log` | UTC timestamp, optional `sessionId`, `userPromptSubmitted`, log `level` (`INFO`), `charLength`, `wordCount`, and a redacted 80-character `preview` |
| `logs/copilot/tools.log` | UTC timestamp, optional `sessionId`, `postToolUse`, `toolName`, `resultType` / `success`, `durationMs` (when provided), and a redacted `argsPreview` |
| `logs/copilot/errors.log` | UTC timestamp, optional `sessionId`, `errorOccurred`, `level` (`ERROR`), `errorName`, and a redacted `message` |
| `logs/copilot/guardrails.log` | UTC timestamp, optional `sessionId`, `preToolUse`, `level` (`WARN`), `severity` (`HIGH`), `action` (`warn-only`), `rule`, `toolName`, and a redacted `targetPreview` |

## Guardrail rules (warn-only)

`preToolUse` inspects `toolName` and `toolArgs` and appends a warning to `logs/copilot/guardrails.log` without blocking execution (`exit 0`):

- `destructive-shell`: flags destructive shell commands such as `rm -rf`, `Remove-Item -Recurse -Force`, `git reset --hard`, `git clean -fd`, `Format-Volume`, `del /s /q`, and `rmdir /s /q`.
- `secret-files`: flags access to `.env` (excluding `.env.example`), `.env.*`, `*.pem`, `*.key`, `*.p12`, `*.pfx`, and SSH key files (`id_rsa`, `id_ed25519`, `id_ecdsa`, `id_dsa`).
- `prod-data-writes`: flags file writes or shell delete/overwrite/move operations targeting `data/editorial.sqlite` (including `-wal` and `-shm` sidecars).

## Privacy and opt-out

Each line is a compact JSON record. Prompt previews, tool argument previews, and error messages scrub common secret patterns (`sk-...`, `ghp_...`, `Bearer ...`, `*_API_KEY=...`, `*_TOKEN=...`, `*_SECRET=...`, `*_PASSWORD=...`) before writing. The existing `*.log` ignore rule keeps all files under `logs/copilot/` out of Git; because paths and previews can still be sensitive, keep the logs private. Set `SKIP_LOGGING=true` in the environment before starting Copilot to disable all hook logging.

## Local verification

Pipe synthetic JSON payloads into [`log-event.ps1`](./log-event.ps1) to verify event delivery without waiting for a full session:

```powershell
'{"sessionId":"test-1","prompt":"Summarize architecture with sk-test1234567890abcdef1234"}' | .\.github\hooks\session-observability\log-event.ps1 userPromptSubmitted
```
