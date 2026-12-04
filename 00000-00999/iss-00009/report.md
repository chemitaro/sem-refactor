---
種別: レポート（Issue）
ID: "iss-00009"
関連GitHub: ["#9"]
最終更新: "2026-12-04"
依存: ["requirement.cue", "design.cue", "plan.cue"]
---

# Result Summary

詳細: [Report Guide](../../../docs/authoring/report.md)

## Outcome

- Python バックエンドの move-file：モジュールとパッケージの移動・改名、import の書き換え、移動先の存在（DESTINATION_EXISTS）、新しいディレクトリへの `__init__.py`、パッケージの中のほかのファイルの移動と IGNORED_FILES_NOT_MOVED、leftover_patterns、Rope が書き換えない import の事後の検査（F-04）。実装は Codex gpt-6.2-sol / medium（7a9d9dc、3679f74、21388cb、9cb0c57）、main のマージ 82219e1。

## Verification

- 最終品質ゲート iss-00009-fqg1 は 82219e1 で合格（詳細は `## レビュー記録`）。PR #21（https://github.com/chemitaro/sem-refactor/pull/21）の CI：run 47303250304（head 82219e1）の全ジョブが success。GitHub は MERGEABLE・CLEAN（2026-12-04T09:08Z 観測、watch-pr-checks exit 0、OBSERVED_CI_PASS）。

## Residual Risks / Follow-ups

- source folder の直下への移動と名前空間パッケージをまたぐ移動は UNSUPPORTED_TARGET（Rope 1.16 の modname の制約。Phase 2）。関数の中の import など Rope が書き換えない位置は F-04 で止まる（変換は Phase 2）。
- 統合核の残りの検出は部分文字列で照合するので、新しい名前が旧名で始まると誤った LEFTOVER_REFERENCE が出る（統合核の改善の提案）。
- `a.py` の移動で同名の `a.pyi` は動かない。

## レビュー記録

- 仕様のレビュー（spec-reviewer、Opus 5.5 / medium、standard）：round 2 で合格（2026-12-04）。P0〜P1 0、P2 1、P3 1。結果は worktree の `.workbench/spec-review/iss-00009/round-2.json`（`round-2.check.json` は exit 0）。
  - 経過：round 1 は不合格（P1 1、P2 1、P3 2）。P1（Rope の `MoveModule` が source folder と名前空間を見ずに新しいモジュール名を作る）を Rope 1.16 で再現し、移動を通常のパッケージの連なりの中に限る規則（destination_not_in_package、source_not_in_package、source_folder_is_package）を足した。P2・P3 も直した（`review-response.md`）。
  - 固定（sha256）：requirement.cue `5b776e25c9c9b283c6a58ab470a3983ec0fb3b911ab2f0969ae4799b537656bf`、design.cue `e554784f385bed1f133b94dcf5140ab3696bb844a7ba3ff1b6dd6087ed138584`、plan.cue `888080581a0922493b117f8eb8f8e62e94b2b4b444299aa8da70f8a10353d17a`。
  - round 2 の P2・P3 の解釈（意味を変えない。実装担当の依頼書で指示）：(1) `source_folder_is_package` の適用範囲は design.cue D-05 手順4a（S と、P != S' のときの S'）に従う（requirement F-02 の要約より具体的な design を優先。P == S' のときも Q を含む S の確かめで足りる）。(2) S-03 の README の制限には、source folder の直下への移動と `__init__.py` のない途中のディレクトリをまたぐ移動の制限も書く。

- 仕様の変更と再レビュー（2026-12-04）：実装担当が S-02 の途中で、Rope 1.16 が関数の中の相対 import を書き換えず、壊れたプランが警告なしに通ることを再現した（S-02 の途中のコミット 3679f74）。タスク担当が「検出して止める」に決め、移動の後の import の事後の検査（requirement F-04、design D-08、plan T-12）を足した。round 3 は不合格（P1 1：移動で上がりすぎになる相対 import を飛ばす。P2 1、P3 1）、直して round 4 で合格（P0〜P3 0）。結果は `.workbench/spec-review/iss-00009/round-4.json`（`round-4.check.json` は exit 0）、経過は `review-response.md`。
  - 新しい固定（sha256）：requirement.cue `f0bd3f619ac14f76a1ffdc070a8102d6a86668e6435484b6945aa15db29ed3b6`、design.cue `051bc33e6a57a4ea4f99c4ccc7f1b6e1ff836bd380a20352ca65d8a6f50ed97f`、plan.cue `62c0e2ce086140880aeaf1e7c9866b2d948bf011e4c0bb143fc366dc51545206`（plan.cue は status の更新を除く）。セッションの値と手順の割り当ては変わらない。round 2 の P2・P3 の解釈は、この変更で文書に入った。

- 最終品質ゲート（キャンペーン `iss-00009-fqg1`、standard、second_opinion none）：attempt 1 で合格（2026-12-04）。合格したコミット 82219e1d82831e221ae92690b0c3ff9a5398df8b（S-03 の 9cb0c57 の後に、main が iss-00011 のマージで進んだため origin/main を競合なしでマージしたもの。ゲートはマージの後のコミットで行った）。
  - 主レビュー（quality-gate-reviewer、Opus 5.5 / medium）：pass、P0〜P3 0、coverage complete（`attempts/01/review.check.json` exit 0）。
  - テストの列：6コマンドがすべて終了コード0（pytest 613 件成功、59 件スキップは手元に pnpm の依存がない TypeScript のテスト。`attempts/01/tests/manifest.check.json` exit 0）。
  - closure は worktree の `.workbench/final-quality-gate/iss-00009-fqg1/closure.md`。

## 実装記録

- S-01 `7a9d9dc4377958b88d550f0f6c55d312ef051160`。move-file の要求検証、移動先と中間パスの存在判定、モジュールの移動・改名、空の `__init__.py` 作成、旧モジュールパスの報告を実装した。T-01〜T-05 を検証。移動と改名は影で順に実行し、元のファイル単位の変更プランへ変換する。Rope が選ぶ絶対・相対 import の形をテストで確認した。
  - 開始時は macOS / Python 3.15.2 で `uv sync --locked`、`uv run ruff check`、`uv run ruff format --check`、`uv run pyright`、`uv run pytest`（531件）、`git diff --check ab48c55` がすべて成功。既存の失敗なし。記録は `.workbench/implement/iss-00009/start.md`。
  - 同環境で S-01 の同じ6コマンドがすべて成功。pytest は570件成功、Rope 1.16.0 の既存の DeprecationWarning は2件。TDD の入口で、move-file の不正な引数が未実装の応答になる失敗を確認し、引数検証を実装して成功を確認した。

- S-02 `3679f7474161d9b271a832d0046341b44687acdd`。パッケージの移動・改名、バイナリを含む移動対象の拡張、外向きのトップレベル相対 import の変換、シンボリックリンクの拒否と除外ファイルの警告を実装した。T-06〜T-08 を検証。除外ファイルの確認ではディレクトリ記述子を使い、リンク先をたどらず例示を最大5件とする。
  - macOS / Python 3.15.2 で `uv sync --locked`、`uv run ruff check`、`uv run ruff format --check`、`uv run pyright`、`uv run pytest`（584件）、`git diff --check ab48c55` がすべて成功。Rope 1.16.0 の既存の DeprecationWarning は2件。
  - 仕様判断待ち。Rope 1.16.0 の `ImportTools.relatives_to_absolutes` は AST のモジュール直下だけを扱う。一時対象の `pkg/sub/item.py` の関数内に `from ..shared import value` を置き、`pkg/sub` を `other/sub` へ移すと、プレビューと apply は警告なしで成功するが、関数の実行は `ModuleNotFoundError: No module named 'other.shared'` になる。移動前は同じ関数が42を返した。D-05 の手段では R-03 の相対 import の保証を満たせない例のため、S-02 は doing とし、S-03 に着手する前にタスク担当へ判断を依頼する。
  - S-02 完了 `21388cb41cf9e6b23a8c5e26ea5a50d20c7f123f`。round 4 の正本3点を固定の SHA-256 と照合した。D-08 に従い、移動後の影の Python ファイルの全階層を AST で検査する。元の内容と最終パスの対応には ChangePlan と同じ ResourceEvent の変換を使う。T-12 では誤ったプランが通る Red を確認した後、旧名が残る import、参照先が変わる相対 import、上がりすぎ、既存の解決不能、`__init__` の基準、診断の順と件数を検証した。
  - 同環境で指定6コマンドがすべて成功。pytest は593件成功、Rope 1.16.0 の既存の DeprecationWarning は2件。

- S-03 `9cb0c572be5e73eb6ae37e008d25a7b97836cd41`。モジュールとパッケージの fixture を追加し、実際の CLI のプレビューと apply を一時 Git リポジトリで検証した。T-09〜T-11 を検証。プレビュー前後のファイルのパスとバイト列、apply 後の期待の木と Git 状態、動的参照2件と移動しないファイルの警告を確認した。モジュールの相対 import の変換で Rope が空行を詰めることを確認し、期待の木に反映した。README の開発節に対応範囲、移動先の規則、壊れる import を検出したときの診断を記載した。
  - macOS / Python 3.15.2 で `uv sync --locked`、`uv run ruff check`、`uv run ruff format --check`、`uv run pyright`、`uv run pytest`（595件）、`git diff --check ab48c55` がすべて成功。Rope 1.16.0 の既存の DeprecationWarning は2件。
