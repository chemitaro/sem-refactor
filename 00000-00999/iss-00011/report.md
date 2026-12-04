---
種別: レポート（Issue）
ID: "iss-00011"
関連GitHub: ["#11"]
最終更新: "2026-12-04"
依存: ["requirement.cue", "design.cue", "plan.cue"]
---

# Result Summary

詳細: [Report Guide](../../../docs/authoring/report.md)

## Outcome

- TypeScript バックエンドの土台（`backends/typescript/`、esbuild で `backend.mjs` に1ファイルでビルド、CI でソースとの一致と wheel への同梱を確認）と、対象の tsserver の解決・起動・対話・停止、`rename-symbol`、TypeScript の `doctor` を追加した。`move-file`・`move-symbol` は `not_implemented`（iss-00012・iss-00013）。
- 仕様の変更は3回（tsconfig のプラグインの判定を `tsc --showConfig` の失敗で一律に止める、短縮のプロパティの補正）。どれも実装担当の実機の再現から。
- 実装は Codex gpt-6.2-sol / medium（S-01 005dfad、S-02 216e60e、S-03 82e8db8、S-04 4fa10ef）。タスク担当が origin/main をマージ（b5b2154）。

## Verification

- 合格したコミット b5b2154 で test_commands の9つがすべて終了コード0（pytest 608 件、Vitest 72 件）。最終品質ゲートと PR の CI はレビュー記録のとおり。

## Residual Risks / Follow-ups

- tsserver への1つの要求は 100 秒で `ENGINE_ERROR`（no_response）。`--timeout` を延ばしても大きな対象の読み込みを待てない（仕様レビューの P2）。統合核の時間切れを要求で運ぶかを、Epic で検討する。
- rename は標準の tsconfig の文脈1つ（`TSCONFIG_NOT_SEARCHED`）。網羅は iss-00012。
- `tsc --showConfig` が失敗する tsconfig が根の中にあると、無関係でも rename が止まる（fail-closed の代償）。
- R-02 の本文と includes が、短縮のプロパティの補正の例外を書いていない（仕様レビューの P3）。FQG-001（P3）：import 検査が複数行の import を照合しない。
- 開発機の Homebrew の node が壊れている（libsimdjson）。手元では nodenv の Node.js を PATH の先頭に置いて検査した。

## レビュー記録

- 仕様のレビュー（spec-reviewer、Opus 5.5 / medium、standard）：round 2 で合格（2026-12-04）。P0・P1 0、P2 1（要求ごとの 100 秒の時間切れでは、統合核の `--timeout` を延ばしても大きな対象の読み込みを待てない。design の risks の記述との食い違い。合格の後は文書を変えず、残るリスクとして扱う）。
  - round 1 は不合格（P1 1：手順の順序の逆転、P2 4、P3 1）。すべて直した（分析はワークツリーの `.workbench/spec-review/iss-00011/review-response.md`）。
  - 結果はワークツリーの `.workbench/spec-review/iss-00011/round-2.json`（`round-2.check.json` は exit 0）。開始のコミット 7ae5784。
  - 固定（sha256）：requirement.cue `7604ca135734c4e0130aa72671995ce5f2011e53ac79be4d2ce91d9eb18d5f5a`、design.cue `8f2334ff48dabbdb8991b0d05559ee6fe54b14636b95d307920931b1057a7c39`、plan.cue `8073ae91629744dac98d42b4285c3fe54e935674a8974f7ada5793997f48265a`（手順の status の書き換えの前）。
- 仕様の変更（2回目の系列、2026-12-04）：実装担当が S-01 の後（005dfad）に、`tsc --showConfig` が失敗する設定で extends 先のプラグインを見落とすことを typescript 6.0.3 で再現した。F-05 に「宣言がないことを確かめられないとき」の停止（`tsconfig_unverifiable`）を足し、design D-04・D-07、plan T-05・T-06・T-15 を直した。
  - 再レビュー（同じ spec-reviewer、Opus 5.5 / medium）：round 1（round-3.json）は合格（P2 2）。その P2 の1件（失敗した設定の references の先の見落とし）を fail-closed の穴として直し、round 2（round-4.json）で合格（P0・P1 0、P2 1：100 秒の時間切れと risks の記述の食い違い。残るリスク）。`round-4.check.json` は exit 0、固定のコミット 005dfad。
  - 固定（sha256、手順の status の書き換えの前）：requirement.cue `2528da45aeea8bb2c2196f53b3677be2c2b57d35972405ed629ec120f81f3668`、design.cue `f6b39b0c5b059cea0fb03cee3b558c1618d7ee4aa71ef50cd5156ad5729d1e76`、plan.cue `41c36bc40f36b126febbbaa96b359d45e95ed432ceb71fdee6448a0483a36f62`。手順の割り当てとセッションの値は変えていない。
- 3回目の仕様の変更（2026-12-04）：実装担当が S-02 の試作で、単一引用符の JSON（TS1327）の設定が字句の判定をすり抜け、tsserver が extends 先のプラグインを読み込むことを再現した。字句の判定をやめ、`--showConfig` が失敗した設定は理由を問わず `tsconfig_unverifiable` にした（requirement decisions、design D-04、plan T-05）。
  - 再レビュー（同じ系列の round 3、round-5.json）で合格（P0・P1 0、P2 1：100 秒の時間切れと risks の記述の食い違い。残るリスク）。`round-5.check.json` は exit 0、固定のコミット 005dfad。
  - 固定（sha256、手順の status がすべて todo の状態）：requirement.cue `e3c821cf04c7b4456a9b0decafd7a2131fe70eddb54ad863736bb32c97d8516c`、design.cue `d25011050fece43cb3ee13283807f2d472d8439d4fa8240e341b1a69ea17df25`、plan.cue `7f607ec875207d6d1e4567137de7c856471be7a0b9e86e45d9c2097c7abb0e52`。手順の割り当てとセッションの値は変えていない。
- 区切りのレビュー CP-1（code-reviewer 2人、Opus 5.5 / medium、standard。範囲 7ae5784..82e8db8、S-01〜S-03）：round 1 で合格（2026-12-04）。仕様の観点 P0〜P3 0、標準の観点 P2 1（読めない下位ディレクトリで設定の探索が例外になり、doctor の「途中の例外も warning」（design D-07）に反する）。結果はワークツリーの `.workbench/code-review/iss-00011-cp1/round-1-spec.json` と `round-1-standards-r2.json`（最初の標準の結果は形の誤りで、同じレビュアーが書き直した。どちらも `.check.json` は exit 0）。タスク担当の確認：82e8db8 で test_commands がすべて終了コード0（pytest 439 件、Vitest 63 件、ビルドの差分なし）。P2 は S-04 で直すよう実装担当に頼んだ。
- 4回目の仕様の変更（2026-12-04、S-04 の途中、HEAD 82e8db8）：実装担当が TS 5.1.6・5.9.3・6.0.3 で、import したクラスの値の短縮のプロパティに tsserver が `suffixText: ": Old"` を返し、そのままでは `{ New: Old }` になって `tsc` が失敗することを再現した。`Name` の改名で条件をすべて満たす位置だけを `Old: New` に補正し、ほかの `suffixText` では `unexpected_rename_text` で止まると決めた（requirement decisions、design D-05、plan T-10・T-12）。
  - 再レビュー（新しい系列の round 1、round-6.json）で合格（P0・P1 0、P2 1：100 秒の時間切れ（残るリスク）、P3 1：R-02 の本文と includes が補正の例外を書いていない）。`round-6.check.json` は exit 0、固定のコミット 82e8db8。
  - 固定（sha256、S-01〜S-03 が done の状態）：requirement.cue `49ba392b7951e774d14cb8fb3949c1bab4cfa8403e15f91af6570cc29c146a05`、design.cue `16da1364ecc4abbcd00c475e93e5c6acd8ec2f8d4f1ab381cee931289e424a9a`、plan.cue `3a0b33adf4bb331ae6592f0e7b3f08029cb09d26399c5d1b19a7b44b5e1319a9`。手順の割り当てとセッションの値は変えていない。
- 最終品質ゲート（キャンペーン `iss-00011-fqg1`、standard、second_opinion none）：attempt 1 で合格（2026-12-04）。合格したコミット b5b2154be1c49a78fe15cf0ef40e0eac8a4fe5bd（S-04 の 4fa10ef の後に origin/main（ab48c55、iss-00008・iss-00014）をマージし、README と tests/test_doctor.py の競合を両方残して解いたもの）。
  - 主レビュー（quality-gate-reviewer、Opus 5.5 / medium）：pass、P0〜P2 0、P3 1（FQG-001：backend.mjs の import 検査が複数行の import を照合しない）、7つの観点の coverage complete。
  - テストの列：9つのコマンドがすべて終了コード0（pytest 608 件、Vitest 72 件、ビルドの差分なし、wheel に backend.mjs）。最初の実行の pyright の失敗は、壊れた Homebrew の node を拾った環境の問題で、Node.js 24.21.0 を PATH の先頭に置いてやり直した。
  - closure はワークツリーの `.workbench/final-quality-gate/iss-00011-fqg1/closure.md`。
- PR #20（https://github.com/chemitaro/sem-refactor/pull/20）の CI：run 47297407302（pull_request、head b5b2154）で ubuntu-latest・macos-latest × Python 3.11・3.14 の4ジョブがすべて success。observer は OBSERVED_CI_PASS、merge_readiness READY。GitHub は MERGEABLE・CLEAN（2026-12-04T08:29Z 観測）。
