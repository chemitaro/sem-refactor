package spec

// 計画（Issue）。作業しながら、手順の status をここで更新する。

goal: "統合核の残りの不具合（差分の見出し、残りの参照、退避、一時ファイル、SIGINT、作りかけのディレクトリ）を、失敗するテストを先に書いて直し、最終品質ゲートと PR の CI（6つのジョブ）に合格させる。"

// 各手順は TDD（tdd スキル）で、先にテストを書いて失敗（または退行の検出）を見てから実装する。各手順の終わりに test_commands（e2e を除く）を通してコミットする。
// 開始のコミットは 20faa5c（main、PR #25 のマージ）。ブランチは chemitaro/iss-00027。
steps: {
	"S-01": {title: "差分の見出しの引用（D-01）。振る舞い: 引用の要るパスの diff.patch が git apply で読める。確かめ: T-01〜T-03（uv run pytest tests/test_preview.py）。完了: test_commands（e2e を除く）が通りコミット。区切りのレビューなし", realizes: ["R-01", "F-02"], status: "done", session: "impl"}
	"S-02": {title: "残りの参照の名前の境界（D-02）。振る舞い: 名前の一部の一致で LEFTOVER_REFERENCE が出ない。確かめ: T-04（uv run pytest tests/test_leftover.py）。完了: test_commands（e2e を除く）が通りコミット。区切りのレビューなし", realizes: ["R-05", "F-02"], status: "done", after: ["S-01"], session: "impl"}
	"S-03": {title: "退避の置き方・読み戻しの検証・BACKUP_CORRUPT と docs（D-03）。振る舞い: 退避が衝突せず、壊れた退避で戻しが何も書かずに止まる。確かめ: T-05〜T-08、T-14（uv run pytest tests/test_apply.py tests/test_docs.py tests/test_errors.py）。完了: test_commands（e2e を除く）が通りコミット。区切りのレビュー CP-1 の最後", realizes: ["R-03", "F-01", "F-02"], status: "done", after: ["S-02"], session: "impl"}
	"S-04": {title: "一時ファイルの内容の確認と O_NOFOLLOW の回帰テスト（D-04）。振る舞い: 置き換えの前に一時ファイルの中身の食い違いで止まり、葉と途中のリンクが拒まれる。確かめ: T-09、T-10（uv run pytest tests/test_apply.py）。完了: test_commands（e2e を除く）が通りコミット。区切りのレビューなし", realizes: ["R-04", "F-03", "F-02"], status: "done", after: ["S-03"], session: "impl"}
	"S-05": {title: "SIGINT の門と作りかけのディレクトリの片付け（D-05、D-06。backend.py は作業ディレクトリの部分だけ）。振る舞い: 書き込みと戻しの途中の SIGINT の後に対象が元に戻り、状態ディレクトリに作りかけが残らない。確かめ: T-11〜T-13、T-14（uv run pytest tests/test_apply.py tests/test_preview.py tests/test_backend.py）。完了: test_commands が全部通りコミット。区切りのレビューなし（最終品質ゲートで見る）", realizes: ["R-02", "F-04", "F-02"], status: "done", after: ["S-04"], session: "impl"}
	"S-06": {title: "最終品質ゲート attempt 01 の直し（D-04 の write_verified_temporary・verify_temporary_unchanged と順、D-06 の _write_state_file と save_plan の片付け）。振る舞い: 読み直しの途中の一時ファイルの変化と親の移動で置き換えずに止まり、状態ファイルの一時ファイルの作成直後の中断で .plan-* と計画のディレクトリが残らない。確かめ: T-09、T-13、T-14（uv run pytest tests/test_apply.py tests/test_preview.py）。完了: test_commands が全部通りコミット。区切りのレビューなし（最終品質ゲートで見る）", realizes: ["R-02", "R-04", "F-03", "F-02"], status: "doing", after: ["S-05"], session: "impl"}
}

tests: {
	"T-01": {title: "git_quote の単体: 名前 `plain.py`、`a b.py`、改行・TAB・0x01・`\"`・0x7F・`é` を含む名前のそれぞれのファイルを一時の Git リポジトリに add し、`git_quote(name)` が `git ls-files` の行と、`git_quote(\"b/\" + name)` が `git diff --cached`（core.quotePath の既定）の `+++` の行の名前（行末の TAB を除く）と一致する。名前は対象のファイルシステムが受け付けるものだけ（作れなければ skip）", verifies: ["R-01"]}
	"T-02": {title: "git apply: 改行・TAB・`\"`・非 ASCII・空白を含むパスの編集、移動（編集あり・なし）、作成、削除を含む計画を偽のバックエンドでプレビューし、プレビューの前の木を写した新しい Git の作業ツリーで `git apply --check diff.patch` が終了コード 0、`git apply` の後の木のバイト列が計画の後の内容と一致する。空白を含むパスの `---`・`+++` の行末が TAB", verifies: ["R-01"]}
	"T-03": {title: "引用の要らないパスだけの計画: 既存の test_render_diff_mixed_changes と test_save_preview_writes_verified_diff の期待のバイト列がそのまま通る", verifies: ["R-01", "F-02"]}
	"T-04": {title: "残りの参照: パターン `foo` で、新しい内容に `foo_bar`・`myfoo`・`$foo2` だけがあるとき警告が出ず、`foo(`・`x.foo`・行末の `foo` があるときは各行に1つ出る。`pkg.mod` は `pkg.mod2` に一致せず `pkg.mod.sub` に一致する。`/old` と `pkg/mod` のような `/` を含むパターンは部分一致のまま（`/older` にも一致）。既存の test_leftover.py がそのまま通る", verifies: ["R-05", "F-02"]}
	"T-05": {title: "退避の形: 前のパスが2つ以上の計画の apply（戻しを起こす）の後、`details.backup_dir` の `manifest.json` が D-03 の鍵（path、mode、sha256、file）を前のパスの順に持ち、`file` が `files/0`、`files/1`…で、そのファイルの中身が元の内容。`files/` の下にサブディレクトリがない", verifies: ["R-03"]}
	"T-06": {title: "退避の衝突: 対象が大文字小文字を区別するとき（区別しなければ skip）、`A.py` と `a.py` の編集の計画を、`apply._write_backup` と `apply._read_backup` を包んで退避の最後の名前を小文字に畳む偽物の状態ディレクトリで apply し、mark_applied の失敗で戻すと、終了コード 5・APPLY_FAILED_ROLLED_BACK で両方が元の内容に戻る（修正の前は衝突で失敗する）", verifies: ["R-03"]}
	"T-07": {title: "壊れた退避: 編集・移動・削除を含む計画で mark_applied を失敗させ、その中で (a) 編集のファイルの退避の中身を書き換える、(b) 退避のファイルを消す、(c) 退避のファイルを同じ内容のファイルへのシンボリックリンクに替える。どれも終了コード 6・BACKUP_CORRUPT、`details` に cause・backup_dir・corrupt・unrestored（日誌の全項目、新しい順、backup_corrupt と rollback_stopped）があり、対象の木が mark_applied の直前と同じ（戻しが何も書かない）。計画の status は ready", verifies: ["R-03", "R-04", "F-01"]}
	"T-08": {title: "前向きの経路の壊れた退避: 編集のない移動の計画で、移動の前に移動元の退避を書き換えると、終了コード 5・APPLY_FAILED_ROLLED_BACK で `details.cause.code` が BACKUP_CORRUPT、対象は apply の前と一致する。errors.py の BACKUP_CORRUPT の終了コードが 6 で、docs/reference.md の誤りの表に載る（既存の test_docs の表の検査）", verifies: ["R-03", "F-01"]}
	"T-09": {title: "一時ファイルの中身: FileOps.write_all を包み、書いた後に同じ一時ファイルを名前で r+b に開いて別の内容を書く。apply の中（1回目の書き込み）では終了コード 3・PATH_OUTSIDE_ROOT（reason changed_during_apply）で対象が元のまま、一時ファイルが残らない。戻しの中（mark_applied を失敗させ、2回目の書き込み）では終了コード 6・APPLY_FAILED_PARTIAL、unrestored が `[{path, reason: changed_during_apply}]` で、対象は apply の後の内容のまま、別の内容が書かれない（修正の前は別の内容で置き換わる）。加えて、FileOps.read_file を包んで一時ファイルの読み直しの直後に (a) 別の大きさの内容を同じ inode に書き込む、(b) 親のディレクトリを対象の外へ移す、のどちらでも、apply の中では終了コード 3・PATH_OUTSIDE_ROOT（changed_during_apply）で対象と外のディレクトリに別の内容が書かれず、戻しの中では終了コード 6・unrestored が changed_during_apply になる", verifies: ["R-04", "F-03"]}
	"T-10": {title: "O_NOFOLLOW の回帰: (a) state.validate_plan の後に前のパスの葉を同じ内容のファイルへのリンクに替える → 終了コード 3・PATH_IS_SYMLINK、何も書かれない。(b) plan.json を同じ内容の写しへのリンクに替える → 終了コード 4・BACKEND_PROTOCOL_ERROR。(c) fileops の checked_parent を包み、境界の確認の直後に途中のディレクトリを同じ中身の外のディレクトリへのリンクに替える → 終了コード 3・PATH_OUTSIDE_ROOT（changed_during_apply）、外のディレクトリと対象に何も書かれない。(d) 退避のリンクは T-07 (c)。各テストに、どのフラグの退行を検出するかを書く", verifies: ["R-04", "F-02"]}
	"T-11": {title: "書き込みの途中の SIGINT: FileOps の write_all（編集の一時ファイル）、open_exclusive（作成）、unlink（削除の後）を包み、その中で signal.raise_signal(SIGINT) を呼ぶ。どれも終了コード 5・APPLY_FAILED_ROLLED_BACK（cause.code が KeyboardInterrupt）、対象の木（パスとバイト列）が apply の前と一致、status は ready。退避の途中（_write_backup の2回目）に送ると終了コード 1・INTERNAL_ERROR（details.exception が KeyboardInterrupt）、対象は元のまま、その退避のディレクトリと空の backup/ が残らない。既存の test_sigint_after_replace_is_rolled_back がそのまま通る", verifies: ["R-02"]}
	"T-12": {title: "戻しの途中の SIGINT: mark_applied を失敗させ、戻しの FileOps.replace（restore_replaced）と unlink（作成の取り消し）の直後に raise_signal(SIGINT) を呼ぶ。戻しが最後まで進み、終了コード 5・APPLY_FAILED_ROLLED_BACK、対象が apply の前と一致（修正の前は APPLY_FAILED_PARTIAL）。門を出た後に SIGINT の扱いが元の扱いに戻っている", verifies: ["R-02", "F-04"]}
	"T-13": {title: "作りかけのディレクトリ: (a) save_plan で plans/<id> の mkdir の直後に SIGINT → KeyboardInterrupt、plans/ の下が空。(b) apply で退避のディレクトリの作成の直後に SIGINT → INTERNAL_ERROR、plans/<id>/backup が残らない。(c) apply で _write_backup の2回目を STATE_DIR_UNWRITABLE（state.state_unwritable）を上げる偽物に替える → 終了コード 4・STATE_DIR_UNWRITABLE、退避のディレクトリが残らない。(d) run_backend で tmp/<作業> の作成の直後に SIGINT → KeyboardInterrupt、tmp/ の下が空で、バックエンドは起動されない。(e) _write_state_file の一時ファイルの作成（tempfile.mkstemp を包む）の直後に SIGINT → save_plan では KeyboardInterrupt で plans/ の下が空、mark_applied の経路（apply の成功の直前）では計画のディレクトリに .plan-* が残らない。(a)(b)(d)(e) は修正の前は残る", verifies: ["R-02"]}
	"T-14": {title: "既存の回帰: test_commands の全部が通る。既存のテストは消さず、条件を緩めない。書き換えは D-03 の2種類だけ（退避のパスの3つの確かめを manifest で引く形にする、test_errors.py の期待の表に BACKUP_CORRUPT: 6 を足す）", verifies: ["F-02"]}
}

verification: """
	各手順で、先に書いたテストの失敗（または、退行の検出のテストは、該当のフラグや確かめを一時的に外すと失敗すること）を確かめてから実装し、test_commands（e2e を除く）を通してコミットする。S-05 の後に e2e も通す。
	区切りのレビュー CP-1 を S-03 の後に行い、最後に final-quality-gate を開始のコミット 20faa5c から1回行い、PR の CI（checks の4ジョブと e2e の2ジョブ）の合格を確かめる。
	"""

rollback: "統合核の修正の PR なので、マージのコミットを revert すれば元に戻る（退避は1回の apply の中で作って使うので、形の違いは残らない）。"

exit: "PR の CI（6つのジョブ）が合格し、最終品質ゲートの closure.md が合格のコミットを指し、統括に報告した（マージは統括が行う）。"

gates: {
	checkpoints: {
		"CP-1": {
			last_step: "S-03"
			range:     "20faa5c..S-03 の終わりのコミット"
			reviewers: ["code-reviewer opus / medium（標準の観点）", "code-reviewer opus / medium（仕様の観点）"]
			reason:    "退避の形と戻しの止め方は apply の安全の核で、後の S-04・S-05 がその上に乗るため、先に確かめる"
		}
	}
	final_quality_gate: {
		scope:          "開始のコミット 20faa5c から S-06 の終わりまでの全変更"
		perspectives:   ["requirements-closure（epic-00026 の R-01〜R-05、F-01、F-03）", "safety-regression（既存の検査を弱めていないか。F-02）", "signal-and-cleanup（SIGINT の門、片付け、窓）", "test-adequacy（修正の前に失敗するか、退行を検出するか）", "docs-accuracy（docs/reference.md）", "public-oss-boundary"]
		test_commands:  ["uv sync --locked", "uv run ruff check", "uv run ruff format --check", "uv run pyright", "uv run pytest", "SEM_REFACTOR_E2E=1 uv run pytest tests/e2e -v", "git diff --check 20faa5c"]
		record_paths:   []
		second_opinion: "chatgpt"
		reviewer:       "quality-gate-reviewer opus / high"
	}
	merge:            "agent"
	merge_permission: "本人の言葉『このMVPの作成についてはプルリクエストのマージ許可を統括あなた自身に付与します。ユーザーはプルリクエストを確認しないし、マージ可否の判断もしません。あなた自身で自己診断して進めてください。』（2026-12-04、統括セッションの会話。統括の依頼書）。マージは統括が行う"
}

// record_paths が空なのは、報告（report.md）と仕様が SpecDock のカタログ（別のブランチ、自動の保存）にあり、PR のブランチに記録だけのコミットが要らないため。

execution: {
	sessions: {
		spec: {task: "仕様化、区切りのレビュー、最終品質ゲート、PR（タスク担当）", model: "opus", effort: "high", rationale: "統括（Opus 5.5、run_ba7f3dbc9ec4）が起動。方針 §2 のタスク担当 × strict"}
		impl: {task: "S-01〜S-06 の実装（implement に従う。Orca の worker、provider codex）", model: "gpt-6.2-sol", effort: "medium", rationale: "方針 §2 の実装担当（テストで確かめられる実装）× strict。本人の言葉（2026-12-04、統括の依頼書）:『コーディングについては基本的にGPT-6.2ソルを活用するようにしてください。あなた自身がオーケストレーションし、タスクの担当はオーパス5.5に割り振った上で、コーディングはGPT-6.2ソルにコーディングを依頼するようにしてほしいです。』"}
	}
	reviews: {
		spec: {role: "仕様のレビュー（spec-reviewer。2人目は chatgpt-spec-review-strict、ChatGPT Latest / Extra High）", after: "S-01", model: "opus", effort: "high"}
		code: {role: "区切りのレビュー CP-1（code-reviewer、標準と仕様の2人）", after: "S-03", model: "opus", effort: "medium"}
		gate: {role: "最終品質ゲート（quality-gate-reviewer。2人目は chatgpt-final-quality-gate-strict、ChatGPT Latest / Extra High）", after: "S-06", model: "opus", effort: "high"}
	}
}

// 仕様のレビューは S-01 の前に行う。CUE の reviews.after は手順を指す必要があるので S-01 と書くが、実際の時機は S-01 の前。
// 実装担当は1つのセッション（impl）で S-01〜S-06 を順に行い、S-03 の後（CP-1）と S-05・S-06 の後に止まって HEAD を報告する。
