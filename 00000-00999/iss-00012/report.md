---
種別: レポート（Issue）
ID: "iss-00012"
関連GitHub: ["#12"]
最終更新: "2026-12-04"
依存: ["requirement.cue", "design.cue", "plan.cue"]
---

# Result Summary

詳細: [Report Guide](../../../docs/authoring/report.md)

## Outcome

- TypeScript の `move-file`（ファイル・ディレクトリ、相対 import・`paths` の別名・barrel・自身の import・別の tsconfig の参照）と、操作に依存しない tsconfig の文脈の部品（`contexts.ts`：選択、外の一時ディレクトリの extends の包み、`--showConfig` による同値の確認と既定の include の補い、`projectInfo` による読み込みの確認、文脈ごとの tsserver、突き合わせと `conflicts`）を追加した。rename-symbol の振る舞いは変えていない。
- 実装は Codex gpt-6.2-sol / medium（S-01 1f46088、S-02 a1f9019、S-03 12c8aff）。タスク担当が origin/main（47eb796、iss-00009）を競合なしでマージした（5ec445e）。
- 仕様の変更は1回（CP-1 の P2 から、`files`・`include` を持たない基底の設定の包みに元の `files` を補う）。
- epic D-04 が iss-00012 に任せた確かめの結果：標準の名前でない設定は、`openExternalProject` では読めない（`getBaseConfigFileName` が `tsconfig.json`・`jsconfig.json` だけを構成済みにする）。外の一時ディレクトリの `tsconfig.json` で extends して読ませ、`--showConfig` の比較で同値を確かめる方法にした。

## Verification

- 合格したコミット 5ec445e で test_commands の9つがすべて終了コード0（pytest 701 件、Vitest 109 件）。最終品質ゲートと PR #22 の CI（4ジョブ success）はレビュー記録のとおり。

## Residual Risks / Follow-ups

- iss-00013 で rename-symbol（と move-symbol）に文脈の部品を使うときの注意：`rename` などはファイルを `open` させ、tsserver が開いたファイルの既定のプロジェクト（最も近い `tsconfig.json`）を自動で読み込むので、「1つの tsserver に1つの文脈」の分離が崩れうる。`projectFileName` の指定で文脈のプロジェクトに限れるか、開かずに済むかを、3つの版で確かめてから使う。
- `references` を持つ文脈は参照先のプロジェクトも同じ tsserver に読み込み、その中では tsserver の最初の結果が採られる。`--tsconfig` で親だけを選ぶと、参照先との食い違いは見つからない。
- 文脈ごとに tsserver を起動するので、設定の多い対象では時間がかかる。要求ごとの 100 秒の時間切れは iss-00011 のまま。
- 空の下位ディレクトリを持つディレクトリの移動では、apply の後に元の場所に空のディレクトリが残る（`EMPTY_DIRECTORY_NOT_MOVED` の警告。統合核の振る舞い）。
- 開発機の負荷が高い（load average 200 超）と、直接の起動のテストの 15 秒の時間切れで落ちる（最終品質ゲートの attempt 01）。テストの時間切れを延ばすかは別に検討する。

## レビュー記録

- 仕様のレビュー（spec-reviewer、Opus 5.5 / medium、standard）：round 2 で合格（2026-12-04）。P0〜P2 0、P3 1（design D-03 が S-01 に置いた projectInfo の実機の確認が、plan の S-01 の確かめに書かれていない。S-02 の T-05 で検出は保たれる。実装担当への依頼書で S-01 の確認として指示した）。
  - round 1 は不合格（P1 2：空の下位ディレクトリと「元のディレクトリが残らない」の矛盾、epic D-04 の読み込みの確認の欠落。P2 2、P3 2）。すべて直すか risks に記録した（分析はワークツリーの `.workbench/spec-review/iss-00012/review-response.md`）。
  - 結果はワークツリーの `.workbench/spec-review/iss-00012/round-2.json`（`round-2.check.json` は exit 0）。開始のコミット b38d721。
  - 固定（sha256、手順の status がすべて todo の状態）：requirement.cue `b9b4c75b35b0fff448a5ac9c3031adf5e233261802dc9e808c51a75b43fa86a3`、design.cue `0344a4c38f2ee0c7f1fa673c2854648e1da8bdbb56c01d88d27e0a2aa0a371ce`、plan.cue `64267add4a1691ca91e18659a1ad05880f84dbbad0e7c7e4f4dcf8536d041118`。
- 区切りのレビュー CP-1（code-reviewer 2人、Opus 5.5 / medium、standard。範囲 b38d721..a1f9019、S-01〜S-02）：round 1 で合格（2026-12-04）。仕様の観点 P0〜P3 0、標準の観点 P2 1（`files`・`include` を連鎖に持たない標準の名前でない設定（`compilerOptions` だけの `tsconfig.base.json`）で、包みの既定の include が一時ディレクトリで解かれて入力なしになり、既定の探索の move-file が止まる）。結果はワークツリーの `.workbench/code-review/iss-00012-cp1/round-1-spec.json` と `round-1-standards.json`（どちらも `.check.json` は exit 0）。タスク担当の確認：a1f9019 で test_commands の9つが終了コード0（実装担当の `.workbench/implement/iss-00012/s02-checks.log`。pytest 623 件、Vitest 107 件）。
- 仕様の変更（2026-12-04、CP-1 の P2 から、HEAD a1f9019）：タスク担当が typescript 6.0.3 で再現した。包みに元の設定の `files` を絶対パスで書く既定の include の補い（D-02）と、包みのファイルへの編集を捨てること（D-03 の 0）を足し、S-03 で実装する（requirement decisions、plan T-11・S-03）。
  - 再レビュー（同じ spec-reviewer、新しい系列の round 1、round-3.json）で合格（P0〜P3 0）。`round-3.check.json` は exit 0、固定のコミット a1f9019。
  - 固定（sha256、S-01・S-02 が done の状態）：requirement.cue `02ac0a55d3d50e32404520e5ce17135d393017b20250781d9d5eafe9046a99e5`、design.cue `d24972c52e40a37f18c827717d8e1bb1e27dfe4ed0860572f8d2dfb766d1e83d`、plan.cue `f1a4d25b3cdee002094f14b13356085184122bdffb9a82046bd2c84cedbfa9b4`。手順の割り当てとセッションの値は変えていない。
- 最終品質ゲート（キャンペーン `iss-00012-fqg1`、standard、second_opinion none）：合格（2026-12-04）。合格したコミット 5ec445ed989caa45ca7bb98771d04d6aee8e64a8（S-03 の 12c8aff の後に origin/main（47eb796、iss-00009）を競合なしでマージしたもの）。
  - 主レビュー（quality-gate-reviewer、Opus 5.5 / medium、attempt 01）：pass、P0〜P3 0、7つの観点の coverage complete。
  - テストの列：attempt 02（同じコミット）で9つのコマンドがすべて終了コード0（pytest 701 件、Vitest 109 件、ビルドの差分なし、wheel に backend.mjs）。attempt 01 のテストの失敗は環境の問題（pnpm が TTY のない環境で node_modules の作り直しを中断、load average 233 での直接の起動の 15 秒の時間切れ5件）で、コードの欠陥ではない（`review-response.md`）。
  - closure はワークツリーの `.workbench/final-quality-gate/iss-00012-fqg1/closure.md`。
- PR #22（https://github.com/chemitaro/sem-refactor/pull/22）の CI：run 47313265681（pull_request、head 5ec445e）が success。observer は OBSERVED_CI_PASS、merge_readiness READY（GitHub は MERGEABLE・CLEAN、2026-12-04T10:14Z 観測）。
