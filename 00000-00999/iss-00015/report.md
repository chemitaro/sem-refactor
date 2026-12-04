---
種別: レポート（Issue）
ID: "iss-00015"
関連GitHub: ["#15"]
最終更新: "2026-12-04"
依存: ["requirement.cue", "design.cue", "plan.cue"]
---

# Result Summary

詳細: [Report Guide](../../../docs/authoring/report.md)

## Outcome

- README を利用者向けに書き直し（英語の前提・導入・Agent Skill・Quick start・Commands・Safety guarantees・Supported scope and known limitations・Troubleshooting、日本語の開発の節）、`docs/reference.md` を追加し、README の印の付いた10個の囲みを外部インストールの上で実行する端から端のテスト（`tests/e2e/`）と CI の `e2e` のジョブ（ubuntu-latest・macos-latest）を追加した。実装は Codex gpt-6.2-sol / medium（ctx_748fc1558702、4ac7793・8425310・f5e0a36・07a1949・370ff70）。
- PR: https://github.com/chemitaro/sem-refactor/pull/25（head 370ff70、記録だけのコミットなし）。

## Verification

- 最終品質ゲート iss-00015-fqg1 は 370ff70 で合格（attempt 01、quality-gate-reviewer Opus 5.5 / medium、6観点、P0〜P2 0・P3 1、test_commands 7件すべて終了コード 0）。closure は worktree の `.workbench/final-quality-gate/iss-00015-fqg1/closure.md`。P3 FQG-001：既存の `~/.claude/skills/semantic-refactoring` がディレクトリのとき、README の `ln -sfn` はそれを置き換えない（説明の軽微な食い違い）。
- PR #25 の CI：run 47340075059（pull_request、head 370ff70）で checks の4ジョブ（ubuntu・macOS × Python 3.11・3.14）と e2e の2ジョブ（ubuntu-latest・macos-latest）がすべて success。watch-pr-checks exit 0、OBSERVED_CI_PASS、MERGEABLE・CLEAN（2026-12-04T13:10Z 観測）。CI のログに事故の環境変数の名前は現れない（grep 0件）。
- 開始点 `105b1d7`: `uv sync --locked`、`uv run ruff check`、`uv run ruff format --check`、`uv run pyright`、`uv run pytest`、`git diff --check 105b1d7` は終了コード 0（740 passed、127 skipped）。`SEM_REFACTOR_E2E=1 uv run pytest tests/e2e -v` は対象なしで終了コード 4。
- S-01（`4ac7793e66305e797f7a977ff7a4cf98d1f73e59`）: `uv sync --locked`、`uv run ruff check`、`uv run ruff format --check`、`uv run pyright`、`uv run pytest`、`git diff --check 105b1d7` は終了コード 0。pytest は 752 passed, 127 skipped, 2 warnings in 75.14s (0:01:15)。
- S-02（`842531045d449fa6f284a190bdd316560829c0b1`）: `uv sync --locked`、`uv run ruff check`、`uv run ruff format --check`、`uv run pyright`、`uv run pytest`、`git diff --check 105b1d7` は終了コード 0。pytest は 754 passed, 127 skipped, 2 warnings in 97.72s (0:01:37)。
- S-03（`f5e0a36c984c1e84e03cbb2dcc82c36ce6f19162`）: `uv sync --locked`、`uv run ruff check`、`uv run ruff format --check`、`uv run pyright`、`uv run pytest`、`SEM_REFACTOR_E2E=1 uv run pytest tests/e2e -v`、`git diff --check 105b1d7` は終了コード 0。pytest は 758 passed, 128 skipped, 2 warnings in 78.72s (0:01:18)、1 passed in 13.53s。
- S-04（`07a194951e2cb888f6908fa32f7a2680a9276cd5`）: `uv sync --locked`、`uv run ruff check`、`uv run ruff format --check`、`uv run pyright`、`uv run pytest`、`SEM_REFACTOR_E2E=1 uv run pytest tests/e2e -v`、`git diff --check 105b1d7` は終了コード 0。pytest は 759 passed, 128 skipped, 2 warnings in 94.27s (0:01:34)、1 passed in 16.28s。
- S-04 の clean HEAD を外部インストールして README e2e を再実行し、両言語が合格した。

## Residual Risks / Follow-ups

## レビュー記録

- 仕様のレビュー（spec-reviewer、Opus 5.5 / medium、standard）：round 1 で合格（2026-12-04）。P0・P1 0、P2 2、P3 0。結果は worktree の `.workbench/spec-review/iss-00015/round-1.json`（`round-1.check.json` は exit 0）。
  - 固定（sha256）：requirement.cue `2e297ee97c4e713f350a1a273f07a16bb95e2aa339e1d25df7bed57c658694e1`、design.cue `8be9088fa2655f37c36408a75c8da221dac55b0965df3279bd7d04c31ae94a38`、plan.cue `058907e0bbcfda33337bb0568819f820d4613d46b3ec3e2f1e59eddb2580ae87`。
  - P2 の解釈（意味を変えない。実装担当の依頼書で指示）：(1) F-03 の「一時ディレクトリの中だけに書く」は、対象・Skill の導入先・状態ディレクトリ・ツールの導入先・作業ツリーを指す。ダウンロードのキャッシュ（呼び出し元の `UV_CACHE_DIR`、`XDG_CACHE_HOME`）は共有してよい。(2) T-07 の本物の HOME の不変の確認は、`~/.agents/skills/semantic-refactoring`、`~/.claude/skills/semantic-refactoring`、`~/sem-refactor-demo` の有無と中身だけを比べる（~/.claude 全体は比べない）。

- 仕様の変更（実装の後、2026-12-04）：実装中の失敗の表示に呼び出し元の環境の値が出た事故を受けた統括の指示で、design.cue D-05 の子プロセスの環境を許可リストで組み立てる形に変え、plan.cue T-07 を合わせた。あわせて round 1 の P2 2件の解釈を requirement.cue F-03 と plan.cue T-07 の文言に入れた。round 2 は検証器で無効（題名の長さ）、round 3 で合格（P0〜P3 0）。結果は `.workbench/spec-review/iss-00015/round-3.json`（`round-3.check.json` は exit 0）。
  - 固定（sha256）：requirement.cue `04ae49408d3d59081b1ad6499f23c7d278625c0ab922d24592d79a2f6fcd97bb`、design.cue `be9cf86c6fa8617658f689dccb9c86c5c6f653e18f488af2ab078b31e094c50a`、plan.cue `0b3a85573e2505edd324cc04120c51b88daf6b9aa94de44fa80ad350024850ed`。セッションの値と手順の割り当ては変わらない。

## 逸脱と判断

- Homebrew の Node.js は libsimdjson の欠落で起動できなかった。nodenv の Node.js 24.14.0 の実体がある bin を PATH の先頭にして検査した。既定の pytest で TypeScript の結合テスト用パッケージが不足した場合のスキップは、開始点で再現した。
- e2e の fixture は実際の適用結果からコピーし、両言語で Cart の改名、inventory へのファイル移動、labels への describe の移動、利用側の import を確認した。
- TypeScript バックエンドも一時ディレクトリ内で作業するように TMPDIR を指定した。シェルの初期化ファイルと外部 Git 作業ツリーの指定を継承しないようにした。
- 初回の意図した失敗で pytest がテスト引数の環境を表示し、呼び出し元の認証情報の値が Codex の会話記録にツール実行結果として入った。この実行の出力はファイルへリダイレクトしていない。コミット差分と本報告書に値がないことを確認した。その他の保存先は未確認。
- 対策（`370ff7063e95e00c76f602b8d3b22ee4d56940ab`）として、改訂版 D-05 の許可リスト16件だけを子プロセスに必要に応じて写し、HOME・ツール導入先・状態・一時ファイルの場所をテスト用に指定した。T-07 の回帰テストでは、非許可のダミー認証情報、VIRTUAL_ENV、XDG_STATE_HOME が渡らず、失敗メッセージにダミー値が入らないことを確認した。検証自体も認証情報を引き継がない環境で実行し、test_commands 7件は終了コード0。既定 pytest は759件合格・128件スキップ、macOS の README e2e は両言語に合格した。
- fixture 未作成を確認する実行中に文書の編集が重なり、作業ツリーの不変検査が差分を検出した。作業ツリーを固定して再検証した。
