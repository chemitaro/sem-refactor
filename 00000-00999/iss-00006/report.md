---
種別: レポート（Issue）
ID: "iss-00006"
関連GitHub: ["#6"]
最終更新: "2026-12-04"
依存: ["requirement.cue", "design.cue", "plan.cue"]
---

# Result Summary

詳細: [Report Guide](../../../docs/authoring/report.md)

## Outcome

## Verification

## Residual Risks / Follow-ups

## レビュー記録

- 仕様のレビュー（spec-reviewer、Opus 5.5 / high、strict）：round 4 で合格（2026-12-04）。P0〜P3 0。結果は worktree の `.workbench/spec-review/iss-00006/round-4.json`（`round-4.check.json` は exit 0）。分析と直しの記録は `review-response.md`。
  - 経過：round 1 は不合格（P1 1、P2 2、P3 2）。round 2 は合格（P2 1、P3 1）。round 3 は合格（P2 2）。round 3 の P2 は、直さないと仕様とテストが食い違って実装が止まるので、合格の後に直した。round 4 は、上限の3回を超えた、直した文書の確認の回（新しい P0・P1 を受けて回したのではない）。
  - 固定：SpecDock のカタログ `spec-dock/canonical` c4e01bb6c2bf446ea5dae6bde81701801c08afac。sha256 は requirement.cue `e84e85774a1e50b76a75c5a1ebe1d4beb9232b2a5413c71c243e3bf5d0cc53bd`、design.cue `3324ba9baef73b6ffa89e2a79007a87b31a5d70b6a28ed87211b082e8d38de85`、plan.cue `fc70d51e0fdc6e6e1c0d046662b7ce852950c62bbb90690a58603865258bd13d`。
  - 途中で統括が epic-00002 の契約を直したので（存在の規則、root への flock、置き換え直前の境界の再確認、NAME_CONFLICT、INTERNAL_ERROR、D-02 の条件の code）、それに合わせた（統括の msg_edd40d174558、msg_ab657b5b30b8）。
- 仕様のレビューの2人目（chatgpt-spec-review-strict、Latest / Extra High）：round 1（b0a3f31）は不合格（P1 8）、round 2（256b174、followup）は不合格（P1 5、P2 1）。P1 はすべて正しいと判断して直した（review-response.md）。
  round 3 は取れなかった。followup は2回とも、保存した会話を読み込めずに止まった（resume-conversation）。新しい会話での送信は2回とも、入力欄が出ずに止まった（execute-browser「Prompt textarea did not appear before timeout」、session …-1641・…-1642）。どれも送信の前の失敗。ChatGPT は合否の条件ではないので、Claude の合格で進める。round 2 の followup では、モデルの選択の証拠が skipped（verified=no）だった。
- 仕様の直し 1（実装中、実装担当の質問 msg_8946e4de97ab による。D-03 の条件1と条件2の分け方、T-04）：spec-reviewer（Opus 5.5 / high）が新しい系列の round 1 で合格（2026-12-04、`.workbench/spec-review/iss-00006/change1-round-1.json`、P0〜P2 0、P3 1）。固定：カタログ 5eede753772d24efc48a5b548b7183a5e40e732c、sha256 は requirement.cue `e84e85774a1e50b76a75c5a1ebe1d4beb9232b2a5413c71c243e3bf5d0cc53bd`、design.cue `b6d784e09cc54c53370809cb9387c168c7d4ae95140fa54fe15678ad60552674`、plan.cue `86a40707a11587799284389102e1aa32df081f9a67c6a3ff0d0bc83f29e8ae9c`。
  P3（条件1(c) の正規の鍵が D-04 の字句の検査より先に解決され、NUL を含むパスが INTERNAL_ERROR になる）は、意味を変えない解釈として扱う：D-04 の1（字句）の検査を、条件1(c) より先に行う（実装担当に伝え、逸脱と判断に記録させる）。
- 区切りのレビュー CP-1（code-reviewer、Opus 5.5 / medium、strict。範囲 03e2675..53337d5、S-01〜S-03）：round 1 で合格（2026-12-04）。標準の観点と仕様の観点の2人とも P0〜P2 0、P3 1 ずつ。結果は worktree の `.workbench/code-review/iss-00006-cp1/round-1-standards.json` と `round-1-spec.json`（どちらも `.check.json` は exit 0）。
  - P3（標準）：`fsrules.destination_exists` が、移動元と同じ実体（ハードリンク）の移動先を、名前が畳んで等しいかを見ずに「存在しない」とみなす。別名のハードリンクへの移動が衝突にならず、rename が何もしない結果になりうる。直す：除外を、畳んだ名前が等しく文字列が違う場合（大文字・小文字だけの改名）に限る。
  - P3（仕様）：T-04 の条件1の違反と T-06 の一部が、save_plan の経路で「plans/ に何も増えない」ことを確かめていない。直す：`test_save_does_not_store_malformed_or_conflicting_plans` の parametrize に足す。
  - どちらも合否には関わらないが、直すのが小さく安全側なので、S-04 の前の直しのコミットとして実装担当に送った。直しは最終品質ゲートで確かめる。
