---
種別: レポート（Issue）
ID: "iss-00062"
関連GitHub: ["#62"]
最終更新: "2026-12-17"
依存: ["requirement.cue", "design.cue", "plan.cue"]
---

# Result Summary

詳細: [Report Guide](../../../docs/authoring/report.md)

## Outcome

## Verification

## Residual Risks / Follow-ups

## レビュー記録
- 仕様レビュー（iss-00061・iss-00062 を一括）: 合否 GPT-6.3 Astra / high（review-run、subscription に自動切替）で合格。仕様のカタログの写しの sha256 を pin（packet: .workbench/spec-review/iss-61-62/packet.json、検証 SHA 9a96d98）。P0/P1 なし、P2 2件（R-01 と R-03 の単独行コメントの分類の文言の重なり、D-02 の関数の引数の書き方とテストの不一致）。
- 1回目の実行は、レビュー中に作業ツリーを編集したため worktree digest の変化で棄却（exit 20、機械的失敗）。その所見（P1 2件: 既存テストの期待値の改訂、details.path と回避策の不一致）を仕様に反映してから再実行した。
- Gemini（追加）: 1回目は取り消し、2回目は待機列の混雑の後、別の worker の SpecDock の保存で pin が変わり stale（未送信）。未取得として記録し、合否レーンの結果で判定した。

## 逸脱と判断
- D-02 の removed_comments は、(報告するパス, 元の内容の列, 変更後の内容の列) の組の列を受ける形にした（仕様レビューの P2）。move-symbol の移動元と移動先は1組にまとめ、移動元のパスで報告する。move-file は final_paths の対応でファイルごとに比べる。
- 閉じ括弧の後のコメントは、文全体のコメントとして写す（decisions のとおり）。開き括弧の次の行の単独行コメントは従来どおり拒否する（R-03）。
- TypeScript の move-symbol も、名前ごとのコメントを落とし、文全体のコメントを新しい文に写さないことを実験で確かめた（tsserver の moveToFile）。この Issue の対象外とし、別 Issue に切り出す。

## 提出
PR https://github.com/chemitaro/sem-refactor/pull/63（head 0775e2b、最終品質ゲート合格、CI 合格）。マージは統括に委ねる。
