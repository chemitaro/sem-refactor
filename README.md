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

テストは `SEM_REFACTOR_STATE_DIR` をテストごとの一時ディレクトリに向けます。
バックエンド連携のテストでは、偽の Python・TypeScript バックエンドを子プロセスとして起動し、JSON の要求と応答、プレビューの保存、`doctor` の診断を確認します。
手元の対象を診断するときは `uv run sem-refactor doctor --root <dir>` を実行します。
共通の診断に続いて言語ごとの結果が返り、未インストールのバックエンドは `BACKEND_START_FAILED` と表示されます。診断結果は出力の `result.checks` の各項目で確認できます。

適用時はファイルを置き換える直前に内容とパスの境界を照合します。その照合後の短い間に、
別プロセスが同じファイルに書き込んだり、途中のディレクトリを置き換えたりする競合は保証の対象外です。
適用時のロックは助言的で、同じルートに対する sem-refactor の適用を排他します。

## License

MIT — see [LICENSE](LICENSE).
