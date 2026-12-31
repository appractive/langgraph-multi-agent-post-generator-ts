# Agentic Article Generator Copilot Instructions

## Project Overview

This is a standalone TypeScript application. An Express server runs a LangGraph editorial workflow and streams progress to a vanilla JavaScript browser client over server-sent events (SSE). SQLite stores graph checkpoints and run budgets so a user can pause after planning, edit the outline, and resume after a server restart.

### Root Folders

- `src/`: TypeScript server, editorial graph, model integration, and persistence.
- `public/`: Browser HTML, JavaScript, and CSS served by Express. Edit these assets directly.
- `tests/`: Offline Vitest suites, including HTTP route tests using Supertest.
- `evals/`: Corpus, deterministic output checks, and a runner that exercises the live pipeline.
- `data/`: Local runtime state. Use temporary storage for tests rather than the application's database.
- `dist/`: Compiled server output. Edit `src/` and rebuild instead of editing generated JavaScript.

### Core Architecture

- [server.ts](../src/server.ts) owns HTTP validation, authentication, rate limiting, cancellation, and SSE. If an event changes, update its consumer in [app.js](../public/app.js) and the protocol in [Agent Pipeline](../AGENT_PIPELINE.md) together.
- [graph.ts](../src/graph.ts) owns the researcher, planner, human-review interrupt, writer, reviewer, and bounded revision loop. Keep judging independent of editing. Normalize citations against indexed sources and verify suggested edits against the actual text diff.
- [llm.ts](../src/llm.ts) and [models.ts](../src/models.ts) own model invocation and selection. Reuse the invocation helpers; provider-specific calls must still check the budget before spending and account for usage afterward.
- [persistence.ts](../src/persistence.ts) and [run-store.ts](../src/run-store.ts) own checkpoints and run metadata. Resume from server state using the thread ID and validated outline; do not accept the rest of the graph state from the browser.

### Finding Related Code

1. Consult [Architecture](../ARCHITECTURE.md) for component responsibilities and trust boundaries, [Agent Pipeline](../AGENT_PIPELINE.md) for node transitions and event shapes, or the [README](../README.md) for setup and configuration.
2. Search exact route names, stage names, and error strings. Follow imports and check the corresponding tests before changing behavior.

## Validating TypeScript changes

Use npm with the committed lockfile. Restore dependencies with `npm ci` when needed. Choose validation based on what changed; reuse successful results while the relevant inputs remain unchanged.

| When | Command |
| --- | --- |
| Iterating on one behavior | Run the matching suite, e.g. `npm test -- tests/server.test.ts` for HTTP routes. |
| Checking shared behavior or types | `npm test` runs the offline suite; `npm run typecheck` checks source, tests, and evals without emitting files. |
| Checking production compilation or startup | `npm run build` compiles the server; `npm start` runs the compiled output. Use `npm run dev` for local development. |
| Checking live model output | `npm run eval -- --only <case-id>` requires `OPENAI_API_KEY`, can incur charges, and writes `evals/report.json`. For changes to evaluation logic, start with `npm test -- tests/eval-checks.test.ts` instead. |

## Coding Guidelines

### Markdown

- Do not hard-wrap Markdown prose to a fixed line width. Keep each paragraph on one source line and let the editor or renderer wrap it naturally. Preserve structural line breaks in lists, tables, code blocks, and intentional Markdown hard breaks.

### Indentation

- Match the file being edited: TypeScript generally uses two spaces; browser JavaScript uses four. Avoid reformatting unrelated lines.

### Naming Conventions

- Use PascalCase for types, interfaces, classes, and enum members. Use camelCase for functions, methods, properties, and local variables. Prefer whole words.
- Preserve field names defined by external contracts, such as LangGraph's `thread_id`; the HTTP API uses `threadId`.

### Types

- Keep types and functions module-local unless another module needs them. Avoid introducing globals. Reuse shared editorial types from [types.ts](../src/types.ts).
- Preserve strict TypeScript. Use `unknown` for untrusted input and narrow it with a guard or Zod schema; use the validated type inside the application. Avoid `any` and casts that bypass validation.

### Cancellation

- Propagate the request's `AbortSignal` through graph and model calls so disconnecting stops further work. Forward the LangGraph run config as well: passing only the signal drops usage and tracing callbacks.

### Comments

- Use JSDoc for function, class, and interface contracts that need explanation. Explain non-obvious decisions, such as why a budget check happens before a model call, rather than narrating the code.

### Strings and UI Labels

- Match local string style: TypeScript generally uses double quotes; the browser client uses single quotes. Match existing labels and keep button actions specific, such as **Approve & Continue** or **Stop generating**.

### Designing UI

- Keep markup, interaction logic, and styles consistent across [index.html](../public/index.html), [app.js](../public/app.js), and [style.css](../public/style.css). Preserve keyboard access and visible progress, pause, error, and cancellation states.
- Use `textContent` for plain text and `renderMarkdown()` for generated Markdown. Preserve its escaped-text fallback when the sanitizer is unavailable.

### Style

- Prefer named declarations for top-level functions and arrow functions for callbacks. Match nearby parameter formatting. Prefer a closure over `bind()`, `call()`, or `apply()` when only capturing context.
- Use braces for new loop and conditional bodies, opening on the same line. Keep spacing consistent with surrounding code. Prefer `async`/`await` over chained `then()` calls.

### Code Quality

- Reuse existing imports, helpers, and test patterns before introducing new ones. Remove unused imports without leaving gaps. Prefer named regex capture groups when the names clarify what is being extracted.
- Validate HTTP inputs and structured model output at their boundaries. Use [prompt-safety.ts](../src/prompt-safety.ts) to cap and delimit untrusted text before putting it into prompts. Report failures explicitly through the existing HTTP or SSE error path rather than returning an apparent success.
- Keep ownership explicit: use the run store's API for run state, graph edges for stage transitions, and SSE for reporting progress. Keep model and storage dependencies replaceable in tests.
- Release listeners, timers, streams, and database handles when their owner finishes, including error and cancellation paths. Remove temporary scripts and fixtures created during development.
- Put regression tests inside the suite for the behavior they cover. Follow existing Vitest `describe`/`it` patterns. When changing a public route, pipeline contract, or configuration option, update its documentation alongside the implementation.

## Public Content

- Treat code, tests, documentation, issues, PRs, screenshots, and commits as public. Use synthetic examples; exclude credentials, `.env` values, private prompts or articles, internal links, and identifiable traces. Keep the OpenAI key server-side.
- Describe findings from private operational data without disclosing counts, costs, or other derived metrics. Review logs, generated eval reports, and SQLite files before sharing; they can contain run-specific data.

## Learnings

- Assert the observable result. When several fields form one contract, prefer one readable Vitest `toEqual` assertion over a series of field checks; keep distinct behaviors in separate tests.
- Prefer fake model dependencies and in-memory or temporary SQLite over patching global objects or casting incomplete fakes. For HTTP tests, set test configuration before importing the server: it reads environment variables at module load. See [server.test.ts](../tests/server.test.ts).
