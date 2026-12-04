---
種別: レポート（Issue）
ID: "iss-00030"
関連GitHub: ["#30"]
最終更新: "2026-12-04"
依存: ["requirement.cue", "design.cue", "plan.cue"]
---

# Result Summary

詳細: [Report Guide](../../../docs/authoring/report.md)

## Outcome

- 状態: S-01〜S-03 完了、最終品質ゲート合格。PR とその CI は下の Verification に追記する。ブランチ `chemitaro/iss-00030`、開始のコミット 20faa5c。
- S-01（cc8eed7）: `install-skill --force` の入れ子の検査を `_paths_overlap`（`relative_within` と、区別しないファイルシステムでの NFC・casefold の成分の比較）に替え、大文字小文字・Unicode の正規化の別名の入れ子も `STATE_DIR_INSIDE_TARGET`（3）で拒む。判定の `OSError` は details の `reason: overlap_unknown` 付きで同じ誤りで止める。
- S-02（5be2de3）: README の Agent Skill の節に `### If the Claude Code path already exists`（`ls -ld` の確かめ、`mv` の退避、`ln -sfn` の作り直し）を足した。e2e の10個の囲みは変えていない。
- S-03（aa2ce75）: `test_backend_pipe_and_child_lifetime` の時間制限を起動から切り離し（成功・プロトコル誤り 8 秒、時間切れ 5 秒で偽のバックエンドは 20 秒待つ）、偽の子の寿命を 30 秒にして子の終了を heartbeat の flock の解放で確かめる。ctime の rename・move・symbol のテストは共通の `change_keeping_mtime`（ctime が開始の時刻に届くまで上限 1 秒で繰り返す）にした。本体は変えていない。
- c9f6d30: origin/main（9ae0eb3、iss-00028）を取り込んだマージ。
- 実装担当: Codex gpt-6.2-sol / medium（Orca dispatch ctx_b390be467b6b）。計画どおり、逸脱なし。

## Verification

- 最終品質ゲート（キャンペーン `iss-00030-fqg1`、開始 20faa5c、standard、second_opinion none、quality-gate-reviewer Opus 5.5 / medium、5観点）: attempt 01（aa2ce75）合格の後、PR の前に main が進んだため取り込み、attempt 02（c9f6d30）で合格。P0〜P3 0、coverage complete。test_commands 7件すべて終了コード 0（pytest 924 passed、2 skipped、e2e 1 passed）。closure は worktree の `.workbench/final-quality-gate/iss-00030-fqg1/closure.md`。record_paths は空で、記録だけのコミットはない。
- 揺れの再現（直す前）: OrbStack の Linux aarch64 コンテナ（`--cpus 0.5`、CPU を使い続ける6プロセス）で、`test_backend_pipe_and_child_lifetime` の4ケースが3試行とも失敗（成功とプロトコル誤りのケースが `BACKEND_TIMEOUT`）。ctime はコンテナで再現せず（5回成功、OverlayFS・tmpfs で ctime が `time_ns()` より前になったのは 0/1000）。同じ Linux の `CLOCK_REALTIME_COARSE` は 1000/1000 回で後れ（中央値 約 −1.39 ms）、CI の run 47330140293（ubuntu × Python 3.14・3.11）で同じ型のテストが `BACKEND_RACE` を受けず失敗した記録と iss-00013 の報告を、R-03 の受け入れのとおり再現の証拠とした。修正後は同じ負荷の条件で3試行とも成功。
- 30 回の繰り返し（直した後、対象の4つの node id = 8ケースを反復ごとに別の pytest プロセスで）: macOS 27.2.1 arm64（Python 3.15.2、Node 24.14.0）で 30/30 成功（240ケース）。OrbStack Linux aarch64（Python 3.11.18、Node 24.23.0、pnpm 10.34.5、作業ツリーは読み取りでマウント、HOME と状態はコンテナの一時領域）で 30/30 成功（240ケース）。台本とログは worktree の `.workbench/impl/iss-00030/`（`repeat-macos.log`、`repeat-linux.log`、`summary.md`）。CI は x86_64 の ubuntu なので、PR の CI の6つのジョブの合格も合わせて確かめる。

- PR #32（https://github.com/chemitaro/sem-refactor/pull/32）の CI: run 47364781848（pull_request、head c9f6d30）で checks の4ジョブ（ubuntu・macOS × Python 3.11・3.14）と e2e の2ジョブ（ubuntu-latest・macos-latest）がすべて success。watch-pr-checks exit 0、OBSERVED_CI_PASS、MERGEABLE・CLEAN（2026-12-04T15:32Z 観測）。マージは統括が行う。

## Residual Risks / Follow-ups

- R-14（この開発環境での導入と手の確認）は統括が全 Issue のマージの後に行う。
- 30 回の繰り返しは macOS arm64 と Linux aarch64 で行った。x86_64 の ubuntu は PR の CI の1回の合格だけで、繰り返してはいない。
- ctime の揺れは手元で再現せず、CI の失敗の記録と時計の測定を証拠とした。

## レビュー記録

- 仕様のレビュー（spec-reviewer、Opus 5.5 / medium、standard）：round 2 で合格（2026-12-04）。P0〜P2 0、P3 1。結果は worktree の `.workbench/spec-review/iss-00030/round-2.json`（`round-2.check.json` は status pass）。分析と直しの記録は `review-response.md`。
  - 経過：round 1 合格（P2 2、P3 1。実装の前に直した）、round 2 合格（P3 1：`_paths_overlap` の単体のテストで「偽なら重ならない」を確かめる成分は、存在しないものにする。文書は変えず、実装担当に伝える）。
  - 固定（sha256）：requirement.cue `38caed082d0666e04d65507cc07d5eff7fcb5111ff80596947395ec6e076ad65`、design.cue `bbad21c073fc7618f98c155ee08c2d3b1ef915f7b4cb8446446b860f7f0135d3`、plan.cue `4b0ebb78716b4202abb1c6273a32a26786b53a182ab85ce5dd0da092a739fd33`。
- 統括への確認（2026-12-04、msg_eea9b581f739）：別名の入れ子の誤りのコードは `STATE_DIR_INSIDE_TARGET` のまま（epic-00026 R-11 は統括が直した）。30 回の繰り返しは手元の macOS と OrbStack の Linux コンテナで行い、PR の CI の6つのジョブの合格も確かめる。
