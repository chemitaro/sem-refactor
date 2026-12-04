package spec

// 設計（Issue）。親の epic-00026 design D-06 を具体化する。CLI の封筒と終了コードは epic-00002 design の D-09 に従い、変えない。

goals: [
	"apply の失敗の経路が、肥大化した退避や作成直後の失敗でも、仕様どおりの誤りを返し、作りかけを残さない",
	"置き換え直前の照合が、退行のテストで守られる",
	"バックエンドの一時領域が、統合核の片付けの下に入る",
	"`--version` と `BACKUP_CORRUPT` の説明が利用者と Skill に届く",
]

current: """
	- `cli.py` の `ArgumentParser` に `--version` がない。`main` は `SystemExit(0)` を終了コード 0 として返す（`--help` の経路）。
	- `apply.py` の `_read_backup(path, expected_hash, root, git_tops)` は `stream.read()` で全部を読む。`BackupFile` は `(path, mode, hash)` で、manifest の項目は `path`、`mode`、`sha256`、`file`。
	- `state.save_plan` は `candidate.mkdir` の後、`apply._backup` と `backend._make_work_directory` は `state.make_state_directory(..., exist_ok=False)` の後に、`state.state_directory_identity`（lstat）で控えを取る。lstat が失敗すると控えが `None` のまま `STATE_DIR_UNWRITABLE` が伝わり、片付けが走らない。
	- `backend.run_backend` は作業ディレクトリを子の cwd にするが、環境は `os.environ` に `SEM_REFACTOR_BACKEND_TIMEOUT_MS` を足しただけで、TS のバックエンドは `os.tmpdir()`（システムの TMPDIR）の下に `sem-refactor-ts-*` を作る。
	- 置き換え直前の `Transaction.verify_temporary_unchanged`（`edit` と `restore_replaced`）を外しても、どのテストも失敗しない。
	"""

target: """
	- `--version` は argparse の version の動作で `sem-refactor <版>` を出す。
	- 退避は大きさを記録し、読み込みは記録した大きさ＋1バイトで打ち切る。
	- 状態ディレクトリの所有するディレクトリは、作成と控えの取得を1つの部品で行い、控えが取れなければ作ったばかりの空のディレクトリを消す。
	- バックエンドの子の `TMPDIR` は作業ディレクトリ。
	- 4件の退行のテストが置き換え直前の照合を守る。
	"""

design: {
	"D-01": {
		title: "`--version`（`cli.py`）"
		text: """
			- 最上位の parser に `parser.add_argument("--version", action="version", version=f"sem-refactor {_package_version()}")` を足す。
			- `_package_version()` は `importlib.metadata.version("sem-refactor")` を返し、`importlib.metadata.PackageNotFoundError` のときは `sem_refactor.__version__` を返す。
			- argparse は版を標準出力に出して `SystemExit(0)` を投げ、今の `main` の `except SystemExit` が 0 を返す。JSON の封筒は出さない（`--help` と同じ）。`command` の判定は変えない。
			- `docs/reference.md` の「## Commands」の冒頭の段落の後に、`sem-refactor --version` が版を1行で出して終了コード 0 で終わる、という文を足す（`### --version` の見出しは作らない。`test_reference_matches_cli_help_and_errors` の見出しとサブコマンドの照合を変えないため）。
			"""
		satisfies: ["R-01"]
	}
	"D-02": {
		title: "`BACKUP_CORRUPT` の説明（README、SKILL.md）"
		text: """
			- README の「## Troubleshooting」の誤りの表（Code / What to do）に、`APPLY_FAILED_PARTIAL` の次の行として `BACKUP_CORRUPT` を足す。内容: 戻しに要る退避が読めないか中身が違い、それ以上書かずに止まった。止まり、`error.details.backup_dir` と `error.details.unrestored` と `git status` を確かめ、`unrestored` のファイルを Git などで手で戻してから、もう一度プレビューする。apply を再試行しない。終了コードの表の 6 の行は「Apply failed and could not fully roll back」のままでよい（`BACKUP_CORRUPT` も 6）。
			- `skills/semantic-refactoring/SKILL.md` の「## Reading errors」の表の `APPLY_FAILED_PARTIAL` の行の次に `BACKUP_CORRUPT` を足す。内容: Stop. 退避が読めず戻しが途中で止まった。`details.backup_dir`、`details.unrestored` を利用者に示し、`git status` を確かめる。apply もプレビューも自分で再試行しない。
			- e2e の印（`<!-- e2e:... -->`）の付いた囲みには触れない。`tests/test_docs.py` に、README の Troubleshooting の節と SKILL.md の「Reading errors」の節に `BACKUP_CORRUPT`、`backup_dir`、`unrestored` があることを確かめるテストを足す。
			"""
		satisfies: ["R-02", "F-02"]
	}
	"D-03": {
		title: "置き換え直前の照合の退行テスト（`tests/test_apply.py`）"
		text: """
			- 注入点は `FileOps.recheck_parent`。edit でも restore_replaced でも、読み直しの検査（`write_verified_temporary` の finally の `verify_temporary_unchanged` を含む）の後、置き換え直前の `verify_temporary_unchanged` の直前に呼ばれる。テストはこれを包み、対象の親の中の一時ファイル（名前は対象の葉からできる一時の名前の規則か、親のディレクトリの一覧と inode で見つける）を同じ inode のまま書き換え、元の `recheck_parent` を呼ぶ。
			- 書き換えは2種類: (m) 同じ大きさで中身を変え、mtime を控えと違う値にする（`os.utime` で ns を進める）。(s) 大きさを変え、`os.utime` で atime・mtime を書き換え前の値（ns）に戻す。
			- 経路は2つ: (e) edit の経路は、最初の edit の置き換えの直前に1回だけ書き換える。(r) restore_replaced の経路は、edit を1つ済ませた後の別の失敗（既存のテストの注入の仕方に合わせる）で戻しに入り、戻しの中の `recheck_parent` の呼び出しのときだけ書き換える。
			- 期待: 書き換えた一時ファイルが対象の名前に置かれない（対象の中身は (e) では元の内容、(r) では書き換えた内容ではない）。誤りのコードと `details` は、変異のない今のコードで実際に出るもの（`outside(path, "changed_during_apply")` に由来し、(e) は誤りの `details.reason`、(r) は `unrestored` の reason に `changed_during_apply` が出る見込み）を、実装担当が確かめて固定する。一時ファイルが残らないことも確かめる。
			- 変異の確かめ（R-03 の2つ目の受け入れ）: 実装担当は、(1) apply.py の edit の置き換え直前の呼び出しを `verify_temporary` に、(2) restore_replaced の同じ呼び出しを `verify_temporary` に、(3) 照合の `st_size` を外す、(4) 照合の `st_mtime_ns` を外す、の4つの変異をそれぞれ一時的に入れて新しいテストを走らせ、どのテストが失敗したかを report.md に書き、変異を戻す。
			"""
		satisfies: ["R-03", "F-01"]
	}
	"D-04": {
		title: "大きさで打ち切る退避の読み込み（`apply.py`）"
		text: """
			- `BackupFile` に `size: int` を足し、`_backup` は `len(content)` を記録する。manifest の各項目に `"size"` を足す（`path`、`mode`、`sha256`、`size`、`file`）。
			- `_read_backup(path, expected_hash, expected_size, root, git_tops)`: `O_RDONLY | O_NOFOLLOW | O_NONBLOCK` で開き、通常のファイルでなければ `not_regular`。`fstat` の大きさで先に止める検査は置かない（読み込みの打ち切りがテストで確かめられるように、大きさの判定は読んだ量だけで行う）。`os.read(fd, n)` を、合計が `expected_size + 1` に達するまで（EOF で止まる）繰り返して読み、合計が `expected_size` と違えば `size_mismatch`、ハッシュが違えば `hash_mismatch`。`OSError` と `SemRefactorError` は今と同じく `unreadable`。誤りは今と同じ `BACKUP_CORRUPT`（`details` は `backup`、`reason`）。
			- 呼び出し側（`Transaction.read_backup`）は `backup.size` を渡す。戻しの前の全退避の読み込み（`rollback`）は今のまま `read_backup` を使うので、肥大化した退避は `corrupt` に入り、`_rollback_backup_error` が `backup_dir`、`corrupt`、`unrestored` を返す。
			- `docs/reference.md` の状態ディレクトリの節の manifest の説明に `size`（バイト数）を足す。
			- テスト: 退避のファイルを記録より大きく（例 記録＋1 MiB）書き足した後に戻しを起こし、`BACKUP_CORRUPT`、終了コード 6、`details` の3項目、対象が戻されていないこと（apply の後の内容のまま）を確かめる。`apply` のモジュールの `os.read` を包んで、退避のファイルの fd への要求の合計が `expected_size + 1` 以下であることを確かめる。退避が小さくなった場合（`size_mismatch`）も1件確かめる。
			- 既存のテストの更新（この2件だけを、意味を弱めずに直してよい）: `test_rollback_backup_manifest_maps_original_paths_to_numbered_files` の期待の manifest の項目に `size` を足す（完全一致の比較は保つ）。大文字小文字の退避のテストの `apply._read_backup` の差し替え（`read_folded`）を新しい引数に合わせる（確かめる内容は変えない）。
			"""
		satisfies: ["R-04", "F-02"]
	}
	"D-05": {
		title: "作成と控えを1つにする部品（`state.py`）"
		text: """
			- `state.make_owned_state_directory(path, root, git_tops) -> tuple[int, int]` を足す。モジュールの `make_state_directory(path, root, git_tops, exist_ok=False)` を呼び（境界の検査、`mkdir(mode=0o700)`、`FileExistsError` はそのまま伝え、ほかの `OSError` は `state_unwritable` という今の動きのまま。呼び出しはモジュールの名前を通すので、既存の iss-00027 T-13 のテストの `state.make_state_directory` と `Path.mkdir` の差し替えは、今と同じ時点で SIGINT を起こす）、続けて `state_directory_identity(path)` を呼ぶ。控えの取得が `SemRefactorError` で失敗したら、`suppress(OSError)` の中で `os.rmdir(path)`（空のディレクトリだけが消える）をしてから、元の誤りを伝える。
			- 呼び出し側は、今 `mkdir` と `state_directory_identity` を `defer_interrupt()` の中で続けて呼ぶ3か所（`state.save_plan` の計画のディレクトリ、`apply._backup` の試み、`backend._make_work_directory` と `run_backend` の作業ディレクトリ）を、この部品の1回の呼び出しに置き換え、`defer_interrupt()` の範囲は保つ。`backend._make_work_directory` は控えも返す（`tuple[Path, tuple[int, int]]`）。片付けの条件（控えがあるときだけ、照合してから消す）は変えない。`save_plan` は今 `candidate.mkdir(mode=0o700, exist_ok=False)` を直接呼ぶが、部品の中の `make_state_directory` も `Path.mkdir` を呼ぶので、`tests/test_preview.py` の `Path.mkdir` の差し替えの注入はそのまま効く。既存の T-13 のテストは書き換えずに通す（通らなければ止まってタスク担当に問う）。
			- テスト: `state.state_directory_identity` を、作ったばかりのディレクトリ（計画、退避の試み、作業ディレクトリ）に対してだけ `state_unwritable` を投げるものに差し替え、3か所それぞれで `STATE_DIR_UNWRITABLE`、終了コード 4、親に新しいディレクトリがないこと、対象が変わらないことを確かめる。
			"""
		satisfies: ["R-05", "F-01"]
	}
	"D-06": {
		title: "バックエンドの TMPDIR（`backend.py`）"
		text: """
			- `run_backend` の `subprocess.Popen` の `env` に `"TMPDIR": str(work_dir)` を足す（`TMP`・`TEMP` は変えない。Node の `os.tmpdir()` と Python の `tempfile` は POSIX で `TMPDIR` を先に見る）。作業ディレクトリは `state.check_state_dir` で対象と Git の木の外と確かめてあり、TS の `assertTempOutside` もそのまま通る。
			- TS のバックエンドの `sem-refactor-ts-*` は作業ディレクトリの下にでき、`run_backend` の `finally` の `remove_owned_state_directory` が、締め切りで群れを SIGKILL した後も消す。CLI そのものが SIGKILL されたときは、作業ディレクトリが状態ディレクトリの `tmp/` に残りうる（requirement の excludes）が、システムの TMPDIR には何もできない。ほかの実行の作業ディレクトリは名前が違い、控えも違うので消さない。
			- `docs/reference.md` の状態ディレクトリの節に、バックエンドは実行ごとに `tmp/<timestamp>-<suffix>/` を作業ディレクトリと一時領域（`TMPDIR`）にし、実行の終わりに消す、という文を足す。
			- テスト: (1) `tests/fake_backend.py` に、`TMPDIR` が cwd の実パスと等しいかの真偽だけを返す mode を足し（値は出力しない）、`run_backend` で真になることを確かめる。(2) `tests/test_typescript_timeout.py` の応答しない偽の tsserver を使い、テストの TMPDIR（一時ディレクトリ）を許可した環境で渡して CLI を小さい `--timeout` で実行し、`BACKEND_TIMEOUT` の後に TMPDIR にも状態ディレクトリの `tmp/` にも何もないことを確かめる。(3) 同じ準備で CLI を `subprocess.Popen` で起動し、状態ディレクトリの `tmp/*/sem-refactor-ts-*` が現れるまで待って（上限つき）CLI の pid だけに SIGKILL を送り、テストの TMPDIR に `sem-refactor-ts-*` がないことを確かめ、後でバックエンドの群れ（作業ディレクトリを cwd に持つ node の pid、または群れの id）を止めて片付ける。(4) 状態ディレクトリの `tmp/` に前もって別の名前のディレクトリを置き、1回の実行の後も残ることを確かめる。
			"""
		satisfies: ["R-06", "F-01"]
	}
}

compatibility: "CLI の JSON の形、終了コード、誤りのコードは変えない。manifest の `size` と `details.reason` の `size_mismatch` は足すだけで、退避は1回の apply の中で作って読むので、古い退避を読む必要はない（epic-00026 design の compatibility）。`--version` は今 `INVALID_ARGUMENT` になる入力に意味を与えるだけ。"

risks: [
	"子の TMPDIR を変えると、tsserver や Rope が一時ファイルを作業ディレクトリに置く: 作業ディレクトリは実行ごとに消え、状態ディレクトリは対象の外と確かめてあるので、対象を汚さない。既存の TS と Python の結合テストをすべて通して確かめる",
	"D-03 の注入が今のコードの呼び出しの順に依る: 注入点（`recheck_parent`）が置き換え直前の照合の直前にあることを、変異の確かめ（D-03）で裏づける",
	"`os.rmdir` の窓: 控えの取得の失敗から rmdir の間に、同じ名前へ別の空のディレクトリが置かれると、それを消しうる。空のディレクトリだけで中身は失われず、iss-00027 の FQG-SEC-07 の残りと同じ程度の窓",
]
