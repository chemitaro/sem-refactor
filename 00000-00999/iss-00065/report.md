---
種別: レポート（Issue）
ID: "iss-00065"
関連GitHub: ["#65"]
最終更新: "2026-12-17"
依存: ["requirement.cue", "design.cue", "plan.cue"]
---

# Result Summary

詳細: [Report Guide](../../../docs/authoring/report.md)

## Outcome

## Verification

## Residual Risks / Follow-ups

## レビュー記録
- 仕様レビュー: 合否 GPT-6.3 Astra / high（review-run）。round 1 fail（P1 2件）、round 2 fail（P1 1件、P2 1件）。上限に達したため収束エスカレーション（独立 Claude Opus 5.5 / xhigh、Gemini は未取得）を行い、仕様の欠落（走査対象と時点の定義）を主因と判断して D-02 に1か所で定義。回復ラウンド（round 3）で合格、P0〜P3 なし。記録: .workbench/spec-review/iss-65/。
- Gemini（追加）: round 1 は仕様修正のため取り消し、round 2 は準備で invalid_input（未送信）。未取得。

## 逸脱と判断
- Red のテストは一時クローンで書いて失敗を確かめ、修正と同じコミットに入れた（仕様レビュー中に作業ツリーを変えないため）。
- 最小の再現: `async def f(authorization: Annotated[str | None, Header(alias="Authorization")] = None, authority: object = Depends(x),  # ruff: ignore[...]) -> X:`。Rope 1.16 の _arg が注釈を読まず、既定値の = を注釈の中の alias= に誤って合わせる。注釈に = がない、または既定値がない場合は失敗しない。
- 利用者の5ファイルのうち4ファイルは本リポジトリから読めない（指示により）。同じ原因と推定するが未確認。残れば engine_cannot_parse で全ファイルが一度に挙がる。

## 最終品質ゲート
- 合格コミット bbf2283。attempt 01・02 は P1 各1件（収集が別種のファイルごとの失敗で中断）で不合格、収束エスカレーション（独立 Claude 分析）の後、回復 attempt 03 で合格（指摘なし）。全テスト・静的解析 exit 0。Gemini は未取得。記録 .workbench/final-quality-gate/iss-65-fqg/closure.md。
- 手動確認: この環境に導入し、利用者の形の rename-symbol が成功、解析できないファイルは engine_cannot_parse で位置付きで挙がることを確認。

## 提出
PR https://github.com/chemitaro/sem-refactor/pull/66（head bbf2283、CI 合格）。#63 と docs/reference.md・backend.py で単純な衝突（両方を残す）があり、#63 を先にマージした後に追従が要る。
