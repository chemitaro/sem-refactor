---
種別: レポート（Issue）
ID: "iss-00028"
関連GitHub: ["#28"]
最終更新: "2026-12-04"
依存: ["requirement.cue", "design.cue", "plan.cue"]
---

# Result Summary

詳細: [Report Guide](../../../docs/authoring/report.md)

## Outcome

- NUL バイトの判定を `backends/python/source.py` に集め、Python の版に依らず `UNSUPPORTED_SYNTAX` にした。UTF-8 BOM を影に写すときに外し、ChangePlan で付け直して保つようにした。README の既知の制限の2文を直した。実装は Codex gpt-6.2-sol / medium（77a8bf7、8f79f10）。
- PR #31（https://github.com/chemitaro/sem-refactor/pull/31）、head 8f79f10（合格コミット。記録だけのコミットなし）。マージは統括。

## Verification

- PR #31 の CI：run 47358320643（head 8f79f10）で checks の4ジョブ（ubuntu・macOS × Python 3.11・3.14）と e2e の2ジョブがすべて success。watch-pr-checks exit 0、OBSERVED_CI_PASS、merge_readiness READY（2026-12-04T14:57Z 観測）。
- 最終品質ゲートと実機の確認は下の `## レビュー記録` と `## 実装記録` にある。

## Residual Risks / Follow-ups

- iss-00029・iss-00030 も README を触る。先にそれらがマージされたら、この PR は README の2文で衝突しうる（統括の指示どおり origin/main を取り込んで解く）。

## レビュー記録

- 仕様のレビュー（spec-reviewer、Opus 5.5 / medium、standard）：round 1 で合格（2026-12-04）。P0/P1 0、P2 2、P3 2。結果は worktree の `.workbench/spec-review/iss-00028/round-1.json`（`round-1.check.json` は exit 0、reviewed_sha 20faa5c）。
  - 固定（sha256）：requirement.cue `a1015acafdc53d8e7ce34455ed046f27566652467331f8cff1e2d20aad77d39e`、design.cue `216058cbb6b4fd8e496eb4c0e544494e5fe838a5ecfbaa708b311373e7fef85b`、plan.cue `bcb4cc62665f6d18df12a207e0ecd4b799e28dc607c845bb8d0584a925b85850`。
  - P2-1：README の既知の制限（NUL の ENGINE_ERROR、BOM の脱落、README.md 252・269 行付近）の更新がこの Issue の範囲（書いてよいパス）にない。統括に扱いを問う。
  - P2-2：T-02 の入力では `_parsed_modules` と `movefile._imports` の読み飛ばしの経路に届かない。意味を変えない解釈として、実装担当に、その2つの経路を NUL のファイルと差し替えた `ast.parse` で直接呼ぶ単体のテストを T-01・T-02 の一部として足すよう依頼する。
  - P3：compatibility の message の一定は `parse_module` の経路だけ（Rope の経路は Rope の文）。S-02 の T-06 は今のコードでも通る回帰の守り（失敗を見る対象は T-04・T-05）。どちらも解釈として実装担当に伝える。
- 仕様の変更（round 1 の P2-1 への対応）：統括の許可（msg_03fb8f276263、2026-12-04、案 A『この PR で README の既知の制限の節のその2文だけを直す』）により、R-03・D-05・T-08 を足し、P2-2 と P3 も直した（`.workbench/spec-review/iss-00028/review-response.md`）。
- 仕様のレビュー round 2（同じ spec-reviewer）：合格（2026-12-04）。P0〜P3 0。`round-2.json`、`round-2.check.json` は exit 0。
  - 固定（sha256、実装の正本）：requirement.cue `0fd776a90d86b1fa9201b4bd9e9cbb14e915158045e9e3c68300c6dfedd42ef4`、design.cue `969137c65be465a095d3eb16d422a3b5bf46fd96b3f25a1cfd759fc6d0b42b9e`、plan.cue `a8d1d8d94084ac3212c0bc8fa956f7cab4f9ffb3c3345ea8f246ba0e5e7ede72`。

## 実装記録

- 実装担当 Codex gpt-6.2-sol / medium（ctx_3cf9c123a92d、launch.effective は計画どおり）。S-01 `77a8bf724f73d7546733e332046a0cbae9eaaf7b`（NUL の判定を `source.py` に集約）、S-02 `8f79f10ccb221be8ff31176ec7e41abf41f4b41e`（BOM の外しと付け直し、README の2文）。仕様の変更なし。実装担当の記録は worktree の `.workbench/implement/iss-00028/results.md`。
  - 開始時 pytest 759 passed・128 skipped（TypeScript の依存なし）。実装担当が `pnpm install --frozen-lockfile` で TypeScript のテストの依存を入れた後、S-01 900 passed・1 skipped、S-02 906 passed・1 skipped（skip は既定で無効の e2e）。ほかの test_commands はすべて成功。
  - 判断：計画に関わらない NUL のファイルの確認には、影に写るが Rope が無視するディレクトリの `.py` を使った（通常のディレクトリの `.py` は参照名がなくても Rope が解析するため）。
- タスク担当の確認（8f79f10、macOS）：CPython 3.11.3 で、NUL の再現の4つの入力（rename-symbol の args.file と別のファイル、move-file、move-symbol）がすべて `UNSUPPORTED_SYNTAX`（修正前は rename-symbol の args.file と move-symbol が `ENGINE_ERROR`）。3.14 でも同じ。BOM の再現（1行目が import の BOM 付き利用側）で rename-symbol、move-file、move-symbol のプレビューが成功し、rename-symbol の `LEFTOVER_REFERENCE` が出なくなった（修正前は move-file・move-symbol が `UNSUPPORTED_TARGET`）。
- 最終品質ゲート（キャンペーン `iss-00028-fqg1`、standard、second_opinion none）：attempt 1 で合格（2026-12-04）。合格したコミット 8f79f10ccb221be8ff31176ec7e41abf41f4b41e。
  - 主レビュー（quality-gate-reviewer、Opus 5.5 / medium、5観点）：pass、P0〜P3 0、coverage complete（`attempts/01/review.check.json` exit 0）。
  - テストの列：6コマンドすべて終了コード0（pytest 906 passed、1 skipped。`attempts/01/tests/manifest.check.json` exit 0）。
  - closure は worktree の `.workbench/final-quality-gate/iss-00028-fqg1/closure.md`。記録だけのコミットなし。

