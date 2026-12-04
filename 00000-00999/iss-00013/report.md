---
種別: レポート（Issue）
ID: "iss-00013"
関連GitHub: ["#13"]
最終更新: "2026-12-04"
依存: ["requirement.cue", "design.cue", "plan.cue"]
---

# Result Summary

詳細: [Report Guide](../../../docs/authoring/report.md)

## Outcome

- TypeScript の `move-symbol` を、tsserver の「Move to file」で実装した（既存のファイル・同じディレクトリの新しいファイル・別のディレクトリの新しいファイル）。トップレベルの宣言1つが対象で、`export default`、1文に複数の名前、import の別名、移動先の同名、書き換わらない直接の再エクスポート（`reference_not_updated`）で止まる。TS 5.5 以上が必要で、5.1〜5.4 は tsserver を起動せずに `UNSUPPORTED_ENGINE`。
- `rename-symbol` を iss-00012 の `contexts.ts` に載せ替え、探索したすべての tsconfig の文脈で計算するようにした（ファイルを open しない、`synchronizeProjectList` で文脈が混ざらないことを確かめる、どの文脈にも入らないファイルは `file_not_in_context`）。単一の文脈と `TSCONFIG_NOT_SEARCHED` の常時の警告はなくなった。
- コミット: b245614（S-01）、38ff3a6（S-02）、b51c0a9（S-03）、370fe99（S-04）、5b53f5d（origin/main の取り込み。README の競合を Python と TypeScript の両方の段落を残して解消）、05f40ab（Linux の CI で落ちたテストの修正）。

## Verification

- 最終品質ゲート（合格のコミット 05f40ab）: 9つの test_commands がすべて exit 0。Vitest 126 件、pytest 867 件（CI=1、Node.js 24）。backend.mjs は再ビルドと一致し、wheel に含まれる。`git diff --check 1e7732b` も通過。PR #24 の CI（run 47331096431、ubuntu と macOS × Python 3.11 と 3.14）は4ジョブとも成功。
- 統合核から preview→apply→期待のソース→`tsc --noEmit` を、move-symbol は TS 5.5.4・5.9.3・6.0.3、rename は 5.1.6・5.9.3・6.0.3 で確かめた。5.1.6 では move-symbol を拒否する。プレビューの前後で対象の木は変わらない。

## Residual Risks / Follow-ups

- `export *` の barrel を通した利用側の import が移動で壊れても、プレビューは成功することがある（仕様レビュー round 8 の P2）。README に書いてあり、適用後の型検査で見つける。
- TS 5.1〜5.4 では move-symbol を使えない（tsserver の誤った相対 import と自己 import のため）。
- 次の提案: `export *` の barrel を通した参照を、移動後に診断で確かめる仕組み。

## レビュー記録

- 仕様のレビュー（spec-reviewer、Opus 5.5 / medium、standard）：round 2 で合格（2026-12-04）。P0〜P3 0。
  - round 1 は不合格（P1 1：rename の置き換えで iss-00011 の事前の停止のテスト `missing`・`linked_standard` の期待が変わるのに「変えずに通る」と求めていた。P3 1：T-10 の偽のエンジンの応答が design D-05 にない）。両方を直した（分析はワークツリーの `.workbench/spec-review/iss-00013/review-response.md`）。
  - 結果はワークツリーの `.workbench/spec-review/iss-00013/round-2.json`（`round-2.check.json` は status pass）。開始のコミット 1e7732b。
  - 固定（sha256、手順の status がすべて todo の状態）：requirement.cue `1b0f70f45473ef7aa7d9b84c618bcc399137be8a9aad090ce74322387d2542b9`、design.cue `e5b95b03dfe28d3cac2a93b0b3e73edb245e33469863c4d72fdd151f9a0ec64c`、plan.cue `01330ca1d2e5636041b2c5763000039a7afdb227b4a700e2b239fb7d404093ce`。
- 統括の判断（2026-12-04、Orca の返答 msg_19a8556c7183）：move-symbol は TS 5.5 以上（5.1〜5.4 は UNSUPPORTED_ENGINE）、move-symbol の leftover_patterns は空。epic-00004 の D-05・D-06・excludes は統括が追記済み。
- 仕様の変更（2026-12-04、実装担当の問い msg_92ea755eac50、HEAD 1e7732b）：typescript 6.0.3 の公開の `ts.server.protocol` に `synchronizeProjectList` の型がない（タスク担当が確かめた）。design D-01 を、必要最小限の構造型と境界の検証に改めた。
  - 再レビュー（同じ spec-reviewer、新しい系列の round 1、round-3.json）で合格（P0〜P2 0、P3 1：`info` のない要素の扱いが未定。実装担当への返答で、fail-closed の解釈として `ENGINE_ERROR`（protocol）にするよう指示した）。`round-3.check.json` は status pass。
  - 固定（sha256、手順の status がすべて todo の状態）：requirement.cue `1b0f70f45473ef7aa7d9b84c618bcc399137be8a9aad090ce74322387d2542b9`、design.cue `578c237a945a0a11e81fcd63d51198c2b8103ded5b352246fa03bda22d3d035b`、plan.cue `01330ca1d2e5636041b2c5763000039a7afdb227b4a700e2b239fb7d404093ce`。手順の割り当てとセッションの値は変えていない。
- 仕様の変更（2026-12-04、実装担当の問い msg_b08dfd95a3fe、HEAD b245614）：短縮形の再エクスポート `export { area }` の改名で tsserver が `suffixText: " as area"` を返し、iss-00011 の停止（`unexpected_rename_text`）に当たる（3つの版、両方の文脈）。iss-00011 の振る舞いは変えず、design D-05 の fixture の barrel を `export { area as barrelArea, Circle }` に、plan T-03 の期待を明確にした。
  - 再レビュー（同じ spec-reviewer、新しい系列の round 1、round-4.json）で合格（P0〜P2 0、P3 1：前の系列と同じ `info` のない要素の扱い。実装担当への指示済み）。`round-4.check.json` は status pass。
  - 固定（sha256、S-01 done・S-02 doing の状態）：requirement.cue `1b0f70f45473ef7aa7d9b84c618bcc399137be8a9aad090ce74322387d2542b9`、design.cue `9105fc44ac0cc29f2f450418d5a4d1a61e4857dab9a2ec165ff087cece36fc8f`、plan.cue `4b0558006811f9c0860b5b1f679516c774bcccca7b257d52c6481dc1a01008a0`。手順の割り当てとセッションの値は変えていない。
- 区切りのレビュー CP-1（code-reviewer 2人、Opus 5.5 / medium、standard。範囲 1e7732b..38ff3a6、S-01〜S-02）：round 1 で合格（2026-12-04）。仕様の観点・標準の観点とも P0〜P3 0。結果はワークツリーの `.workbench/code-review/iss-00013-cp1/round-1-spec.json` と `round-1-standards.json`（どちらも `.check.json` は status pass）。タスク担当の確認：38ff3a6 で test_commands の9つが終了コード0（実装担当の `.workbench/implement/iss-00013/s-02.log`。pytest 709 件、Vitest 118 件）。
- 仕様の変更（2026-12-04、実装担当の問い msg_a93fac2cc1e9、HEAD 38ff3a6）：(1) tsserver の `kindModifiers` は `export default` の `default` を出さない。実装担当の推奨（対象の typescript の `createSourceFile` をバックエンドで使う）は epic-00004 の constraints（バックエンドに typescript を読み込まない）に反するので採らず、宣言の頭の本文の語 `default` で判定する（fail-closed）。(2) Move to file は直接の再エクスポートを書き換えず TS2614 になる。fixture の barrel を import と export の2文にし（実装担当の推奨）、加えて、import・export の宣言の中の参照（`contextStart` を持つもの）が書き換わらなければ `reference_not_updated` で止める確かめを足した（タスク担当が 5.5.4・6.0.3 で確かめた）。
  - 再レビュー（同じ spec-reviewer、新しい系列）：round 5 は合格だが P2 1（確かめがファイル単位）を実装前に直し、round 6 は不合格（P1 1：直しで式の中の利用まで確かめの対象にしていた）を直し、round 7 で合格（P0〜P2 0、P3 1：`info` のない要素の扱い。実装は誤りにしており実害なし）。`round-7.check.json` は status pass。分析は `review-response.md`。
  - 固定（sha256、S-01・S-02 done の状態）：requirement.cue `260eb1565922756edea7a85db37664bc530575218559106686d943346b6040eb`、design.cue `0b5f70b5ae1a82abbf239ca033c86ea03192c368f1b88bf0637936cd197c2827`、plan.cue `a6f97486174601d22d46709a26b20f68179d6420d859dc29a537f708a32fd79a`。手順の割り当てとセッションの値は変えていない。
- 仕様の変更（2026-12-04、実装担当の問い msg_7b0bf76938d3、HEAD 38ff3a6）：round 7 の確かめが、barrel のローカルな `export { X }` と、barrel から import する利用側（書き換えなくても型検査が通る）でも止めていた（3つの版で実装担当が確かめた）。確かめの対象を、`from` の句を持つ直接の再エクスポートの中の参照に絞った（タスク担当。fixture だけを変える実装担当の案は、実際の `import; export { X }` の barrel がいつも止まるので採らない）。あわせて D-04 の正規表現の CUE の escape を直した。
  - 再レビュー（同じ spec-reviewer、新しい系列の round 1、round-8.json）で合格（P0・P1 0、P2 1：`export *` の barrel を通した利用側の import が移動後に壊れても止まらない。既知の制限として README に書き、適用後の型検査で見つける。P3 1：`info` のない要素、実装は誤りにしている）。`round-8.check.json` は status pass。
  - 固定（sha256、S-01・S-02 done の状態）：requirement.cue `260eb1565922756edea7a85db37664bc530575218559106686d943346b6040eb`、design.cue `714d7af6039fcf8adb37884f82676e749c9b0cef89b1040f31441898218297f6`、plan.cue `a6f97486174601d22d46709a26b20f68179d6420d859dc29a537f708a32fd79a`。手順の割り当てとセッションの値は変えていない。
- 最終品質ゲート（quality-gate-reviewer、Opus 5.5 / medium、standard、second_opinion なし。キャンペーン iss-00013-fqg、開始のコミット 1e7732b）：attempt 2 で合格（2026-12-04、合格のコミット 05f40ab）。attempt 1（5b53f5d）はレビュー・テストとも合格したが、PR の CI の ubuntu で `test_move_symbol_checks_ctime_after_planning` が落ちた。原因は、Linux の ctime が粗い時計で刻まれ、直前の `time.time_ns()` より前になりうること（テストの欠陥。バックエンドの判定は正しい。Linux のコンテナで再現した）。実装担当は終了していた（liveness exited）ため、タスク担当がテストだけを直した（05f40ab、逸脱として記録）。attempt 2 はレビュー lane が coverage complete・P0〜P3 0、テスト lane が9件すべて exit 0。記録は `.workbench/final-quality-gate/iss-00013-fqg/closure.md` と `review-response.md`。record_paths は空のため、記録のみのコミットはない。
