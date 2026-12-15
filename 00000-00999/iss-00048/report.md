---
種別: レポート（Issue）
ID: "iss-00048"
関連GitHub: ["#48"]
最終更新: "2026-12-16"
依存: ["requirement.cue", "design.cue", "plan.cue"]
---

# Result Summary

詳細: [Report Guide](../../../docs/authoring/report.md)

## Outcome

[PR #49](https://github.com/chemitaro/sem-refactor/pull/49) を作成。合格したコミットと PR の先頭の一致を確認。マージは担当者が行う。

## Verification

## レビュー記録
iss-00048。正本のピンは .workbench/spec-review/annotations/packet.json。Gemini neon の追加審査は gemini/spec-1.check.json で pass、全優先度0件、専用枠返却済み。Opus 5.5 high は .workbench/spec-review/annotations/round-1.check.json で pass。P0/P1/P3 各0、P2 2件（版案内の整合、位置専用とキーワード専用の検証）。
116524604c80a5e5940e09ff76b5dc9efaa098ce60dead067c99fa4559a97c5a  design.cue
1791f42720da20b3960fd926e50468b0c700789b08d83e2f515bf2f5796257e0  plan.cue
4a455963fe88881bf95b04da632161563a1e3188c62697b5c1e8121bf93db646  requirement.cue

## S-01
dca601f95dc1a2ae56eecbd56b971ade7e12de0a。Python 3.15.2 / Rope 1.16.0 の3例で最後だけ Token <)> at (1, 25) を再現。引数名の直後からの検索が注釈内の等号を位置12で拾った。move-file の単一要求内で AST の位置を使い、例外時にも復元する。内部 API 依存のため配布条件と lock の条件を既存解決版に固定した。
- T-01 位置5例失敗から全件合格、T-02 最小参照元の終了4から2例の preview/apply と全バイト比較合格、T-03 path 欠落と版・API 不一致の見逃しから診断・無変更の検証合格。
- uv run pytest で Python 関連182件と TypeScript 移動31件合格。Python 3.11 と 3.14 の追加12件も各合格。Ruff check / format --check、Pyright、git diff --check 合格。

## 最終品質ゲート合格

ce5989dd99473a2b50b118a39bc739c97f556440 から dca601f95dc1a2ae56eecbd56b971ade7e12de0a まで。記録専用コミットなし。
- primary attempts/01/review.json と attempts/01/review.check.json。全範囲確認、P0〜P3 各0。
- gemini gemini/attempt-1.json と gemini/attempt-1.check.json。全範囲確認、P0〜P3 各0。
- attempts/01/tests/manifest.json と manifest.check.json。Python E2E 込み1138合格、2スキップ（ファイルシステムの大文字小文字の扱い）、TypeScript 173合格。
- SEM_REFACTOR_E2E=1 uv run --locked pytest -q 終了 0
- cd backends/typescript && npm exec --yes --package=pnpm@10.34.5 -- pnpm run check 終了 0
- uv run ruff check 終了 0
- uv run ruff format --check 終了 0
- uv run pyright 終了 0
- git diff --check ce5989d HEAD 終了 0


## Residual Risks / Follow-ups

Rope の更新時は互換性を再確認する。診断の座標は走査停止位置であり、原因とは限らない。
