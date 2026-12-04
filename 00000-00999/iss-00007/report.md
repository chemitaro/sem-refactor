---
種別: レポート（Issue）
ID: "iss-00007"
関連GitHub: ["#7"]
最終更新: "2026-12-04"
依存: ["requirement.cue", "design.cue", "plan.cue"]
---

# Result Summary

詳細: [Report Guide](../../../docs/authoring/report.md)

## Outcome

- 言語バックエンドの呼び出し契約（`backend.py`：子プロセスを新しいセッションで起動し、selectors で入出力を扱い、時間切れ・中断ではプロセスのグループを SIGKILL して回収、応答の検証と BACKEND_* の写像）、引数のパスの正規化と言語の振り分け（`language.py`、`listing.py`、LANGUAGE_AMBIGUOUS を含む）、プレビュー（`preview.py`：plan.json・diff.patch・要約の保存）、旧パスの残りの警告（`leftover.py`）、doctor の枠組み（`doctor.py`）、CLI の `move-file`・`move-symbol`・`rename-symbol`・`doctor`（`cli.py`）を加えた。
- 保存と事前検証の強化 E1（境界を確かめた親のディスクリプターからハッシュを読む）と E4（plan.json を O_NOFOLLOW|O_NONBLOCK で開き、通常のファイルだけを受ける）を入れた。
- 最終品質ゲートで、中断の経路（Popen の内部と直後、plan.json の公開の直後）と、root の差し替えの競合（BACKEND_RACE）を直した。
- 実装は Codex gpt-6.2-sol / medium（S-01〜S-05 と最終品質ゲートの直し2回）、コミット 08c7a54、b2433d2、648e281、7aa6006、c137005、5686b0c、66311d7。

## Verification

- 最終品質ゲート（キャンペーン `iss-00007-fqg1`、start 370dad9、strict）は attempt 3 で合格。合格したコミットは 66311d74a88bccab9deaf008a4196b59be4f6fcc。closure は worktree の `.workbench/final-quality-gate/iss-00007-fqg1/closure.md`。
- 66311d7 で test_commands の6つ（`uv sync --locked`、`uv run ruff check`、`uv run ruff format --check`、`uv run pyright`、`uv run pytest`、`git diff --check 370dad9`）がすべて終了コード0。pytest は 376 件成功。
- 偽のバックエンド（LAUNCHERS の monkeypatch）で、要求の JSON、応答の検証、保存、要約、BACKEND_* の各失敗、言語の振り分け、doctor の集約、旧パスの残りの警告、3つの CLI の通しを確かめた。テストは一時ディレクトリの中だけで対象と状態ディレクトリを作る。
- PR #17（https://github.com/chemitaro/sem-refactor/pull/17）の CI：run 47284299024（pull_request、head 66311d7）で ubuntu-latest・macos-latest × Python 3.11・3.14 の4ジョブがすべて success。GitHub は MERGEABLE・CLEAN（2026-12-04T06:50Z 観測）。

## Residual Risks / Follow-ups

- 改行などの制御文字を含むパスで、diff.patch の見出しの行が崩れる（表示だけ。plan.json と apply の安全性には影響しない）。パスのクォートを後の Issue で検討する。
- 作業ディレクトリを作った直後に中断されると、状態ディレクトリの tmp に空のディレクトリが残ることがある（対象には書かない）。
- iss-00006 の apply の既存のテストが、要約の追加以外の理由でも書き換えられている（R-05 の4つ目の受け入れの条件の文言との差。振る舞いの退行ではない）。
- SIGINT の保留はメインスレッドでだけ働く（他のスレッドからの呼び出しでは従来どおり）。
- バックエンドの request の `options` の鍵（`source_roots`、`python_venv`、`tsconfigs`）とバックエンドの義務は iss-00007 の design で決めた。epic-00002 の契約への取り込みを統括に提案する。

## レビュー記録

- 仕様のレビュー（spec-reviewer、Opus 5.5 / high、strict）：round 4 で合格（2026-12-04）。P0〜P3 0。結果は worktree の `.workbench/spec-review/iss-00007/round-4.json`（`round-4.check.json` は exit 0）。分析と直しの記録は `review-response.md`。
  - 経過：round 1 合格（P2 3、P3 5）、round 2 合格（P2 2）、round 3 合格（P3 1）。各回の P2・P3 と2人目の P1 を直したため、round 4 は上限の3回を超えた、直した文書の確認の回（spec-reviewer の新しい P0・P1 を受けて回したのではない）。
  - 固定：SpecDock のカタログ `spec-dock/canonical` 845a642f58eb313420babe2a12349477eef54bc9。sha256 は requirement.cue `346d9c24d058d1cc0a6ce35c4b0b02d394b09d7b323083aa1844f1bdeee7e123`、design.cue `4c244591c99417bb07d4089d195f2a3b60432c2289d907ea041e7a24fe1abfe8`、plan.cue `d2fa4de9d88505969b81d3438552805d63b2dad5b99320dea8f9ec93c0f5e537`。
- 仕様のレビューの2人目（chatgpt-spec-review-strict、Latest / Extra High）：round 1（カタログ 1dd1c83、session …-1646、モデルの選択の証拠あり）は不合格（P1 8、P2 4。理由の文は P1 7 と書いたが、ChatGPT 自身が次の回で集計の誤りと訂正）。round 2（3da6761、followup …-1648）は不合格（P1 2、P2 3、P3 1。followup のためモデルの選択は skipped・verified=no、推論 Extra High は verified）。P1 はすべて正しいと判断して直した（review-response.md）。
  round 2 の最初の followup（…-1647）は、保存した会話を読み込めずに送信の前に止まった。round 3（845a642、followup …-1649）は「Prompt did not appear in conversation before timeout」で止まり、harvest でも送られた発言がなかった。ChatGPT は合否の条件ではないので、spec-reviewer の合格と、2人目の P1 をすべて直したことで進める。
- 区切りのレビュー CP-1（code-reviewer、Opus 5.5 / medium、strict。範囲 370dad9..648e281、S-01〜S-03）：round 1 で合格（2026-12-04）。標準の観点と仕様の観点の2人とも P0〜P3 0。結果は worktree の `.workbench/code-review/iss-00007-cp1/round-1-standards.json` と `round-1-spec.json`（どちらも `.check.json` は exit 0）。タスク担当の確認: 648e281 で test_commands の6つが終了コード0（pytest 338 件成功、pyright 0 件）。
- 最終品質ゲート（キャンペーン `iss-00007-fqg1`、strict、second_opinion chatgpt）：attempt 3 で合格（2026-12-04）。合格したコミット 66311d74a88bccab9deaf008a4196b59be4f6fcc。
  - 主レビュー（quality-gate-reviewer、Opus 5.5 / high）：attempt 1〜3 ともに pass。attempt 3 は P0〜P2 0、P3 2（FQG-001、FQG-002）、coverage complete（`attempts/03/review.check.json` exit 0）。
  - テストの列：attempt 1〜3 ともに6コマンドが終了コード0（attempt 3 は pytest 376 件成功）。
  - ChatGPT（chatgpt-code-review-strict、Latest / Extra High の選択の証拠あり）：attempt 1（c137005、session …-1650）は P1 3件、attempt 2（5686b0c、…-1651）は P1 1件で、すべて正しいと判断して直した（5686b0c、66311d7）。attempt 3（66311d7、…-1652）は patch is correct、P0/P1 なし、P2 2件（残るリスクに記録）。コードレビューのラッパーは `--followup` を拒む（OUS-S001）ため各 attempt は新しい会話。
  - 分析は worktree の `.workbench/final-quality-gate/iss-00007-fqg1/review-response.md`、closure は同じ場所の `closure.md`。
