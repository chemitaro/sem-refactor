---
種別: レポート（Issue）
ID: "iss-00008"
関連GitHub: ["#8"]
最終更新: "2026-12-04"
依存: ["requirement.cue", "design.cue", "plan.cue"]
---

# Result Summary

詳細: [Report Guide](../../../docs/authoring/report.md)

## Outcome

## Verification

## Residual Risks / Follow-ups

## レビュー記録

- 仕様のレビュー（spec-reviewer、Opus 5.5 / medium、standard）：round 2 で合格（2026-12-04）。P0〜P2 0、P3 2。結果は worktree の `.workbench/spec-review/iss-00008/round-2.json`（`round-2.check.json` は exit 0）。
  - 経過：round 1 合格（P2 6、P3 1）。すべて正しいと判断して直し（`review-response.md`）、round 2 で全体を確かめ直した。
  - 固定（sha256）：requirement.cue `368d17e8bd03a570127f8cf950aeb526e4fdab4cfebacfd2dfdab62f87d53ca5`、design.cue `dc077d03792005c764764c3fdff99e9af62cde1634ba50b9d4f80d3b7827c248`、plan.cue `fde91564493eab3b41349d31ec8edb5f94a5645ad810f1ef450937f8d34e6c2c`。
  - round 2 の P3 の解釈（意味を変えない。実装担当の依頼書で指示）：(1) ChangePlan の `engine.version` は D-03 のとおり `importlib.metadata.version("rope")`（D-04 手順4の `rope.VERSION` の記述より D-03 を優先）。(2) T-07 は、テストで rope を import せず、D-04 末尾の「操作の関数を差し替え、影のファイルを直接動かして ResourceEvent の列を返す」形と、engine.py の公開の関数を通した形で確かめる。

- 区切りのレビュー CP-1（code-reviewer、Opus 5.5 / medium、standard。範囲 7ae5784..22d0722、S-01〜S-02）：round 1 で合格（2026-12-04）。標準の観点 P0〜P3 0、仕様の観点 P0/P1 0、P2 1（T-07 の本物の Rope の移動・削除・フォルダーの展開の経路が未検証）。結果は worktree の `.workbench/code-review/iss-00008-cp1/round-1-standards.json` と `round-1-spec.json`（どちらも `.check.json` は exit 0）。P2 は計画の T-07 の範囲なので、S-03 と一緒に足すよう実装担当に依頼した。タスク担当の確認: 22d0722 で test_commands の6つが終了コード0（pytest 420 件成功、pyright 0 件）。

## 実装記録

- S-01 `1ba730f58f13896ba4860060dd09210acc18120e`。Python バックエンドの JSON 入口、環境解決、doctor を実装。T-01〜T-06 を検証。標準出力はテキストとファイル記述子の両方を標準エラーへ退避し、想定外の例外の traceback を標準エラーに残す。旧テストの未導入ケースは `find_spec` で再現する。
  - 開始時は macOS / Python 3.15.2 で `uv sync --locked`、`uv run ruff check`、`uv run ruff format --check`、`uv run pyright`、`uv run pytest`（376件）、`git diff --check 7ae5784` がすべて成功。既存の失敗なし。
  - 同環境で S-01 の `uv sync --locked`、`uv run ruff check`、`uv run ruff format --check`、`uv run pyright`、`uv run pytest`（412件）、`git diff --check 7ae5784` がすべて成功。
- S-02 `22d072237e91990ef89b5fd1016c634cbec89384`。影のコピー、ファイル単位の ResourceEvent から ChangePlan への変換、競合検出、Rope Project の作成と終了を実装。T-07〜T-08 を検証。コピー時はディレクトリ記述子を使い、祖先も含めてシンボリックリンクをたどらない。Rope のソースフォルダーが空の場合は影に対応するディレクトリを作る。テストは型付きの公開インターフェースを使い、変換の検査では操作関数を差し替える。
  - macOS / Python 3.15.2 で `uv sync --locked`、`uv run ruff check`、`uv run ruff format --check`、`uv run pyright`、`uv run pytest`（420件）、`git diff --check 7ae5784` がすべて成功。Rope 1.16.0 の Project 初期化で DeprecationWarning 1件。
- S-03 `dfe5a35c57ac7a820d27273779ba7eb4aeddc39c`。AST のスコープ内でシンボルを解決し、名前の衝突、Rope に渡す文字オフセット、旧修飾名、確定できない参照の警告、構文・エンジンエラーの応答を実装。T-09〜T-11 と T-15 を検証。Rope の既定の対象に `.pyi` を追加した。モジュールを値として持つ束縛の改名で Rope が付加するファイル移動は除き、宣言と参照を更新する。
  - CP-1 の P2 に対応。型付きの `ProjectSession.apply_changes` を通し、本物の Rope の内容変更、ファイル移動、フォルダー移動・削除を適用した。フォルダー内の相対パスの展開、CRLF の保持、統合核の ChangePlan 検証を回帰テストで確認。テストモジュールから Rope を import していない。
  - macOS / Python 3.15.2 で `uv sync --locked`、`uv run ruff check`、`uv run ruff format --check`、`uv run pyright`、`uv run pytest`（459件）、`git diff --check 7ae5784` がすべて成功。Rope 1.16.0 の Project 初期化で DeprecationWarning 2件。
- S-04 `d7409a218803914ca6976abe6e2c05fc53d51495`。関数とメンバーの fixture を一時 Git リポジトリに写し、本物のバックエンドでプレビュー、警告、apply 後のバイト列と Git 状態を検証した。対象を指す `.pth` を追加しても ChangePlan が一致することを確認した。README の開発節に Rope の依存、Python オプション、fixture の実行方法を記載。T-12〜T-14 を検証。
  - macOS / Python 3.15.2 で `uv sync --locked`、`uv run ruff check`、`uv run ruff format --check`、`uv run pyright`、`uv run pytest`（462件）、`git diff --check 7ae5784` がすべて成功。Rope 1.16.0 の Project 初期化で DeprecationWarning 2件。開始時からの既存の失敗なし。
  - 追加の macOS 検証は `uv run --locked --no-python-downloads --python <版> pytest -q tests/test_python_backend.py tests/test_python_environment.py tests/test_python_symbols.py tests/test_python_workspace.py tests/test_python_integration.py`。Python 3.11.10 は85件成功、`type` 文のテスト1件は版の条件でスキップ。Python 3.14.10 は86件成功。
