# Initial Design Handoff: `sem-refactor`

Date: 2026-12-04
Status: Initial architectural direction agreed by owner; ready for formal specification in SpecDock.

## 1. Problem Statement & Motivation

Coding agents (Claude Code, Codex, etc.) frequently perform structural refactorings such as migrating shared utilities into feature-colocated modules:

1. **Move file / module** and automatically update all affected `import` / `export` statements (relative, absolute, and path aliases).
2. **Move class / function / top-level symbol** to another file and update imports in the source, destination, and all consumers.
3. **Rename symbol** (class, function, method, variable) safely using AST, scope, and type resolution.

When agents perform these edits manually with `rg`/text editing across many files, it causes high token consumption, long execution time, missed references, and accidental edits to unrelated same-named symbols. IDE refactoring engines (PyCharm, VS Code) solved this for humans; `sem-refactor` brings equivalent deterministic refactoring to CLI-based coding agents.

## 2. Agreed Architectural Decisions

### 2.1 External Tool & Zero Target Pollution
- `sem-refactor` is installed externally in the agent/user environment (e.g. `uv tool install`, exposing `sem-refactor` on `PATH`), **never** added to a target product's `pyproject.toml`, `uv.lock`, `package.json`, `pnpm-lock.yaml`, `.venv`, or `node_modules`.
- Never create `.ropeproject/`, plan files, or caches inside the target repository. Store plans/caches under an external state directory (e.g. `$XDG_STATE_HOME/sem-refactor/plans` or `~/.local/state/sem-refactor/plans`).
- Never silently mutate Git index or create commits.

### 2.2 CLI + Agent Skill First (No MCP in MVP)
- Provide a deterministic CLI with concise JSON output and a thin companion Agent Skill (`skills/semantic-refactoring/SKILL.md` + thin wrapper script).
- Avoid MCP in MVP to eliminate always-on tool schema context overhead and keep CI/CLI testability simple.
- Mitigate cold-start overhead via a `batch` command (phase 2) and, only if measured necessary later, a local Unix Domain Socket daemon behind the same CLI interface.

### 2.3 Hybrid Unified Architecture (Shared Safe Core + Decoupled Read-Only Backends)
To capture the benefits of a unified tool (1 CLI, 1 Skill, single safety core) without coupling Python and TypeScript internals:

```text
Agent Skill (1 skill: semantic-refactoring)
      │
      ▼
Unified CLI & Safety Core (Python / uv)
  - CLI parsing & language dispatch (.py -> python, .ts/.tsx/.js/.jsx -> typescript)
  - External ChangePlan storage & concise JSON summary output
  - Pre-apply validation: target file SHA-256 hash check, worktree boundary check, conflict check
  - Safe atomic-style apply & rollback reporting
      │
      ├── [JSON request -> ChangePlan JSON response (NO direct file writes)]
      │
      ├── backends/python/      (Pure Python + Rope)
      │     └─ Resolves target .venv & source_folders externally; computes ChangePlan via Rope
      │
      └── backends/typescript/  (Pure TypeScript / Node + target tsserver.js)
            └─ Uses official protocol.d.ts types; dynamically spawns target's tsserver.js; computes ChangePlan
```

#### Key Boundary Rules
- **Common contract (keep minimal)**:
  - Unified operations: `doctor`, `move-file`, `move-symbol`, `rename-symbol`, `apply` (plus `batch` in phase 2).
  - Unified `ChangePlan` JSON schema: `edits` (per-file text replacements / line-col or byte spans), `moves`, `creates`, `deletes`, `warnings`, `conflicts`, `base_hashes`.
  - Backends are strictly read-only with respect to the target worktree; only the unified core executes `apply`.
- **Do NOT over-abstract**:
  - Pass language-specific options cleanly to backends (e.g. `--source-root`, `--python-venv` for Python; `--tsconfig` for TypeScript).
  - Allow future language-specific subcommands (e.g. Python `topackage`) without distorting the core 3 operations.

## 3. Language Backend Requirements & Pitfalls

### 3.1 Python Backend (Rope)
- **Engine**: `rope` (1.15.x+).
- **External execution**:
  - Open target with `Project(root, ropefolder=None, source_folders=[...], python_path=[...], ignored_resources=[...])`.
  - Detect target `.venv` (via target interpreter query or standard layout) to feed its `site-packages` into `python_path`, without installing Rope into the target `.venv`.
  - Disable dynamic object analysis / arbitrary target code execution by default.
  - Be aware of Python minor-version syntax compatibility between Rope's runtime and target project.
- **Operations**:
  - `move-file`: Handle both directory moves (`MoveModule`) and move+rename combinations cleanly.
  - `move-symbol`: Use `MoveGlobal` / `create_move` for top-level classes/functions/variables; resolve qualified symbol names (`ClassName`, `ClassName.method`) via Python `ast` into byte offsets.
  - `rename-symbol`: Use `Rename` with disambiguation (reject ambiguous symbol specs fail-closed).
- **Reference implementations to study**:
  - `brian-yu/python-rope-refactor` (CLI + Skill + dry-run/apply design)
  - `niqodea/ropify` (`move-symbol` / `move-module` with Rope)

### 3.2 TypeScript Backend (`tsserver`)
- **Engine**: Target project's own `typescript/lib/tsserver.js` (TS 5.x / 6.x), dynamically resolved from `projectRoot` via Node.js `createRequire(resolve(projectRoot, "package.json"))` and verified to stay within expected boundaries (avoid accidental resolution to unrelated parent/global `node_modules`).
- **Why `tsserver` over `ts-morph`**: `ts-morph` bundles a fixed TypeScript version and lacks native high-level `move-symbol` refactoring; `tsserver` matches the target project's TS version and provides all 3 operations (`getEditsForFileRename`, `getApplicableRefactors` / `getEditsForRefactor` for `Move to file`, and `rename`).
- **Spawn options**: Pass `--disableAutomaticTypingAcquisition` to prevent unexpected network/type-fetching side effects.
- **Execution footprint**: Keep the TS backend lightweight (build to a single `.mjs` bundle runnable directly by `node` with zero runtime external npm dependencies).
- **TypeScript 7.x transition note (as of Dec 2026)**:
  - TypeScript 7.0 (Go native LSP) was released in July 2026, and `Move to file` parity with TS 6 `tsserver` has open tracking issues (e.g. TypeScript #63788 / #64094).
  - Detect target TS major version in `doctor`. Do **not** silently fall back to an incompatible engine. Keep backend architecture ready for a future TS 7 native LSP/API adapter (and optional explicit TS 6 compatibility fallback in phase 2).
- **Reference implementation to study**:
  - `AndyLiner13/ts-mcp-server` (tsserver protocol mapping for `renameFileOrDirectory`, `moveSymbol`, `rename`)

## 4. Safety, Edge Cases & Verification

### Mandatory Safety Guarantees
1. **Preview-first**: All mutating commands default to plan generation (no file writes) and return a concise JSON summary (`plan_id`, `files_changed`, `files_moved`, `warnings`, `conflicts`, `diff_path`) to minimize agent token usage.
2. **Fail-closed**: Refuse ambiguous symbols, destination collisions, paths escaping the target `--root` / worktree (after symlink resolution), and stale plans (file hash mismatch at `apply` time).
3. **macOS case-only rename**: Handle case-insensitive filesystems safely (e.g. two-step temp rename when needed).

### Known Static-Analysis Blind Spots (Address in Skill & Warnings)
Static engines cannot reliably rewrite dynamic/string references:
- Python: `importlib.import_module(...)`, `unittest.mock.patch("...")`, Celery task strings, SQLAlchemy string refs, entry points.
- TypeScript: dynamic `import(...)`, `vi.mock(...)` / `jest.mock(...)`, Vite `import.meta.glob(...)`, `package.json` `exports`, Next.js file-based routing.
- Re-exports / barrel files (`__init__.py`, `index.ts`) and multiple `tsconfig.json` files (tests, Playwright, Storybook).

The companion Agent Skill must instruct agents to run target-native verification (`ruff`/`pyright`/`pytest` or `tsc`/`eslint`/`vitest`) plus an `rg` check for leftover old module path strings after `apply`.

### Recommended Fixture Test Matrix (MVP)
- Python: module move (abs & relative imports), class move to existing/new file, same-name class rename disambiguation, `src/` layout + external `.venv` dependency resolution, `__init__.py` re-export behavior.
- TypeScript: file move (relative & `@/*` path alias), class/function move to another file, same-name method rename disambiguation, barrel `index.ts`, multi-tsconfig / test file references.
- Cross-cutting safety: destination collision rejection, stale hash rejection on `apply`, out-of-worktree path/symlink rejection, Unicode offsets, macOS case-only rename, target non-pollution assertion (`git status` shows no `.ropeproject/` or manifest pollution).

## 5. Companion Agent Skill & Installer

- Ship the canonical Skill source in this repository under `skills/semantic-refactoring/` (`SKILL.md` + `scripts/sem-refactor`).
- **Include a built-in installer** in `sem-refactor` (e.g. `sem-refactor install-skill` / installer command or script) that installs/updates the companion Skill (`SKILL.md` + thin wrapper script) directly into the user's or workspace's `.agents/skills/semantic-refactoring/` directory (supporting user-level `~/.agents/skills/` by default and an explicit `--target` path, with dry-run / conflict-safe handling).
- The CLI itself is installed externally (e.g. `uv tool install .` -> `~/.local/bin/sem-refactor`), and the Skill wrapper delegates to `sem-refactor` on `PATH` (same pattern as `worktree-provisioner`).

## 6. Suggested Initial Roadmap

1. **Formalize SpecDock Initiative / Epics / Issues** based on this handoff.
2. **Phase 1 (MVP)**:
   - Unified CLI core + `ChangePlan` JSON schema + `apply` safety checks + `doctor`.
   - Python Rope backend (`move-file`, `move-symbol`, `rename-symbol`) + fixtures.
   - TypeScript `tsserver` backend (`move-file`, `move-symbol`, `rename-symbol`) + fixtures.
   - Companion Agent Skill (`skills/semantic-refactoring/`) + **built-in installer targeting `.agents/skills/`** + installation docs.
3. **Phase 2**:
   - `batch` command (sequential in-memory/staged multi-operation plans).
   - Python `topackage`, explicit re-export policies, TS 7 native LSP adapter / explicit TS 6 compatibility mode.
   - Optional local Unix Domain Socket daemon if cold start proves a bottleneck in real projects.
