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

Python バックエンドは CLI の環境に入る `rope>=1.15,<2` を使います。`--source-root` は対象ルート内のソースディレクトリを指定するオプションで、複数回指定できます。省略時は対象ルートと、存在する場合は `src/` を使います。
`--python-venv` は依存の参照に使う仮想環境を指定するオプションです。省略時は対象ルート内の `.venv` を探します。Rope はその環境の `site-packages` を読み取ります。

`move-file --language python` は、`.py` モジュールと `__init__.py` を持つパッケージを移動・改名します。`--to` には移動後のパスそのものを指定します。名前空間パッケージ、単独の `.pyi`、`__init__.py` 自体の移動・改名は対象外です。

移動先の source folder より下に新しいディレクトリが必要な場合は、そこに空の `__init__.py` を作成します。source folder の直下への移動や、移動元・移動先の親までの途中に `__init__.py` がない既存のディレクトリがある移動は、`UNSUPPORTED_TARGET` で止まります。同じディレクトリ内での改名は対象です。

Rope が書き換えられず旧名が残る import や、移動で参照先が変わる相対 import を検出すると、プランを生成せずに `UNSUPPORTED_TARGET` を返します。診断には最終パスと行番号が含まれます。

`move-symbol --language python` は、モジュール直下のクラス、関数（`async def` を含む）、値を持つ単一の名前への代入を1つ移動します。`--symbol` に名前を、`--from` と `--to` にモジュールの `.py` パスを指定します。移動先は既存のモジュールか、すでに存在するディレクトリ内の新しいモジュールです。`__init__.py` と `.pyi` は移動元・移動先に指定できません。

各モジュールには、それを含む最も深い source folder が使われます。親ディレクトリはその source folder 自体か、そこから `__init__.py` を持つパッケージが連なる場所である必要があります。source folder 自体に `__init__.py` がある場合は対象外です。

名前を指定した import は、相対パス、別名、関数や `try` の中、再エクスポート、複数の名前を含む文にも対応します。分割でほかの文に影響する場合や、書き換えで文中のコメントが失われる場合は `UNSUPPORTED_TARGET` を返します。移動元からのスター import、移動元で名前を列挙する `__all__` や `global`、ほかの文と同じ行の定義も操作を停止します。
宣言名のソース上の綴りが NFKC 正規形と異なる場合、Rope 1.16.0 では `ENGINE_ERROR` になることがあります。

計算後に旧位置の import や属性参照が残る場合、移動が不完全な場合、新たに循環 import や移動先の名前の衝突が発生した場合、他ファイルが使う import が消えた場合は `UNSUPPORTED_TARGET` を返します。Rope がほかの未使用 import を消した場合は `IMPORT_REMOVED` をプレビューに表示します。

TypeScript の `rename-symbol`、`move-file`、`move-symbol` は、探索したすべての tsconfig の文脈で計算します。`--tsconfig` で計算する設定を選べます。文脈間で編集結果が食い違うと `PLAN_CONFLICT` で止まります。

`move-symbol --language typescript` は、トップレベルの宣言1つを既存または新規のファイルへ移します。`export default` と、1つの文で複数の名前を宣言する場合は対象外です。対象の TypeScript は 5.5 以上が必要です。5.1〜5.4 では `UNSUPPORTED_ENGINE` を返します。

移動先に同じ名前の宣言や import があると `DESTINATION_EXISTS` で止まります。該当する import は削除してから移してください。移す名前の直接の再エクスポート（`export { x } from "..."`）が書き換わらないときは、移動元以外の barrel からの再エクスポートも含めて `UNSUPPORTED_TARGET`（`reference_not_updated`）で止まります。import と `from` のない export の2文に書き換えてから移してください。

TypeScript の `move-symbol` の `leftover_patterns` は空です。移動元に残る宣言への `export` の追加や、移動先から移動元への循環 import は tsserver の結果をそのまま使います。`export *` の barrel を通した import が移動で壊れても、プレビューは成功する場合があります。適用後に型検査とテストで確かめてください。

手元の対象を診断するときは `uv run sem-refactor doctor --root <dir>` を実行します。
共通の診断に続いて言語ごとの結果が返り、未インストールのバックエンドは `BACKEND_START_FAILED` と表示されます。診断結果は出力の `result.checks` の各項目で確認できます。

適用時はファイルを置き換える直前に内容とパスの境界を照合します。その照合後の短い間に、
別プロセスが同じファイルに書き込んだり、途中のディレクトリを置き換えたりする競合は保証の対象外です。
適用時のロックは助言的で、同じルートに対する sem-refactor の適用を排他します。

## License

MIT — see [LICENSE](LICENSE).
