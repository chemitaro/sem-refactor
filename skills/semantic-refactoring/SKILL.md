---
name: semantic-refactoring
description: Move files, move symbols, or rename symbols in Python or TypeScript code with sem-refactor, which rewrites imports and references semantically through a previewed, hash-checked plan. Use it instead of hand edits or search-and-replace when a refactoring must update references across a repository.
---

# Semantic refactoring with sem-refactor

`sem-refactor` computes a refactoring plan with a language engine (Rope for Python, tsserver for TypeScript), saves it outside the target repository, and writes files only when you run `apply`. Run every command through this skill's wrapper, `scripts/sem-refactor` (relative to this file), which calls `sem-refactor` on PATH. Every command prints one JSON envelope: `{"ok": true, "result": ...}` or `{"ok": false, "error": {"code", "message", "hint", "details"}}`.

## When to use

- Moving a module or file, moving a class or function to another file, or renaming a symbol, when imports and references elsewhere must follow.
- Not for plain text replacement, generated code, languages other than Python and TypeScript, or changes the engine cannot see (see "Blind spots").

## Setup (once per repository)

```sh
scripts/sem-refactor doctor --root <repo>
```

Check the common diagnostics and the diagnostics for the language you are refactoring. Follow each relevant `error` check's `hint` before continuing. If the wrapper exits with 127, `sem-refactor` is not installed; tell the user to run the install command it prints.

## Workflow

1. **Preview.** Paths are relative to `--root`. Nothing in the target changes.

   ```sh
   scripts/sem-refactor move-file --root <repo> --from pkg/old.py --to pkg/new/old.py
   scripts/sem-refactor move-symbol --root <repo> --from pkg/a.py --symbol Widget --to pkg/b.py
   scripts/sem-refactor rename-symbol --root <repo> --file src/app.ts --symbol Widget --to Gadget
   ```

   Add `--language python|typescript` when the language cannot be inferred. Python accepts `--source-root <dir>` (repeatable) and `--python-venv <dir>`; TypeScript accepts `--tsconfig <file>` (repeatable).

2. **Check the summary.** Read `result.plan_id`, the counts (`files_changed`, `files_moved`, `files_created`, `files_deleted`), and every entry in `warnings` (`warnings_truncated` counts the ones left out). Read the unified diff at `diff_path`. If the plan is not what you intended, do not apply it; adjust the command and preview again.

3. **Apply.**

   ```sh
   scripts/sem-refactor apply --root <repo> --plan <plan_id>
   ```

   `apply` rechecks every file hash and path boundary and rolls back completed writes on failure. If rollback fails, stop and inspect the paths reported by `APPLY_FAILED_PARTIAL`.

4. **Verify with the target's own tools.** Run only the tools the target already uses:
   - Python: `ruff check`, `pyright` (or its configured type checker), `pytest`.
   - TypeScript: `tsc --noEmit` (for every tsconfig), `eslint`, `vitest` (or its configured test runner).

   A move rewrites import paths in place but does not sort or rewrap imports. If the linter then reports import order or line length, run the target's own formatter on the changed files only, for example `ruff check --select I --fix <changed files>`.

5. **Search for leftovers.** Search for the old module path, file path, and symbol name, and fix what remains:

   ```sh
   rg -n 'pkg\.old|pkg\[\.\]old|pkg\\+\.old|pkg/old|OldName' <repo>
   ```

   Treat each `LEFTOVER_REFERENCE` warning from the preview as a place to check here. Old paths in strings can take several shapes: `pkg/old`, `pkg.old`, regular expressions such as `pkg\.old` or `pkg[.]old`, tuples such as `("pkg", "old")`, and `Path("pkg") / "old"` or `Path(` calls that join parts. Search for the last segment alone (for example `old`) when a path may be split. A test that scans files or modules (discovery, registries, architecture rules) passes silently when its path is stale, so check that its target exists and that it finds at least one item.

sem-refactor never stages or commits. Review `git status` and `git diff` yourself afterwards.

## Reading errors

Exit codes: `2` bad arguments, `3` refused safely (nothing written), `4` engine or backend problem, `5` apply failed and was rolled back, `6` apply failed and some files could not be restored.

| Code | What to do |
|---|---|
| `INVALID_ARGUMENT`, `PLAN_NOT_FOUND` | Fix the command or the plan id. |
| `LANGUAGE_AMBIGUOUS` | Pass `--language`. |
| `SYMBOL_NOT_FOUND`, `SYMBOL_AMBIGUOUS` | Check the symbol name and file; use a more specific file or name. |
| `DESTINATION_EXISTS` | Read `error.hint` and `details.reason`. Choose another destination, or for `intermediate_exists` move in two steps through a free path as the hint says. |
| `NAME_CONFLICT`, `PLAN_CONFLICT` | Choose another destination or name. |
| `UNSUPPORTED_TARGET`, `INVALID_REQUEST` | Read `error.hint` and `details.reason`. For `move-file` the hint names the next step for that reason; follow it and preview again, or refactor by hand when the hint says so. For other commands the engine cannot do this (for example `class_attribute_not_supported`: `move-symbol` moves only top-level symbols); refactor by hand and verify. |
| `UNSUPPORTED_SYNTAX` | The engine cannot parse this file; refactor by hand and verify. |
| `PLAN_STALE` | Files changed after the preview. Preview again; never edit the plan. |
| `PLAN_ALREADY_APPLIED` | The plan was already applied; check `git diff`. |
| `PATH_OUTSIDE_ROOT`, `PATH_IS_SYMLINK` | Use paths inside `--root` that are not symbolic links. |
| `STATE_DIR_INSIDE_TARGET` | Set the SEM_REFACTOR_STATE_DIR environment variable to a directory outside the target. |
| `STATE_DIR_UNWRITABLE` | The state directory cannot be written, for example inside a sandbox. Set the SEM_REFACTOR_STATE_DIR environment variable to a writable directory outside the target and its Git worktree, and use the same value for the preview and the apply. |
| `APPLY_LOCKED` | Another apply is running on this root; wait and retry. |
| `BACKEND_START_FAILED`, `UNSUPPORTED_ENGINE` | Run `doctor` and follow its hints. |
| `BACKEND_TIMEOUT` | Retry with a larger `--timeout`. |
| `BACKEND_RACE` | Files changed during the preview; preview again. |
| `APPLY_FAILED_ROLLED_BACK` | Nothing was changed; read `details`, fix the cause, and preview again. |
| `APPLY_FAILED_PARTIAL` | Stop. Show `details` to the user and inspect `git status` before anything else. |
| `BACKUP_CORRUPT` | Stop. A backup could not be read or verified, so rollback stopped partway. Show `details.backup_dir` and `details.unrestored` to the user and inspect `git status`. Do not retry the apply or the preview yourself. |

### Package layout refusals

`move-file` stops without writing anything when the package layout does not fit. sem-refactor does not create `__init__.py` for you, because adding one changes how Python and other tools see the directory. Decide, then preview again:

- `namespace_package`: the source directory has no `__init__.py`. A namespace package can be on purpose (for example for pytest import settings or packaging), so check the project before you add one, and ask the user when unsure. If it should be a regular package, add an empty `__init__.py` and preview again.
- `destination_not_in_package`, `source_not_in_package`: a directory at `details.path` has no `__init__.py`. Add an empty one if that directory should be a regular package. If `details.path` is a source folder, do not add one there; choose a destination inside a package.
- `move-symbol` `source_not_in_package`: the source module sits below a directory without `__init__.py` (for example a pytest test directory), so its import name is not fixed. If the project imports modules there by names relative to `details.import_root` (pytest's default prepend mode), preview again with `--source-root` for `details.import_root` added to the existing source roots; do not add `__init__.py` to test directories without asking.
- `destination_inside_source`: a package cannot move into itself. Move it in two steps: first to a free sibling path (`pkg/a` to `pkg/b`), then to the final destination (`pkg/b` to `pkg/a/b`), previewing and applying each step.

If you add an `__init__.py` only to make the move possible, decide after the move whether to keep it, and check `git diff` if you remove it.

Warnings do not block a plan. `LEFTOVER_REFERENCE` marks text that still mentions the old path or name; `LEFTOVER_SCAN_UNAVAILABLE` means the leftover search could not run, so rely on step 5. `COMMENT_REMOVED` marks a comment (such as `# noqa`) that a changed file lost; restore it where it is still needed.

## Blind spots

Static analysis cannot rewrite references held in strings or resolved at runtime. After every refactoring, check these by hand:

- Python: `importlib.import_module(...)`, `unittest.mock.patch("pkg.mod.Name")` strings, Celery task names, SQLAlchemy string references, and entry points in `pyproject.toml` or `setup.cfg`.
- TypeScript: dynamic `import(...)`, `vi.mock(...)` and `jest.mock(...)` paths, Vite `import.meta.glob(...)`, `package.json` `exports`, and file-based routing (for example Next.js).
- Both: re-exports in `__init__.py` and barrel `index.ts` files, and projects with several `tsconfig` files (tests, Playwright, Storybook); verify each configuration.

## Rules

- Always preview before `apply`, and apply only plans you have read.
- Never edit a saved plan or its diff by hand.
- Never add sem-refactor or its engines to the target's dependencies; it runs from its own installation.
