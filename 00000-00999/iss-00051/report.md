---
種別: レポート（Issue）
ID: "iss-00051"
関連GitHub: ["#51"]
最終更新: "2026-12-16"
依存: ["requirement.cue", "design.cue", "plan.cue"]
---

# Result Summary

詳細: [Report Guide](../../../docs/authoring/report.md)

## Outcome

## Verification

## Residual Risks / Follow-ups
## S-01
- 合成パッケージだけで調査。最小例の Red は apply 後に子が親より先に置かれる。元に別の公開クラスと __all__ を残すと preview が exit 3。影に from pkg.a import __all__, More が追加され、移動元の親への import と新しい循環を形成した。
- Rope 1.16.0 の moving_code_with_imports が全グローバルを候補に入れ、ModuleImports.remove_unused_imports が __all__ と公開名を必ず残す。engine.py で抽出片に限り未参照の __all__ を候補から除外。layout.py で子を最後の親の直後へ。movesymbol.py の _cycle_line、check_result と listed_in_all は変更なし。
- CLI の preview 不変、apply 後の参照元・定義順・実 import、元に残る公開名を確認。単方向依存は許可し、定数または __all__ への実依存は循環として拒否。複数親、コメントとデコレータも確認。

## 最終品質ゲート
合格コミット be773e6c88d1339b57ce0d041404c1d1885c4e8b。記録専用コミットなし。standard 初回で合格。
- 主 Claude Opus 5.5 と Gemini Neon は並行実施。両方とも全範囲を確認し P0〜P3 各0件。
- 主 attempts/01/review.json、attempts/01/review.check.json
- Gemini gemini/attempt-01.json、gemini/attempt-01.check.json
- 試験 attempts/01/tests/manifest.json、attempts/01/tests/manifest.validated.json
- pytest は E2E 込み 1145 合格、大小文字を区別しないファイルシステムで2件スキップ。Vitest 173 合格。
- SEM_REFACTOR_E2E=1 uv run --locked pytest -q → exit 0
- cd backends/typescript && npm exec --yes --package=pnpm@10.34.5 -- pnpm run check → exit 0
- uv run ruff check → exit 0
- uv run ruff format --check → exit 0
- uv run pyright → exit 0
- git diff --check e57c261 HEAD → exit 0

## 提出
PR https://github.com/chemitaro/sem-refactor/pull/52 を作成。合格コミットと PR の先端が一致。マージは CTO が担当。
