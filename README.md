# sem-refactor

`sem-refactor` is an externally installed CLI for renaming symbols and moving files
or symbols in Python and TypeScript projects. It uses Rope for Python and the target
project's tsserver for TypeScript to compute import and reference updates.

The CLI saves a plan and unified diff outside the target. Its language backends
compute edits, and the shared CLI checks and applies them on request. The bundled
Agent Skill gives coding agents the same preview and apply workflow.

## Requirements

- Python 3.11 or later, uv, Git, and `jq` for the commands below.
- For the TypeScript example, Node.js 20 or later and npm.

## Install

Run this from a shell with uv's tool bin directory on `PATH`. Use
`uv tool update-shell` and open a new shell if the installed command is missing.

<!-- e2e:install -->
```sh
uv tool install git+https://github.com/chemitaro/sem-refactor
sem-refactor --help
```

## Agent Skill

Install the bundled Skill in `~/.agents/skills/semantic-refactoring` and link it
into Claude Code's user skills directory. If the Claude Code path already exists,
inspect it using the steps below before creating the link.

<!-- e2e:skill -->
```sh
sem-refactor install-skill
mkdir -p ~/.claude/skills
ln -sfn ~/.agents/skills/semantic-refactoring ~/.claude/skills/semantic-refactoring
```

### If the Claude Code path already exists

When the destination is an existing directory, `ln -sfn` creates a link inside
that directory. Inspect the destination first.

```sh
ls -ld ~/.claude/skills/semantic-refactoring
```

For a symlink, check the destination after `->`. Keep the link if it already
points to `~/.agents/skills/semantic-refactoring`. For a directory, review its
contents.

To replace a different link or a directory, move it to a backup path before
creating the link. Replace `YYYYMMDD` with the date and choose a different backup
name if that path already exists.

```sh
mv ~/.claude/skills/semantic-refactoring ~/.claude/skills/semantic-refactoring.bak-YYYYMMDD
ln -sfn ~/.agents/skills/semantic-refactoring ~/.claude/skills/semantic-refactoring
ls -ld ~/.claude/skills/semantic-refactoring
```

## Quick start

The examples create two new projects under `~/sem-refactor-demo`. Run them in
order for each language and use a fresh path if you already have files there.
Each refactoring command previews a plan. Review the counts, `warnings`, and the
unified diff at `diff_path` before passing the `plan_id` to `apply`. For example,
a preview's `result` can look like this.

```json
{
  "plan_id": "20261009T120000Z-9287fca6",
  "operation": "rename-symbol",
  "language": "python",
  "files_changed": 2,
  "files_moved": 0,
  "files_created": 0,
  "files_deleted": 0,
  "warnings": [],
  "warnings_truncated": 0,
  "diff_path": "/tmp/sem-refactor-state/plans/20261009T120000Z-9287fca6/diff.patch"
}
```

The examples pair each preview with its apply command so you can run them
sequentially. For your own project, run and inspect each preview before applying.
The target stays unchanged until `apply`. The CLI never stages or commits files.

### Python

<!-- e2e:python-setup -->
```sh
mkdir -p ~/sem-refactor-demo/python && cd ~/sem-refactor-demo/python
git init -q
mkdir -p shop
cat > shop/__init__.py <<'EOF'
"""Demo shop package."""
EOF
cat > shop/models.py <<'EOF'
class Basket:
    def __init__(self, item: str) -> None:
        self.item = item
EOF
cat > shop/pricing.py <<'EOF'
def describe(item: str) -> str:
    return f"Item: {item}"
EOF
cat > shop/labels.py <<'EOF'
SUFFIX = "!"
EOF
cat > app.py <<'EOF'
from shop.labels import SUFFIX
from shop.models import Basket
from shop.pricing import describe

print(describe(Basket("tea").item) + SUFFIX)
EOF
```

<!-- e2e:python-doctor -->
```sh
sem-refactor doctor --root ~/sem-refactor-demo/python
```

Check the common and Python diagnostics. Then rename `Basket` to `Cart`, move
its module into `shop.inventory`, and move `describe` into `shop.labels`.

<!-- e2e:python-refactor -->
```sh
cd ~/sem-refactor-demo/python
plan=$(sem-refactor rename-symbol --root . --file shop/models.py --symbol Basket --to Cart | jq -r .result.plan_id)
sem-refactor apply --root . --plan "$plan"
plan=$(sem-refactor move-file --root . --from shop/models.py --to shop/inventory/models.py | jq -r .result.plan_id)
sem-refactor apply --root . --plan "$plan"
plan=$(sem-refactor move-symbol --root . --from shop/pricing.py --symbol describe --to shop/labels.py | jq -r .result.plan_id)
sem-refactor apply --root . --plan "$plan"
```

Compile the demo and check that the imports and execution still produce `Item: tea!`.

<!-- e2e:python-verify -->
```sh
cd ~/sem-refactor-demo/python
python3 -m compileall -q .
output=$(python3 app.py)
printf '%s\n' "$output"
test "$output" = 'Item: tea!'
```

### TypeScript

<!-- e2e:typescript-setup -->
```sh
mkdir -p ~/sem-refactor-demo/typescript && cd ~/sem-refactor-demo/typescript
git init -q
mkdir -p src
cat > .gitignore <<'EOF'
node_modules/
EOF
cat > tsconfig.json <<'EOF'
{
  "compilerOptions": {
    "strict": true,
    "noEmit": true
  },
  "include": ["src"]
}
EOF
cat > src/cart.ts <<'EOF'
export class Basket {
  constructor(public readonly item: string) {}
}
EOF
cat > src/pricing.ts <<'EOF'
export function describe(item: string): string {
  return `Item: ${item}`;
}
EOF
cat > src/labels.ts <<'EOF'
export const suffix = "!";
EOF
cat > src/app.ts <<'EOF'
import { Basket } from "./cart";
import { suffix } from "./labels";
import { describe } from "./pricing";

export const message = describe(new Basket("tea").item) + suffix;
EOF
npm install --no-save --no-package-lock typescript@5.9.3
```

<!-- e2e:typescript-doctor -->
```sh
sem-refactor doctor --root ~/sem-refactor-demo/typescript
```

Check the common and TypeScript diagnostics. Then rename `Basket` to `Cart`,
move its file into `src/inventory`, and move `describe` into `src/labels.ts`.

<!-- e2e:typescript-refactor -->
```sh
cd ~/sem-refactor-demo/typescript
plan=$(sem-refactor rename-symbol --root . --file src/cart.ts --symbol Basket --to Cart | jq -r .result.plan_id)
sem-refactor apply --root . --plan "$plan"
plan=$(sem-refactor move-file --root . --from src/cart.ts --to src/inventory/cart.ts | jq -r .result.plan_id)
sem-refactor apply --root . --plan "$plan"
plan=$(sem-refactor move-symbol --root . --from src/pricing.ts --symbol describe --to src/labels.ts | jq -r .result.plan_id)
sem-refactor apply --root . --plan "$plan"
```

Check the resulting project with the same TypeScript installation.

<!-- e2e:typescript-verify -->
```sh
cd ~/sem-refactor-demo/typescript
./node_modules/.bin/tsc --noEmit -p .
```

## Commands

| Command | Purpose |
| --- | --- |
| `doctor` | Diagnose the target root, state directory, and language backends. |
| `rename-symbol` | Preview a symbol rename and reference updates. |
| `move-file` | Preview a file or directory move and import updates. |
| `move-symbol` | Preview moving one symbol to another module. |
| `apply` | Apply a saved plan after validating it against the target. |
| `install-skill` | Install or update the bundled Agent Skill. |

See the [CLI reference](docs/reference.md) for options and output fields.

## Safety guarantees

- Previews put plans and diffs in an external state directory. Installing or
  running the tool adds no refactoring dependencies, lockfile changes,
  `.ropeproject/`, or plan caches to the target.
- Apply checks content hashes, paths, and worktree boundaries before writing.
  It applies the whole plan or rolls back completed writes on failure. If
  rollback itself fails, the CLI reports `APPLY_FAILED_PARTIAL` and identifies
  affected paths.

## Supported scope and known limitations

### General

- Static analysis may miss dynamic imports, string references such as test
  mocks and entry points, and runtime or framework conventions. Inspect the
  diff, search for old names, and run the target's own tests.
- The apply lock is an advisory lock shared by sem-refactor applies to the same
  root. A different process can still write a file or replace an ancestor
  directory in the short interval after the final check.
- The leftover scan matches text. A new name starting with the old name can
  produce a `LEFTOVER_REFERENCE` warning even when the rewrite is correct.
- For a dotted name such as `pkg.old`, the leftover scan also matches the
  regular-expression forms `pkg\.old` and `pkg[.]old`. It cannot find a path
  split into tuples (`("pkg", "old")`), built with `Path("pkg") / "old"` or
  other `Path(` calls, joined from several strings, or spread across
  alternatives in a regular expression. Search for those by hand, and make
  tests that scan for files or modules assert that they find at least one.
- With `install-skill --force`, keep the state directory and Skill destination
  disjoint. Case aliases on a case-insensitive filesystem can evade the overlap
  check.

### Python

- The CLI requires Rope 1.16.0. Python file moves use a version-specific fix
  for argument annotations containing keyword arguments. By default it searches the
  target root and an existing `src/`. Repeat `--source-root` to choose directories
  inside the target. Rope reads `site-packages` from the target's `.venv` or from
  the environment you pass with `--python-venv`.
- File moves support `.py` modules and regular packages. Moving a
  namespace package, a standalone `.pyi`, `__init__.py` itself, or a module into the
  source folder's top level is unsupported. sem-refactor does not create
  `__init__.py` to make such a move possible; it stops, and `error.hint`
  explains the next step for each `details.reason`. Moving `a.py` leaves a matching
  `a.pyi` in place. A new destination subpackage can get an empty `__init__.py`.
  Existing package directories below the source folder must have one.
- A file move is refused with `UNSUPPORTED_TARGET` if the engine detects old
  imports or relative imports that would resolve differently after moving.
  Imports inside functions are among the positions Rope can leave untouched.
- File moves rewrite each import where it stands. By default Rope 1.16
  (`pull_imports_to_top=True`) lifts every top-level import of a changed file
  into one block at the top, which breaks imports placed after `sys.path`
  changes or other setup code, and empties a file containing only a newline.
  sem-refactor turns this setting off for file moves. Symbol moves keep Rope's
  default because they rely on it to place new imports, so imports in files
  changed by `move-symbol` can still move to the top block; check the diff.
- When a module moves to another package, Rope rebuilds an import that takes
  the module from its parent package, such as `from pkg.old import rec`. The
  statement stays in place, but its trailing comment (such as `# noqa`) is
  lost and several such statements from the same parent are merged into one.
  The plan reports each lost comment as a `COMMENT_REMOVED` warning; restore
  the comment by hand if you need it.
- Moves rewrite import paths but do not sort or rewrap imports. Run the
  target's formatter on the changed files afterwards, for example
  `ruff check --select I --fix <changed files>`.
- Rename skips method overrides in subclasses and refuses property renames with
  `UNSUPPORTED_TARGET`. References inferred only from annotations stay unchanged
  and may generate `UNSURE_REFERENCE`. A Python source file containing NUL bytes
  is refused with `UNSUPPORTED_SYNTAX` when the operation needs to parse it.
- Symbol moves cover top-level classes, functions, including async functions,
  and assignments to a single name. Source and destination must be ordinary
  `.py` modules in an existing directory under the applicable source folder.
  The most deeply nested configured source folder applies to each module and
  must not itself contain `__init__.py`. A source in a directory without
  `__init__.py`, such as a pytest test directory, is refused with
  `source_not_in_package`, because its import name depends on how the code
  runs; `details.import_root` and `error.hint` give the `--source-root`
  workaround. Class members, conditional definitions,
  `__init__.py`, and `.pyi` files are unsupported. A `--symbol` that names a
  class attribute (`Class.attr`, or a name bound only inside a class) is
  refused with `UNSUPPORTED_TARGET` (`class_attribute_not_supported`), and
  `details.classes` names the owning class.
- Symbol moves can rewrite named imports, including aliases, relative imports,
  nested imports, re-exports, and multi-name imports. When a parenthesized
  import gives each name its own trailing comment (such as `# noqa: F401`),
  each comment stays with its name: the moved name gets its own parenthesized
  import from the new module. A comment for the whole statement, after the
  opening parenthesis or after the end of the statement (including the
  trailing comment of a one-line import, such as `# noqa` or
  `# ruff: ignore[...]`), is copied to every statement of the split. Any
  comment that a Python `move-file` or `move-symbol` plan drops from a changed
  file, for example with an import that is no longer needed, is reported as a
  `COMMENT_REMOVED` warning. Star imports from the source,
  relevant `__all__` or `global` declarations, shared definition lines, and
  imports that cannot be split without losing a comment, such as a comment on
  its own line or one shared by several names on a line, prevent the move. The engine also refuses incomplete moves, newly introduced cycles,
  destination name conflicts, and removal of imports that other files use.
  Check for name collisions in consuming modules. `IMPORT_REMOVED` flags other
  imports removed by Rope.
- Python `move-symbol` keeps future statements ahead of ordinary imports
  and keeps type-only dependencies under `TYPE_CHECKING`. A moved annotation
  that directly references a type-only name can enable postponed annotations
  for the whole destination module. Review existing annotations there.
  Planning compiles each rewritten Python file without executing it and
  checks added runtime imports against local definitions and re-exports.
  A name exposed only by a star import or dynamic lookup can be rejected.
  External packages are outside this static check.
- If the destination already imports the same name from the same module
  under `TYPE_CHECKING`, a required runtime import replaces that guarded
  name. For a rejected move, the diagnostic shows the total number of
  issues. The `details.count` field counts issues after the first one.
- A moved definition follows local dependencies needed during module loading.
  Planning checks definition-time names in rewritten modules, including
  class bodies, decorators and defaults. It treats unquoted annotations
  without `from __future__ import annotations` as eager for Python 3.11
  compatibility. This can reject forward annotations valid in Python 3.14.
  The check does not execute calls or predict conditional or dynamic bindings.
- When Rope 1.16 cannot parse a file (for example a declaration whose spelling
  differs from its NFKC form, or a keyword argument with a string in a return
  annotation), Python operations stop with `UNSUPPORTED_TARGET`
  (`engine_cannot_parse`) and list every such file with its line and column in
  `details.files`. Parameters whose annotation contains `=` and that have a
  default, such as `Annotated[str | None, Header(alias="X")] = None`, are
  handled. A UTF-8 BOM at the start of a Python file is kept in rewritten
  content.

### TypeScript

- Use Node.js 20 or later and the target project's `typescript` from 5.1 up to
  but excluding 7. Native TypeScript 7 builds do not provide the required
  `typescript/lib/tsserver.js`. `move-symbol` needs TypeScript 5.5 or later.
  Versions 5.1 through 5.4 return `UNSUPPORTED_ENGINE` for this operation.
- The three operations compute edits across discovered tsconfig contexts.
  Repeat `--tsconfig` to select specific configurations. Conflicting edits
  cause `PLAN_CONFLICT`. Project references can load several projects in one
  tsserver context, so selecting only the parent does not check its edits
  independently against those of each referenced project.
- Invalid or uninspectable tsconfig files can stop a preview, including when
  `tsc --showConfig` fails for an unrelated config. A project with many configs
  may take longer because each context starts a server. The CLI's `--timeout`
  controls how long tsserver requests can run.
- When moving a directory, empty subdirectories can remain at the old path
  with an `EMPTY_DIRECTORY_NOT_MOVED` warning.
- Symbol moves cover a single top-level declaration into an existing or new
  file. `export default` and statements declaring several names are unsupported.
  A matching declaration or import at the destination can cause
  `DESTINATION_EXISTS`. A direct re-export that tsserver cannot update can cause
  `UNSUPPORTED_TARGET` (`reference_not_updated`). A separate import and local
  export can make that reference visible to the engine.
- Symbol moves accept tsserver's changes, which can add exports to remaining
  declarations and introduce circular imports. This operation does not run a
  leftover text scan for the moved name. A move that introduces an error in a
  remaining reference, including through an `export *` barrel, is rejected
  with `MOVE_BREAKS_BARREL`. A file the engine could not verify is reported
  with `BARREL_NOT_VERIFIED`. For a newly created destination file, the check
  ignores unresolved-module diagnostics TS2307 and TS2792. A file with both a
  rewritten direct import and a namespace use through a barrel can escape
  this check. Verify each affected configuration with `tsc --noEmit` and tests.

## Troubleshooting

Run `doctor` and read `result.checks`. For each relevant check with
`status: "error"`, follow its `hint`. An unavailable backend may report
`BACKEND_START_FAILED`. The JSON envelope's `ok` describes whether the command
ran, so read the individual diagnostics as well.

| Exit | Meaning |
| --- | --- |
| 2 | Fix the command arguments or plan ID. |
| 3 | The command refused an unsafe or unsupported request. |
| 4 | A backend, engine, or state-directory operation failed. |
| 5 | Apply failed and rolled back. |
| 6 | Apply failed and could not fully roll back. |

| Code | What to do |
| --- | --- |
| `UNSUPPORTED_ENGINE` | Follow the diagnostics and use a supported engine version. |
| `UNSUPPORTED_TARGET` | Read `error.hint` and `details.reason`. For `move-file`, the hint names the next step for the reason, such as checking whether a directory should get an empty `__init__.py` or moving a package in two steps. Otherwise change the request or make the refactor manually and verify it. |
| `PLAN_STALE` | Preview again against the current files. |
| `STATE_DIR_INSIDE_TARGET` | Set `SEM_REFACTOR_STATE_DIR` to a directory outside the target and its Git worktree. |
| `BACKEND_TIMEOUT` | Check the target and retry with a larger `--timeout` if the CLI deadline is too short. |
| `APPLY_FAILED_PARTIAL` | Stop, inspect `error.details` and `git status`, and recover the affected files before retrying. |
| `BACKUP_CORRUPT` | A backup needed for rollback could not be read or verified, so rollback stopped without writing more. Stop, inspect `error.details.backup_dir`, `error.details.unrestored`, and `git status`, restore the unrestored files by hand (for example with Git), then preview again. Do not retry the apply. |

See the [error code table](docs/reference.md#error-codes) for the full list.

## 開発

Python 3.11 以上と uv を使います。依存関係を準備し、CLI と変更を確認します。

```sh
uv sync --locked
uv run sem-refactor --help
uv run ruff check
uv run ruff format --check
uv run pyright
uv run pytest
git diff --check
```

TypeScript バックエンドの開発とテストには Node.js 20 以上と pnpm を使います。
pnpm と依存パッケージの版は `backends/typescript/package.json` とロックファイルで固定しています。

```sh
cd backends/typescript
pnpm install --frozen-lockfile
pnpm run check
pnpm run build
cd ../..
git diff --exit-code -- src/sem_refactor/backends/typescript/backend.mjs
CI=1 uv run pytest
```

バックエンドのソースを変えた場合は、再ビルドして生成された `backend.mjs` もコミットします。
`CI=1` を指定すると Node.js やテスト用の TypeScript が不足している場合にテストが失敗します。

Skill の正本は `skills/semantic-refactoring/` にあります。
`uv run sem-refactor install-skill --target <一時ディレクトリ> --dry-run` で、導入時の変更予定を確認できます。
テストは `HOME` と `SEM_REFACTOR_STATE_DIR` をテストごとの一時ディレクトリに向けます。
バックエンドのプロトコルテストでは、テスト用の子プロセスで JSON の要求と応答、プレビューの保存、`doctor` の診断を確認します。
Python の結合テストは `tests/fixtures/python/` の対象コードを一時 Git リポジトリに複製します。本物の Python バックエンドでプレビューから `apply` まで実行し、期待するバイト列と Git の状態を検証します。`uv run pytest tests/test_python_integration.py` で実行できます。

README の外部インストールと両言語のデモは
`SEM_REFACTOR_E2E=1 uv run pytest tests/e2e -v` で検証します。
依存パッケージの取得にネットワーク接続が必要です。インストールにはコミット済みの `HEAD` を使います。

## License

MIT. See [LICENSE](LICENSE).
