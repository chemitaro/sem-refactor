# sem-refactor

External semantic refactoring CLI for coding agents (Claude Code, Codex, and other CLI-based agents).

`sem-refactor` delegates mechanical structural refactoring—moving files, moving classes/symbols across files, and renaming symbols with automatic import/reference updates—to mature language-native engines without polluting target product repositories.

## Core Design Principles

- **Zero target-repository pollution**: Installed externally as an agent-side tool. Never adds dependencies, lockfile entries, `.ropeproject/`, or plan caches to target repositories.
- **CLI + Agent Skill first**: Deterministic CLI commands with structured JSON output and a thin companion Agent Skill (no MCP server required).
- **Preview-first & fail-closed**: Refactoring commands generate a validated `ChangePlan` by default (`--dry-run` behavior) and store it externally. Files are modified only on explicit `apply`, after verifying file hashes and worktree boundaries.
- **Unified safe core + decoupled read-only backends**:
  - **Shared core (Python CLI)**: Argument parsing, language dispatch, plan storage, hash & boundary validation, safe file application, and concise JSON summaries.
  - **Python backend (`backends/python/`)**: Powered by [Rope](https://github.com/python-rope/rope), resolving the target project's `.venv` and `source_folders` externally.
  - **TypeScript backend (`backends/typescript/`)**: Pure TypeScript/Node adapter using official `tsserver` protocol types, dynamically loading the target project's `typescript/lib/tsserver.js` (with optional TS 6 compatibility strategy for TS 7 transition).
  - Backends compute and return a `ChangePlan` JSON only; they never write directly to target files.

## Planned Commands (MVP)

- `sem-refactor doctor --root <dir> --json`
- `sem-refactor move-file --root <dir> --from <src> --to <dst>`
- `sem-refactor move-symbol --root <dir> --from <src> --symbol <name> --to <dst>`
- `sem-refactor rename-symbol --root <dir> --file <src> --symbol <name> --to <new-name>`
- `sem-refactor apply --root <dir> --plan <plan-id>`
- Built-in installer to install/update the companion Agent Skill into `.agents/skills/`

## Status

Early initialization phase. See [docs/initial-design-handoff.md](docs/initial-design-handoff.md) for the agreed architectural direction and design requirements.

## License

MIT — see [LICENSE](LICENSE).
