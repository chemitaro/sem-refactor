# sem-refactor Agent Contract

This repository develops `sem-refactor`, an open-source, external semantic refactoring CLI and companion Agent Skill for coding agents.

## Public OSS Boundary

- This is a **public open-source repository**.
- Never commit secrets, credentials, personal data, private repository references, or machine-specific absolute paths (e.g. `/Users/...`, `/Volumes/...`).

## Architecture Contract

- **Hybrid unified architecture**:
  - Maintain one unified CLI and safety core (plan storage, content-hash validation, worktree boundary protection, conflict detection, and safe `apply`).
  - Keep language backends strictly decoupled and side-effect free: backends take a JSON request and return a `ChangePlan` JSON without writing to target files.
  - Implement the Python backend with Rope (external installation, reading target `.venv` and `source_folders` without creating `.ropeproject/`).
  - Implement the TypeScript backend in TypeScript/Node using official `tsserver` protocol types, dynamically loading the target project's `typescript/lib/tsserver.js`.
- **Target non-pollution**:
  - Target repositories must never receive refactoring dependencies (`pyproject.toml`, `uv.lock`, `package.json`, `pnpm-lock.yaml`, `.venv`, `node_modules`), `.ropeproject/`, or plan/cache files.
  - Store plans and caches outside the target repository (e.g. XDG state directory `~/.local/state/sem-refactor/`).
- **CLI + Skill distribution**:
  - Ship a companion Agent Skill template (`skills/semantic-refactoring/SKILL.md` + thin wrapper script) alongside the CLI package, plus a built-in installer that installs/updates the Skill into `.agents/skills/`.

## Workflow

- Manage specifications and issues with SpecDock (`spec-dock/`). Read `.agents/skills/spec-dock/SKILL.md` and command `--help` before running SpecDock operations.
- Keep `docs/initial-design-handoff.md` as initial context; formalize requirements, design, and implementation plans in SpecDock Scopes before implementing.
- Verify all changes with automated tests (including Python and TypeScript refactoring fixtures), linters, type checks, and `git diff --check` before committing.
