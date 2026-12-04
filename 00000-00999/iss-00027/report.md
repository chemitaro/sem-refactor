---
種別: レポート（Issue）
ID: "iss-00027"
関連GitHub: ["#27"]
最終更新: "2026-12-04"
依存: ["requirement.cue", "design.cue", "plan.cue"]
---

# Result Summary

詳細: [Report Guide](../../../docs/authoring/report.md)

## Outcome

## Verification

### S-01 差分の見出しの引用

- コミット `036c52d4bdc71e506b6e542a987dfb1eb6413172`。
- T-01 は追加した Git 比較8件が修正前に `git_quote` 未定義で失敗し、実装後は8件通過。T-02 は引用前の `git apply --check` が終了コード128で拒否し、実装後は適用とバイト比較まで通過。T-03 の既存の期待値も維持し、`uv run pytest tests/test_preview.py` は31件通過。
- `uv sync --locked`、`uv run ruff check`、`uv run ruff format --check`、`uv run pyright`、`uv run pytest`、`git diff --check 20faa5c` はすべて終了コード0。全体は895件通過、e2e 1件スキップ、既存の Rope 警告2件。追加で入れた TypeScript fixture の144件を含む。
- 判断。空白を含む引用済みの名前にも TAB を付けることを実際の Git の出力で確認。仕様の逸脱なし。

### S-02 残りの参照の名前の境界

- コミット `583981669cdb7b96dc29c75b85c654c1680f06a0`。
- T-04 は修正前に `foo`・`pkg.mod`・`-x` の境界に関する3件が期待との差で失敗し、部分一致を保つケースなど2件は通過。修正後の `uv run pytest tests/test_leftover.py` は、既存6件を含め11件通過。
- `uv sync --locked`、`uv run ruff check`、`uv run ruff format --check`、`uv run pyright`、`uv run pytest`、`git diff --check 20faa5c` はすべて終了コード0。全体は900件通過、e2e 1件スキップ、既存の Rope 警告2件。
- 判断。パターンの端ごとに ASCII 識別子規則を適用し、スラッシュを含むパターンは既存の部分一致を維持。仕様の逸脱なし。

### S-03 退避の形式と読み戻し

- コミット `a921d4647e30dc5a7ae531a8720f3115f152e831`。
- T-05 は修正前の manifest に `sha256`・`file` がなく失敗。修正後に計画順の連番と内容を確認した。T-06 は大文字小文字を区別しない手元の macOS の対象ファイルシステムでスキップを確認した。大文字小文字を区別する環境の実行は Linux CI に残る。
- T-07 の書き換え・欠落・同じ内容へのリンクは、戻しの事前検査の実装前に3件失敗し、実装後は事前に停止した。退避読み込みの `O_NOFOLLOW` を一時的に外すとリンクのケースが終了コード5になって失敗し、フラグを戻した。戻し開始後に発生した内容変更と対象内へのリンクへの差し替えも、残りの書き込みを止めることを確認した。
- T-08 は前向きの移動と誤りの表の追加に対して修正前に失敗を確認した。修正後に `APPLY_FAILED_ROLLED_BACK` の原因が `BACKUP_CORRUPT` になることを確認し、CLI と参照文書の誤りの表を一致させた。
- `uv run pytest tests/test_apply.py tests/test_docs.py tests/test_errors.py` は102件通過、T-06 1件スキップ。`uv sync --locked`、`uv run ruff check`、`uv run ruff format --check`、`uv run pyright`、`uv run pytest`、`git diff --check 20faa5c` はすべて終了コード0。全体は907件通過、T-06 と e2e の2件スキップ、既存の Rope 警告2件。
- 判断。退避の境界検査で読み込みを拒んだ場合も、戻しの必要な退避を利用できないため F-01 に従って停止する。既存の検査は使い続け、既存テストの変更は退避パスの3か所と誤りの表への追加に限った。

### S-04 一時ファイルの検証とリンク拒否

- コミット `01fdd85fa49658a8b150274114365e917bb24481`。
- T-09 は一時ファイルの inode を維持した書き換えで、修正前は適用・戻しの両方が期待との差で失敗した。修正後は適用を境界エラーで止め、戻し側は対象に書き換え後の内容を残して失敗の理由を報告し、いずれも一時ファイルを片付けた。
- T-10 は対象の葉、保存した計画、途中のディレクトリで `O_NOFOLLOW` を一つずつ外し、それぞれ対応するテストが失敗することを確認した。退避の葉は S-03 で確認済み。フラグを戻した後、`uv run pytest tests/test_apply.py` は92件通過、T-06 1件スキップ。
- `uv sync --locked`、`uv run ruff check`、`uv run ruff format --check`、`uv run pyright`、`uv run pytest`、`git diff --check 20faa5c` はすべて終了コード0。全体は912件通過、T-06 と e2e の2件スキップ、既存の Rope 警告2件。
- 判断。適用と戻しは同じ内容検証を使い、名前を失ったときの日誌の除外は日誌に登録した一時ファイルに限った。

### S-05 SIGINT と作りかけの片付け

- コミット `872a072afb4acc3d495ba8d5914b848e38290e1f`。
- T-11・T-12 は、門の実装前に編集・作成中の処理完了と、戻し中の SIGINT の3件が期待との差で失敗した。削除と既存の置き換え後のケースは修正前から通過した。実装後は5件すべて通過し、戻し後に元の SIGINT ハンドラーが復元されることを確認した。
- T-13 は作成の直後に中断した計画・バックエンドのディレクトリが修正前に残ることを確認した。退避の片付けを一時的に外すと、作成直後・退避書き込み中・manifest 書き込み中の SIGINT および退避書き込み失敗の4件が失敗した。片付けを戻した後は、いずれも対象が元のままで作りかけが残らなかった。
- 判断。manifest の書き込み後にも退避内で SIGINT を確認する。書き込み中に届いた SIGINT を適用開始時の中断に分類すると、終了コード5となり退避が残ることを追加テストで再現したため、退避の終了までに中断として処理するようにした。
- `uv run pytest tests/test_apply.py tests/test_preview.py tests/test_backend.py` は194件通過、T-06 1件スキップ。`uv sync --locked`、`uv run ruff check`、`uv run ruff format --check`、`uv run pyright`、`uv run pytest`、`git diff --check 20faa5c` はすべて終了コード0。全体は922件通過、T-06 と通常実行時の e2e の2件スキップ、既存の Rope 警告2件。
- コミットを入力にする README e2e は、上記のコミットを作成してから `SEM_REFACTOR_E2E=1 uv run pytest tests/e2e -v` を実行した。1件通過、終了コード0。実行後も HEAD は一致し、作業ツリーはクリーンだった。

### S-06 最終品質ゲート attempt 01 の修正

- コミット `5dfa25f4fcc2519deb3b2750aa0c62d2ca2c0a88`（親は `8048b161cc50c0de1fa180530274258d2cfa8a9f`）。
- T-09 の追加4件は、適用と戻しの読み直し中に同じ inode のサイズを変えるか親を外へ動かすと、修正前に期待した停止にならず失敗した。修正後は対象と外へ動かした親を検査し、どちらの経路でも置き換えず、一時ファイルも片付いた。
- T-13(e) の保存経路は旧 `NamedTemporaryFile` の作成直後に同じ SIGINT を入れ、修正前は計画のディレクトリが残ることを確認した。修正後は `mkstemp` の作成直後に SIGINT が届いても、作りかけの計画ディレクトリが残らなかった。mark_applied の経路は退行の見張りとして、適用成功、`status: applied`、`.plan-*` の残留なしを確認した。
- 判断。内容の再読み込みは権限変更と親の最終確認より前に行い、置き換え直前は inode・サイズ・mtime だけを照合する。戻しの比較には退避に記録したハッシュを使った。仕様の逸脱なし。
- `uv run pytest tests/test_apply.py tests/test_preview.py` は138件通過、T-06 1件スキップ。`uv sync --locked`、`uv run ruff check`、`uv run ruff format --check`、`uv run pyright`、`uv run pytest`、`git diff --check 20faa5c` はすべて終了コード0。全体は966件通過、3件スキップ（通常実行時の e2e、T-06 と Skill installer の大小文字を区別する対象が必要なケース）、Rope 警告4件。
- コミット後の `SEM_REFACTOR_E2E=1 uv run pytest tests/e2e -v` は1件通過、終了コード0。HEAD は同じで作業ツリーはクリーン。

#### S-06 追加修正（fqg2 attempt 01）

- コミット `8f234c69de849afb4ffa374e6f1e0c617fced994`（親は `f667e3d55203804799f9019830a3527266d4e122`）。
- T-13(f) はバックエンドの片付け中の SIGINT で作業ディレクトリが残り、T-13(g) は計画・退避・バックエンドの3経路すべてで差し替え後のディレクトリが消えることを修正前に確認した。修正後は片付けを終えてから SIGINT が伝わり、差し替え済みの内容が残って元の例外インスタンスが伝わることを確認した。片付けに絞った11件はすべて通過。
- 判断。作成直後のデバイス番号と inode 番号を控え、片付け時に同じディレクトリであることを照合した。片付けの間は SIGINT を保留する。空の `backup/` の削除条件、共有する `plans/` と `tmp/` の扱いは従来の仕様どおり。要件・設計・計画の SHA-256 は変更なし。
- `uv run pytest tests/test_apply.py tests/test_preview.py tests/test_backend.py` は206件通過、T-06 1件スキップ。`uv sync --locked`、`uv run ruff check`、`uv run ruff format --check`、`uv run pyright`、`uv run pytest`、`git diff --check 20faa5c` は終了コード0。全体は997件通過、3件スキップ（通常実行時の e2e と大小文字を区別する対象が必要な2件）、Rope 警告4件。
- コミット後の `SEM_REFACTOR_E2E=1 uv run pytest tests/e2e -v` は1件通過、終了コード0。同じ HEAD で作業ツリーはクリーン。

## Residual Risks / Follow-ups

- 一時ファイルの読み直し中に同じ利用者が同じサイズで書き換え、更新が対象ファイルシステムの mtime の粒度内に収まる場合は検出できないことがある。仕様再レビューの P3 の判断に従い、制約上の対象外とはせず残る限界として記録した。

- 一時ファイルの読み直しの後、置き換えの前に、同じ inode を同じ大きさで書き換え、st_mtime_ns が控えと同じになる場合（粒度の粗いファイルシステム、または時刻を意図して戻す改ざん）は気づけない（design D-04 の残る限界。最終品質ゲート fqg2 の FQG-DATA-02 は、偶然の競合では起こらないとして反論した）。
- 状態ディレクトリの片付けで、所有の照合（lstat）と rmtree の始まりの間のマイクロ秒の窓に、同じ名前へ別の実ディレクトリが置かれると、そちらを消しうる（FQG-SEC-07 の残り。反論した）。
- README と skills/semantic-refactoring/SKILL.md に BACKUP_CORRUPT が載っていない（範囲外。統括への提案）。

## レビュー記録

- 仕様のレビュー（spec-reviewer、Opus 5.5 / high、strict）：round 2 で合格（2026-12-04）。P0〜P3 0。結果は worktree の `.workbench/spec-review/iss-00027/round-2.json`（`round-2.check.json` は exit 0）。分析と直しの記録は `review-response.md`。
  - 経過：round 1 は合格（P0・P1 0、P2 1、P3 3）。P2・P3 は実装担当が迷う記述なので直し（既存テストの書き換えの範囲、`_write_backup` の書き込みの手段、T-13(c) の注入、F-01 の題名）、round 2 で同じレビュアーが確かめた。
  - 2人目（chatgpt-spec-review-strict、Latest / Extra High）は得られなかった。セッション required-strict-github-connector-verificati-1653・-1654（カタログ bb7da7d）は、どちらも送信の前に `Prompt textarea did not appear before timeout` で失敗した（`promptSubmitted: false`、会話なし）。入力と環境が変わらないので3回目は送らず、二重のレビューではない。
  - 固定（sha256）：requirement.cue `7d2d9218230a2dfd990ccda66c5a7d81b6eca9fe52162388b551b22cc88e9bbe`、design.cue `545c3b93e0db791104b991e1751547f6238e54e4e72fae843b9ecf4e3de926de`、plan.cue `0ad6f4ddb51168ff1eee2f66548b3b81552cc5cf9fc2224c657b05ccbc76934a`。
- 区切りのレビュー CP-1（code-reviewer、Opus 5.5 / medium、strict。範囲 20faa5c..a921d46、S-01〜S-03）：round 1 で合格（2026-12-05）。標準の観点と仕様の観点の2人とも P0〜P3 0。結果は worktree の `.workbench/code-review/iss-00027-cp1/round-1-standards.json` と `round-1-spec.json`（どちらも `.check.json` は exit 0）。タスク担当の確認: a921d46 で ruff・pyright・pytest（907 passed、2 skipped：e2e と T-06 の大文字小文字の skip）・git diff --check が終了コード 0。
- 最終品質ゲート iss-00027-fqg1 attempt 01（候補 8048b16）：不合格。主レビュー（quality-gate-reviewer、Opus 5.5 / high）は合格（P3 1）。2人目は ChatGPT が送る前に得られず、代わりの GPT-6.2 Astra / high が P1 4・P2 1。分析は worktree の `.workbench/final-quality-gate/iss-00027-fqg1/review-response.md`（P1 3件を直す、FQG-TEST-04 は反論）。テストは全部合格。
- 仕様の変更 1（FQG の直しのため design D-04・D-06、plan S-06・T-09・T-13 を改めた）：spec-reviewer（Opus 5.5 / high、strict）round 1 で合格（2026-12-05）。P0〜P2 0、P3 2。結果は `.workbench/spec-review/iss-00027/change1-round-1.json`（`change1-round-1.check.json` は exit 0）。
  - 固定（sha256）：requirement.cue `7d2d9218230a2dfd990ccda66c5a7d81b6eca9fe52162388b551b22cc88e9bbe`、design.cue `9929c110d608869a2a9fbea20caafa221981b345a9b7d2ba44aafe2b1b1e0ee0`、plan.cue `3011dc0840179c6790212ba197804f3ccdc09345b1044982a75fee4646a4d559`。
  - 2人目（ChatGPT）は前の2回と環境が変わらないので送らなかった。
- 最終品質ゲート iss-00027-fqg2（開始 20faa5c、仕様の変更 1 の後の sha256 で固定）：attempt 02 で合格（2026-12-05）。合格のコミットは 8f234c6。
  - attempt 01（f667e3d。S-06 と origin/main e7f5b30 のマージ）：主は pass、テストは全部 0、Astra は P1 3。FQG-REC-06 と FQG-SEC-07 を 8f234c6 で直し、FQG-DATA-02 は反論した。
  - attempt 02（8f234c6）：主レビュー（quality-gate-reviewer、Opus 5.5 / high）は pass（P2 1）。テストは全部 0（pytest 997 passed・3 skipped、e2e 1 passed）。Astra（GPT-6.2 Astra / high）は P1 2（FQG-SEC-07 の残る窓、FQG-DATA-02）で、どちらもコードを変えずに反論した。
  - ChatGPT は、Chrome の承認待ちで送信の前に失敗する状態が続いたので送らず、Astra で代えた。
  - 記録：worktree の `.workbench/final-quality-gate/iss-00027-fqg2/closure.md` と `review-response.md`。

## 逸脱と判断

- 統括の回答 msg_58f80f5e68e6（2026-12-04）により、backend.py の作業ディレクトリの作成と片付けの部分を範囲に含めた（design D-06）。epic R-02 の「計画の下」は状態ディレクトリの tmp を含むと解釈した。
- 仕様の変更 1 の P3 2件は文書を直さず（sha を保つ）、次のとおり扱う。(1) T-13(e) の mark_applied の経路は apply_plan が defer_interrupt の中で呼ぶので修正の前でも .plan-* が残らない。この経路は退行の見張りとして、apply の成功と status applied と .plan-* が残らないことを確かめ、先に失敗を見る対象は save_plan の経路の (e) に限る。(2) D-04 の残る限界（mtime の粒度の中での同じ大きさの書き換え）は epic-00026 の constraints が対象外とするものではない。epic-00002 の constraints が対象外とするのは置き換え直前の極めて短い窓だけで、この窓はそれより長い。同じ利用者が読み直しの間に同じ大きさで書き換え、かつ mtime の粒度（APFS・ext4 は ns）の中に収まる場合だけで、Residual Risks に書いて統括に報告する。
- 最終品質ゲート iss-00027-fqg2 の attempt 01 で、Astra の P1 2件を直す。どちらも design D-06 の意味の中の実装の補強として扱い、仕様は変えない。分析は worktree の `.workbench/final-quality-gate/iss-00027-fqg2/review-response.md`。
  - FQG-REC-06：片付けを `defer_interrupt()` の中で行う。R-02 の「残さない」を片付けの最中の SIGINT でも守るため。
  - FQG-SEC-07：作成時の `(st_dev, st_ino)` と照らしてから消す。D-06 の「作ったときだけ、その計画のディレクトリを消す」を守るため。
  - 見張りのテストは T-13 に足す。
  - FQG-DATA-02（mtime をナノ秒まで戻す同じ大きさの書き換え）は、epic-00002 の constraints の想定（エディターや別のエージェントの偶然の競合）の外の意図した改ざんとして反論し、コードは変えない。
