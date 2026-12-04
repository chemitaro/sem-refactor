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

## Verification

## Residual Risks / Follow-ups

## レビュー記録

- 仕様のレビュー（spec-reviewer、Opus 5.5 / medium、standard）：round 1 で合格（2026-12-04）。P0/P1 0、P2 2、P3 2。結果は worktree の `.workbench/spec-review/iss-00028/round-1.json`（`round-1.check.json` は exit 0、reviewed_sha 20faa5c）。
  - 固定（sha256）：requirement.cue `a1015acafdc53d8e7ce34455ed046f27566652467331f8cff1e2d20aad77d39e`、design.cue `216058cbb6b4fd8e496eb4c0e544494e5fe838a5ecfbaa708b311373e7fef85b`、plan.cue `bcb4cc62665f6d18df12a207e0ecd4b799e28dc607c845bb8d0584a925b85850`。
  - P2-1：README の既知の制限（NUL の ENGINE_ERROR、BOM の脱落、README.md 252・269 行付近）の更新がこの Issue の範囲（書いてよいパス）にない。統括に扱いを問う。
  - P2-2：T-02 の入力では `_parsed_modules` と `movefile._imports` の読み飛ばしの経路に届かない。意味を変えない解釈として、実装担当に、その2つの経路を NUL のファイルと差し替えた `ast.parse` で直接呼ぶ単体のテストを T-01・T-02 の一部として足すよう依頼する。
  - P3：compatibility の message の一定は `parse_module` の経路だけ（Rope の経路は Rope の文）。S-02 の T-06 は今のコードでも通る回帰の守り（失敗を見る対象は T-04・T-05）。どちらも解釈として実装担当に伝える。
- 仕様の変更（round 1 の P2-1 への対応）：統括の許可（msg_03fb8f276263、2026-12-04、案 A『この PR で README の既知の制限の節のその2文だけを直す』）により、R-03・D-05・T-08 を足し、P2-2 と P3 も直した（`.workbench/spec-review/iss-00028/review-response.md`）。
- 仕様のレビュー round 2（同じ spec-reviewer）：合格（2026-12-04）。P0〜P3 0。`round-2.json`、`round-2.check.json` は exit 0。
  - 固定（sha256、実装の正本）：requirement.cue `0fd776a90d86b1fa9201b4bd9e9cbb14e915158045e9e3c68300c6dfedd42ef4`、design.cue `969137c65be465a095d3eb16d422a3b5bf46fd96b3f25a1cfd759fc6d0b42b9e`、plan.cue `a8d1d8d94084ac3212c0bc8fa956f7cab4f9ffb3c3345ea8f246ba0e5e7ede72`。

