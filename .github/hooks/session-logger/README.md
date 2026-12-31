# Copilot session logger

[Repository hooks](../hooks.json) record Copilot lifecycle events locally. They do not inspect or block tool calls. Windows uses native PowerShell; other supported hosts use Bash and require `jq` for session start. Start a new trusted Copilot session after installation.

| File (relative to repository root) | Events and fields |
| --- | --- |
| `logs/copilot/session.log` | UTC timestamp and `sessionStart` (with working directory) or `sessionEnd` |
| `logs/copilot/prompts.log` | UTC timestamp, `userPromptSubmitted`, and log level (`INFO`) |

Each line is a JSON record. Prompt text is not recorded. The existing `*.log` ignore rule keeps the logs out of Git; the working directory can identify the user, so keep the logs private. Set `SKIP_LOGGING=true` in the environment before starting Copilot to opt out.

To check event delivery, start a new session, submit a synthetic prompt, then end the session normally. Check the two local logs for the corresponding events without sharing the contents.

The Bash scripts derive from [GitHub's session logger](https://github.com/github/awesome-copilot/tree/a76e5d427864407dd014a49602153da65083da3e/hooks/session-logger) under the included [MIT license](LICENSE). The session-start handler uses compact JSON so each event occupies one line.
