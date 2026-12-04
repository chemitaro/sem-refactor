---
種別: レポート（Issue）
ID: "iss-00035"
関連GitHub: ["#35"]
最終更新: "2026-12-05"
依存: ["requirement.cue", "design.cue", "plan.cue"]
---

# Result Summary

詳細: [Report Guide](../../../docs/authoring/report.md)

## Outcome

- Python の move-symbol の後、元のファイルと移動先の空行を PEP 8 の形に整え（R-01）、移動先の docstring と `from __future__` を先頭に保つ（R-02）修正を実装した。部品は `src/sem_refactor/backends/python/layout.py` の `tidy_module`、接続は `operations.move_symbol`（Rope の後、check_result の前）。
- 実装: Codex の実装担当（GPT-6.2 Sol / medium、dispatch ctx_b09a778e1c98）が S-01 f5f6bcf、S-02 034f07b、S-03 e0a09a8、FQG の直し 58d931a（e2e の期待の空行）。開始のコミット 0c2e6b1。
- PR: https://github.com/chemitaro/sem-refactor/pull/38（合格のコミット 58d931a。記録だけのコミットなし）。マージは統括が行う。

## Verification

- 最終品質ゲート iss-00035-fqg1（standard、second_opinion none）：attempt 02 で合格（2026-12-05）。合格のコミット 58d931a。closure は worktree の `.workbench/final-quality-gate/iss-00035-fqg1/closure.md`。
  - attempt 01（e0a09a8）：主レビュー pass（P0/P1 0）、テストは e2e が失敗。README の e2e の期待 `tests/fixtures/e2e/python/shop/labels.py` が修正の前の空行のままだった（実装担当の e2e の合格は、committed HEAD を導入する e2e を S-03 のコミット前に走らせたもの）。空行だけを直した。
  - attempt 02（58d931a）：主レビュー pass（quality-gate-reviewer、Opus 5.5 / medium。P0/P1 0、P2 1、P3 1、coverage_complete）。テストは全部 0：uv sync --locked、ruff check、ruff format --check、pyright、pytest（896 passed、153 skipped）、e2e（1 passed）、git diff --check 0c2e6b1。
- PR #38 の CI（run 47390043497）：6つのジョブ（checks の Linux/macOS × Python 3.11/3.14、e2e の Linux/macOS）が success。head 58d931a、MERGEABLE・CLEAN（2026-12-04T17:52:31Z UTC の観測）。
- 既存の fixture の期待（`tests/fixtures/python/move_symbol/expected_*` の5つ、e2e の labels.py）の書き換えは空行だけ（`diff -rB` で差なし。実装担当の作業ログ）。既存のテストは消さず緩めていない。

## 逸脱と判断

- R-02 の追加（統括、2026-12-05、msg_77d3030726f7・msg_cc48e7f6c562）。
- T-07 の符号化は、今の ChangePlan の UTF-8 の契約の範囲で確かめる（Latin-1 の宣言付きで ASCII の内容が整う。非 UTF-8 のバイトは今の UNSUPPORTED_TARGET で止まる）。統合核は変えない（タスク担当、msg_c294ecb81bac への回答）。
- 仕様の変更 1：Rope が変えた変更していない組の間の空行を original に戻す（D-01）、T-05(d) の形を Rope の実際の振る舞いに合わせた（msg_e3bf79d8fca1）。レビュー記録を参照。
- D-02 の並べ替えでも、1行目の shebang と PEP 263 の位置の有効な符号化の宣言はファイルの先頭に残す（タスク担当、msg_a21b116cc0b0 への回答。意味を変えない解釈）。

## Residual Risks / Follow-ups

- FQG-001（P2）：docstring の前に普通のコメント（ライセンスの見出しなど）がある import のない移動先では、そのコメントが docstring の後ろへ移る。D-02 の「前の間を一緒に動かす」をファイルの先頭の間にも当てているため。次の Issue で、移動の前から先頭の間にあった行を見出しの側に残す直しを提案する。
- FQG-002（P3）：UTF-8 の BOM 付きのファイルでは整形が効かず、変更前の空行のまま残る（悪化はしない）。Rope の read が U+FEFF を残すため。

## レビュー記録

- 仕様のレビュー（spec-reviewer、Opus 5.5 / medium、standard）：round 2 で合格（2026-12-05）。P0〜P3 0。結果は worktree の `.workbench/spec-review/iss-00035/round-2.json`（`round-2.check.json` は exit 0）。分析は `review-response.md`。
  - 経過：round 1 は合格（P0・P1 0、P2 1、P3 1）。P2（docstring と定義で始まる既存の移動先のテストがない）と P3（T-03 の例の出所の誤り）を plan.cue で直し、round 2 で同じレビュアーが全体を確かめた。
  - standard なので2人目（ChatGPT）はなし。
  - 固定（sha256）：requirement.cue `f44e2744544ae91581f41c08b3867c879ac9154ca93d383f4bc613982c7d082b`、design.cue `20ae2fe808b4b865333c6a6130b1ee44f1bda506d9293106d3ec43f2c522157c`、plan.cue `ce39dbe63b0a8577a40b01174c843e9fde044af70b8279960a86cb8a125d0af0`。
  - R-02（移動先の docstring と from __future__ の位置）は、統括の判断（2026-12-05、msg_77d3030726f7・msg_cc48e7f6c562）でこの Issue に含めた。
- 仕様の変更 1（2026-12-05。実装担当の S-03 前の問い msg_e3bf79d8fca1 から。design D-01 に、Rope が変えた変更していない組の間の空行を original に戻す規則を足し、plan T-01 に (g)、T-05(d) の形を Rope の実際の振る舞いに合わせた）：spec-reviewer（Opus 5.5 / medium、standard）change1 round 1 で合格。P0〜P3 0。結果は `.workbench/spec-review/iss-00035/change1-round-1.json`（`change1-round-1.check.json` は exit 0。束縛の誤り1回の直しはレビューの回に数えない）。
  - 固定（sha256）：requirement.cue `f44e2744544ae91581f41c08b3867c879ac9154ca93d383f4bc613982c7d082b`、design.cue `cf8e8445676e8a11a5f7d320601482f31e4579c5ea62971de6320e6f12e97caa`、plan.cue `a9d713804043e667aad14014e88f3ab5036e204714a2a45bf0ca68d89a2210b6`。
  - セッションの値と手順の割り当ては変えない。
- 実装の後、plan.cue の手順の status だけを done に書き換えた（仕様の中身は合格の後と同じ）。
