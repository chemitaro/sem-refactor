package spec

// 設計（Issue）。epic-00026 の D-01（統合核の補強）を具体化する。既存の設計（epic-00002〜epic-00005）の契約（封筒、終了コード D-09、誤りのコードの意味）は変えない。

goals: [
	"既にある安全の保証（ハッシュ、ctime/mtime、境界、ロック、日誌による戻し）を弱めずに、残りの穴を塞ぐ",
	"どの修正にも、修正の前に失敗する（または退行を検出する）テストの継ぎ目を設計で決めておく",
	"公開の形の変化は、新しい誤りのコード BACKUP_CORRUPT と退避の置き方（manifest.json）だけにする",
]

current: """
	- `preview.render_diff` はパスをそのまま `a/<path>` と書き、改行などを含むパスで diff.patch の見出しが崩れる。
	- `leftover.find_leftovers` はパターンを部分文字列で照らし、`foo` → `foo_bar` で誤った警告が出る。
	- `apply._backup` は退避を `files/<対象のパス>` に置くので、大文字小文字を区別しない状態ディレクトリで衝突する。`read_backup` は `Path.read_bytes()` でシンボリックリンクを辿り、中身を確かめない。
	- `Transaction.edit` と `restore_replaced` は、一時ファイルの inode が自分のものかだけを確かめ、中身は確かめずに置き換える。
	- SIGINT は個々の書き込みの間だけ `pthread_sigmask` で保留し、戻しの途中の SIGINT は戻しを中断して `APPLY_FAILED_PARTIAL` になる。
	- `state.save_plan` の計画のディレクトリ、`apply._backup` の退避のディレクトリ、`backend.run_backend` の作業ディレクトリは、作ってから片付けの `try` に入るまでの間の中断と、退避の途中の失敗で残る。
	"""

target: "R-01〜R-05 と F-01〜F-04 を満たし、既存のテストを消さず緩めずに全部通す。"

design: {
	"D-01": {
		title: "差分の見出しの引用（preview.py）"
		text: """
			- `preview.py` に純粋な関数 `git_quote(name: str) -> str` を置く。`name.encode("utf-8")` のバイト列に、0x00〜0x1F、`"`（0x22）、`\\`（0x5C）、0x7F、0x80〜0xFF のどれかがあれば、
			  `"` で囲み、0x07→`\\a`、0x08→`\\b`、0x09→`\\t`、0x0A→`\\n`、0x0B→`\\v`、0x0C→`\\f`、0x0D→`\\r`、`"`→`\\"`、`\\`→`\\\\`、ほかの該当のバイトは3桁の8進数（`\\ooo`）にした文字列を返す。なければ `name` をそのまま返す（Git の `quote_c_style` と `core.quotePath=true`）。
			- 見出しの名前は、接頭辞を含めて引用する: `diff --git <q(a/before)> <q(b/after)>`、`--- <q(a/before)>`（作成は `/dev/null`）、`+++ <q(b/after)>`（削除は `/dev/null`）、`rename from <q(before)>`、`rename to <q(after)>`、`Binary files <q(a/before)> and <q(b/after)> differ`。
			- `---`・`+++` の行は、書いた名前（引用したものを含む）に空白があれば、Git と同じく行末に TAB を付けてから改行する。
			- 引用の要らないパスだけの差分は、今のバイト列と同じ（既存の `test_render_diff_mixed_changes` の期待はそのまま）。
			- 継ぎ目: `git_quote` は単体で呼べる。`render_diff` は今どおり `ChangePlan` と前の内容から bytes を返す。
			"""
		satisfies: ["R-01"]
	}
	"D-02": {
		title: "残りの参照の名前の境界（leftover.py）"
		text: """
			- パターンごとに照合の関数を1回作る。`/` を含むパターンは `pattern in line`（今のまま）。
			- `/` を含まないパターンは、正規表現 `(?<![A-Za-z0-9_$])` + `re.escape(pattern)` + `(?![A-Za-z0-9_$])` を使う。ただし前の否定先読みはパターンの最初の文字が `[A-Za-z0-9_$]` のときだけ、後ろの否定先読みは最後の文字がそうのときだけ付ける（`-x` のような記号で始まるパターンは、記号の側を部分一致のままにする）。
			- 1行の中で同じパターンが何度一致しても、警告は今どおり1つ。警告の形（`code`、`message`、`path`、`line`、`text`、`pattern`）は変えない。
			- 継ぎ目: 偽のバックエンド（tests の `install_fake`）が返す `leftover_patterns` と編集の内容で、プレビューの要約の `warnings` を観測する。
			"""
		satisfies: ["R-05"]
	}
	"D-03": {
		title: "退避の置き方と読み戻しの検証、BACKUP_CORRUPT（apply.py、errors.py、docs）"
		text: """
			- 退避のディレクトリは今どおり `plans/<plan_id>/backup/<UTC の時刻>-<8桁の16進>/`。その下の `files/<n>` に、計画の前のパス（`plan.pre_paths` の順）の n 番目（0 から、10進）の内容を置く。`files/` の下にサブディレクトリを作らない。
			- 退避のファイルは `apply._write_backup(ops, path, content)` が `os.open(path, O_WRONLY|O_CREAT|O_EXCL|O_NOFOLLOW, 0o600)` で作り、`os.write` の繰り返しで全部を書き切る。`FileOps` のメソッド（`write_all` など）は使わない（`FileOps` の呼び出しの回数を数える既存のテストと T-09・T-11 が、対象への書き込みだけを数えるため）。作成と書き込みの `OSError` は今どおり `_write_backup` の中で `STATE_DIR_UNWRITABLE` にする。
			- `manifest.json` は `{"files": [{"path": <対象のパス>, "mode": <権限>, "sha256": <"sha256:" + 16進>, "file": "files/<n>"}, ...]}`（前のパスの順）。`sha256` は計画の `base_hashes` と同じ値。
			- `BackupFile` に `hash` を足す。退避の読み込みは `apply._read_backup(path, expected_hash, root, git_tops) -> bytes` に集める: `state.check_state_dir` の後、`os.open(path, O_RDONLY|O_NOFOLLOW|O_NONBLOCK)`、`fstat` で通常のファイルを確かめ、全部を読み、`hash_bytes` を `expected_hash` と照らす。
			  開けない（`OSError`）、通常のファイルでない、ハッシュが違う、のどれでも `SemRefactorError("BACKUP_CORRUPT", ..., details={"path": <対象のパス>, "backup": <退避のファイルの絶対パス>, "reason": "unreadable"|"not_regular"|"hash_mismatch"})`。
			  `Transaction.read_backup(path)` はこれを呼ぶ。
			- `errors.ERROR_EXIT_CODES` に `"BACKUP_CORRUPT": 6`（戻しの失敗 `APPLY_FAILED_PARTIAL` と同じ）を足す。
			- `Transaction.rollback(exc)`:
			  1. 日誌のうち退避を使う項目（`replaced` と `unlinked` は `entry.path`、`removed_tmp` は `entry.related` の移動元）の退避を、項目の順に重複なく `_read_backup` で先に確かめる。確かめで起きた `SemRefactorError` と `OSError` は、どれもその退避を使えないとみなす。
			  2. 使えない退避が1つでもあれば、日誌の項目を1つも戻さず（対象に何も書かず、一時ファイルも消さず）、`BACKUP_CORRUPT` を返す。`details` は `cause`（今と同じ形）、`backup_dir`、`corrupt`（使えない退避の対象のパスの一覧）、`unrestored`（日誌の全項目を新しい順に、退避が使えない項目は `reason: "backup_corrupt"`、ほかは `reason: "rollback_stopped"`）。
			  3. 先の確かめに通れば、今どおり新しい順に戻す。戻しの途中で `BACKUP_CORRUPT` が起きたら（確かめの後に変わった）、その項目を `backup_corrupt`、残りの項目を `rollback_stopped` として `unrestored` に足し、そこで戻しを止めて `BACKUP_CORRUPT` を返す。
			  4. 返す誤りの優先: `BACKUP_CORRUPT` ＞ `APPLY_FAILED_PARTIAL` ＞ 今どおりの素通し（`PLAN_STALE` など）＞ `APPLY_FAILED_ROLLED_BACK`。
			- apply の前向きの経路（`move` が編集のない移動元の内容を退避から読む）で退避が壊れていたときは、その移動の書き込みの前に `BACKUP_CORRUPT` が起き、戻しに要る退避ではないので普通に戻り、`APPLY_FAILED_ROLLED_BACK`（`cause.code` が `BACKUP_CORRUPT`）になる。
			- `docs/reference.md`: 誤りの表に `BACKUP_CORRUPT`（6、戻しに要る退避が読めない・ハッシュが違うので、戻しを止めて何も書かなかった。`error.details` の `backup_dir`・`unrestored` と Git の状態を確かめる）を足す。状態ディレクトリの節に、退避の場所（`plans/<plan_id>/backup/…/`）と `manifest.json` の鍵（`path`、`mode`、`sha256`、`file`）を書く。
			- 既存のテストの書き換えはこの2種類だけ（F-02）: `backup_dir / "files/<パス>"` を読む3つの確かめ（`test_rollback_leaves_changes_made_after_apply_writes` の2つと `test_rollback_continues_after_its_own_filesystem_failure` の1つ）を、`manifest.json` でパスから `file` を引いて読む形にする（確かめる内容は同じ）。`tests/test_errors.py::test_error_table` の期待の表に `"BACKUP_CORRUPT": 6` を足す（足すだけ）。
			- 継ぎ目: `_write_backup` と `_read_backup` は apply.py の関数で、テストは両方を包む偽物（退避の最後の名前を小文字に畳む）で、大文字小文字を区別しない状態ディレクトリを模す。退避の改ざんは、`state.mark_applied` を失敗させる注入の中で `manifest.json` から引いた退避のファイルを書き換えて起こす。
			"""
		satisfies: ["R-03", "F-01", "F-02"]
	}
	"D-04": {
		title: "一時ファイルの内容の確認と O_NOFOLLOW の回帰テスト（apply.py）"
		text: """
			- 一時ファイルへの書き込みは `Transaction.write_verified_temporary(parent_fd, temporary, fd, path, content, mode) -> os.stat_result` に集める（最終品質ゲート attempt 01 の FQG-SEC-01・FQG-DATA-02 による直し）:
			  (1) `write_all` と `fsync`。(2) `os.fstat(fd)` を控える（控え）。(3) `ops.is_open_file(parent_fd, temporary, fd)` でなければ今の `verify_temporary` と同じく `outside(path, "changed_during_apply")`（日誌の一時ファイルの項目は外す）。
			  (4) まだ権限が `0o600` のうちに、`ops.read_file(parent_fd, temporary, <一時ファイルの相対パス>)`（`O_NOFOLLOW`）で読み直し、`hash_bytes` が書いた内容と違えば `outside(path, "changed_during_apply")`（自分の inode なので日誌に残し、戻しが消す）。
			  (5) 読んだ後に、`lstat` した一時ファイルが (3) と同じ inode で、`st_size` と `st_mtime_ns` が控えと同じことを確かめ、違えば (4) と同じ誤り。(6) `fchmod(mode)`（`mode` が `None` でなければ）。控えを返す。
			- 置き換えの直前の確かめは、今と同じく軽いものだけにする（読み直しで置き換えまでの窓を広げない）: `Transaction.verify_temporary_unchanged(parent_fd, temporary, fd, path, snapshot)` は、`is_open_file` に加えて `lstat` の `st_size` と `st_mtime_ns` が控えと同じことを確かめ、違えば `outside(path, "changed_during_apply")`。
			- `edit` の順: `write_verified_temporary`（`defer_interrupt` の外）→ 今どおりの対象のハッシュの確かめ（`self.verify`）→ `defer_interrupt` の中で `recheck_parent` → `verify_temporary_unchanged` → `replace`。`move_case_only` は内容を書かない改名なので今のまま。
			- 戻しの `restore_replaced` の順: `require_written_file` → 退避を読む → 一時ファイルを確保 → `write_verified_temporary`（`written_hash` は退避の `hash`、`mode` は退避の `mode`）→ `require_written_file` → `recheck_parent` → `verify_temporary_unchanged` → `replace`。失敗は今の `except` が自分の一時ファイルを消し、その項目は `unrestored`（`reason: changed_during_apply`）。
			- 残る限界: `st_mtime_ns` の粒度が粗いファイルシステムで、読み直しの間に同じ大きさで書き換えられると、(5) で気づけないことがある（同じ利用者の競合で、epic の constraints が対象外とする範囲）。
			- `O_NOFOLLOW` の経路は今のまま（`FileOps.read_file`、`open_parent` の `DIRECTORY_FLAGS`、`open_exclusive`、`state.load_plan`）に、D-03 の `_read_backup` と `_write_backup` を足す。回帰テストは、同じ内容のファイルへのシンボリックリンクに葉を差し替えて、ハッシュでは気づけず `O_NOFOLLOW` だけが拒む状況を作る:
			  対象の前のパス（`state.validate_plan` の後に差し替え → `PATH_IS_SYMLINK`、終了コード 3）、退避のファイル（戻しの前に差し替え → `BACKUP_CORRUPT`）、計画の `plan.json`（同じ内容の写しへのリンク → `BACKEND_PROTOCOL_ERROR`、終了コード 4）、
			  途中のディレクトリ（`fileops` が使う `checked_parent` を包み、境界の確認の直後に同じ内容の外のディレクトリへのリンクに差し替え → `PATH_OUTSIDE_ROOT`、`reason: changed_during_apply`）。どれも対象と外のディレクトリに何も書かれないことを確かめる。
			- 継ぎ目: `FileOps.write_all` を包んで、書いた後に同じ一時ファイルを名前で `r+b` に開いて別の内容を書き込む（inode は同じ）。読み直しの途中の変化は、`FileOps.read_file` を包み、一時ファイルを読んだ直後に、別の大きさの内容を書き込む・親のディレクトリを外へ移す、で起こす。
			"""
		satisfies: ["R-04", "F-03", "F-02"]
	}
	"D-05": {
		title: "SIGINT の門（fileops.py、apply.py）"
		text: """
			- `fileops.interrupt_gate()` を足す。メインスレッドで、今の SIGINT の扱いが `None` でも `SIG_IGN` でもなければ、SIGINT を記録だけする扱いに替え、出るときに元に戻す（`backend._defer_sigint` と同じ判定）。替えられない（`ValueError`）か替えないときは、記録をしない門（`checkpoint` は何もしない）を返し、今の動作のまま。
			  門の `checkpoint()` は、記録があれば消して `KeyboardInterrupt` を起こす。門を出るときに残った記録は捨てる（送り直さない）。`defer_interrupt`（`pthread_sigmask`）は今のまま使う。
			- `apply_plan` は、`state.validate_plan` の後、`_backup` の前に門に入り、戻しが終わるまで門の中にいる。`_backup` は各ファイルの退避の前と `manifest.json` の前に、`Transaction.run` は始めと、各編集・移動・作成・削除と空のディレクトリの片付けの前に、`apply_plan` は `state.mark_applied` の前に `checkpoint()` を呼ぶ。戻し（`rollback`）は `checkpoint()` を呼ばない。
			- その結果: 書き込みの途中の SIGINT は、その書き込みを日誌に記録した後の区切りで `KeyboardInterrupt` になり、今どおり戻されて `APPLY_FAILED_ROLLED_BACK`（5、`cause.code` は `KeyboardInterrupt`）。戻しの途中の SIGINT は戻しを止めず、結果は戻しが決める（F-04）。退避の途中の SIGINT は `_backup` の区切りで `KeyboardInterrupt` になり、D-06 の片付けの後、今どおり CLI が `INTERNAL_ERROR`（1）にする。`mark_applied` が済んだ後の SIGINT は捨て、成功を返す（今と同じ）。
			- 継ぎ目: テストは `FileOps` の操作や `state` の関数を包み、その中で `signal.raise_signal(signal.SIGINT)` を呼ぶ（同じプロセスの中で決まった時点に送る。時刻に頼らない）。
			"""
		satisfies: ["R-02", "F-04"]
	}
	"D-06": {
		title: "状態ディレクトリの作りかけを残さない（state.py、apply.py、backend.py）"
		text: """
			- `state.save_plan`: 計画のディレクトリを作る繰り返しを、片付けの `try`（今の `except BaseException`）の中に入れ、ディレクトリの作成と変数への代入を `defer_interrupt()` の中で行う。片付けは、作ったときだけ、`state.check_state_dir` の後にその計画のディレクトリを `shutil.rmtree` で消す（中の `.plan-*` の一時ファイルも含む。最終品質ゲート attempt 01 の FQG-REC-03 による直し）。
			- `state._write_state_file`（`save_plan` と `mark_applied` が使う）: 一時ファイルを `tempfile.mkstemp(dir=..., prefix=".plan-")` で作り、作成と変数への代入を `defer_interrupt()` の中で行い、その後の書き込みと `os.replace` は今の `try`・`finally`（失敗したら一時ファイルを消す）の中で行う（FQG-REC-03）。
			- `apply._backup`: 退避のディレクトリ（`<時刻>-<16進>`）の作成と代入を `defer_interrupt()` の中で行い、その後の全体を `try` で包む。失敗（`BaseException`）のときは、`state.check_state_dir` の後に `shutil.rmtree` でその退避のディレクトリを消し、`backup/` が空なら `rmdir` し（`OSError` は無視）、元の例外をそのまま上げる。成功した退避は今どおり残す（`details.backup_dir` が指す）。
			- `backend.run_backend`（統括の回答 msg_58f80f5e68e6 で範囲に含めた部分だけ）: `work_dir` を `None` で始め、`try` の中で `defer_interrupt()` の中で `_make_work_directory` を呼んで代入し、`finally` の片付けは `work_dir` が `None` でないときだけ行う。`_make_work_directory` と run_backend のほかの行（時間制限、環境、HINTS）は変えない。
			- `plans/`、`tmp/` の入れ物そのものは、ほかの実行と共有するので消さない。
			- 継ぎ目: `pathlib.Path.mkdir`（計画のディレクトリ）と `state.make_state_directory`（退避と作業のディレクトリ）を包み、作った直後に `signal.raise_signal(signal.SIGINT)` を呼ぶ、または `apply._write_backup` の2回目を、`state.state_unwritable(path, OSError(errno.EIO, ...))` を上げる偽物に替える（`_write_backup` が書き込みの失敗で上げる誤りと同じ）。その後の `plans/`、`plans/<plan_id>/backup/`、`tmp/` の中身を観測する。
			"""
		satisfies: ["R-02"]
	}
	"D-07": {
		title: "テストの置き場所と子プロセスの環境"
		text: """
			- R-01 は `tests/test_preview.py`、R-05 は `tests/test_leftover.py`、R-02〜R-04 と F-01〜F-04 は `tests/test_apply.py`（save_plan の片付けは `tests/test_preview.py`、作業ディレクトリは `tests/test_backend.py`）に足す。
			- テストが `git` を子プロセスで起動するときは、許可した変数だけの環境（`PATH`、一時の `HOME`、`GIT_CONFIG_NOSYSTEM=1`、`GIT_CONFIG_GLOBAL=/dev/null`、`LC_ALL=C`）を渡し、失敗の表示に環境の値を出さない（`subprocess.run(..., env=...)`、`check=True` の誤りの文に env を含めない）。
			- 状態ディレクトリは conftest の `SEM_REFACTOR_STATE_DIR`（`tmp_path/state`）を使う。
			- 大文字小文字を区別する対象が要るテスト（R-03 の `A.py` と `a.py`）は、対象が区別しないファイルシステム（macOS の既定）では skip し、CI の Linux で走る。区別によらない確かめ（退避の名前が `files/<n>` で、`manifest.json` の形が D-03 どおり）は、どちらでも走る。
			"""
		satisfies: ["R-01", "R-02", "R-03", "R-04", "R-05", "F-02"]
	}
}

compatibility: """
	封筒の形と終了コードの表は変えない。誤りのコード `BACKUP_CORRUPT`（6）を足す。退避の置き方は `files/<パス>` から `files/<n>` と `manifest.json` の対応に変わる（退避は1回の apply の中で作って使うので、古い退避を読む必要はない）。
	diff.patch は、引用の要るパスと空白を含むパスの見出しだけが変わる。
	"""

risks: [
	"退避の形の変更が戻しを壊す: 既存の戻しのテストを全部通し、新しい退避のテスト（衝突、改ざん、リンク）を足す",
	"SIGINT の門で、書き込みの途中の Ctrl-C が効くまでの遅れ: 区切りは1ファイルの操作ごとなので、遅れは1ファイルの書き込みの間だけ",
	"backend.py は iss-00029 と並行で触る: 作業ディレクトリの数行だけを変え、衝突は PR の前に origin/main を merge して解く",
]
