package spec

// 設計（Issue）。契約の正本は epic-00002 の design.cue（D-01 CLI、D-02 ChangePlan、D-03 バックエンド呼び出し、D-05 保存と要約、D-07 doctor、D-08 残りの検出、D-09 誤りの表）。
// ここには、それを Python のモジュールに割り付けた構成と、契約が書いていない細部の決め（意味を変えない解釈）だけを書く。

goals: [
	"バックエンドの起動・要求・応答の検証・誤りの写しを1つのモジュール（`backend.py`）に置き、プレビューと doctor が同じ部品を使う",
	"テストが起動の登録を偽のバックエンドに差し替えるだけで、CLI から子プロセス、保存、要約、diff、残りの警告、apply までを確かめられる",
	"保存と前検証のファイルの読み取りを、apply の書き込みと同じ「境界を確かめた親の記述子」の歩みにそろえる（E1）",
]

current: """
	main（370dad9）: `cli.py` は `apply` だけ。`state.save_plan` は `validate_plan`（`fsrules.sha256_of_file` で道筋の文字列から葉だけ `O_NOFOLLOW` で開いてハッシュ）を通して `plan.json`（`summary` は4つの件数）を書く。
	`state.load_plan` は `path.read_text()` で `plan.json` を開く。`fileops.FileOps` は `--root` の記述子から実パスの成分を `O_NOFOLLOW` で1段ずつ開く `open_parent` と `read_file` を持つ。
	"""

target: """
	```text
	src/sem_refactor/
	  backend.py     起動の登録 LAUNCHERS、要求の組み立て、子プロセスの実行と時間切れ、応答の検証、誤りの写し（D-01、D-02）
	  language.py    引数のパスの正規化、言語の振り分け（D-03）
	  listing.py     対象のファイルの一覧（Git の ls-files か、既知の除外を除いた歩み）と、境界を確かめた読み取り（D-03、D-06）
	  preview.py     プレビューの流れ、diff.patch の生成、要約（D-04、D-05）
	  leftover.py    旧パス・旧名の残りの検出（D-06）
	  doctor.py      doctor の枠組み（D-07）
	  cli.py         サブコマンド move-file、move-symbol、rename-symbol、doctor を足す（D-08）
	  state.py       save_plan に要約と diff の追加の引数、validate_plan の読み取りを記述子に（E1）、load_plan の開き方（E4）（D-04、D-09）
	tests/
	  fake_backend.py  偽のバックエンド（パッケージには入れない）
	```
	"""

design: {
	"D-01": {
		title: "起動の登録と子プロセスの実行（backend.py）"
		text: """
			- `LAUNCHERS: dict[str, Callable[[], list[str]]]`（モジュールの変数）。言語の名前から、起動のコマンドの配列を返す関数への対応。並びは `python`、`typescript`（doctor の順）。
			  - python: `importlib.util.find_spec("sem_refactor.backends.python")` が None（まだない）なら `BACKEND_START_FAILED`（`details.reason: "not_installed"`）。あれば `[sys.executable, "-I", "-B", "-m", "sem_refactor.backends.python"]`（epic D-03）。
			  - typescript: `shutil.which("node")` が None なら `BACKEND_START_FAILED`（`reason: "node_not_found"`）。パッケージの中の `backends/typescript/backend.mjs` がなければ `BACKEND_START_FAILED`（`reason: "not_installed"`）。あれば `[<node>, <backend.mjs の絶対パス>]`。
			  - テストは `monkeypatch.setitem(backend.LAUNCHERS, "python", lambda: [sys.executable, "-I", "-B", <tests/fake_backend.py の絶対パス>, <台本のファイル>])` のように差し替える（requirement の decisions。外から変える入口は作らない）。
			- `run_backend(*, language, operation, root_real, args, options, state_dir, root_checks, timeout) -> BackendReply`:
			  1. 作業ディレクトリ: 状態ディレクトリとその `tmp/` を `state.make_state_directory` で作り（F-06 の検査を含む）、その下に `<UTC の YYYYMMDDTHHMMSSZ>-<8桁の16進>` を `mkdir(mode=0o700, exist_ok=False)` で作る（作る直前に `check_state_dir`）。作れなければ `STATE_DIR_UNWRITABLE`。
			  2. 起動のコマンド = `LAUNCHERS[language]()`。要求 = `{"protocol": "sem-refactor.backend/v1", "operation", "root": str(root_real), "args", "options", "started_at_ns": time.time_ns()}`（`started_at_ns` は `Popen` の直前に取る）。
			  3. `subprocess.Popen(cmd, stdin=PIPE, stdout=PIPE, stderr=PIPE, cwd=<作業ディレクトリ>, start_new_session=True)`（環境変数は引き継ぐ）。`OSError`（`FileNotFoundError`、`PermissionError` など）は `BACKEND_START_FAILED`（`details.reason: "exec_failed"`、`errno`）。
			  4. `communicate(input=<要求の JSON の UTF-8>, timeout=timeout)`。`TimeoutExpired` なら `os.killpg(proc.pid, SIGKILL)`（`ProcessLookupError` は無視）、`communicate()` で残りを集めて `BACKEND_TIMEOUT`（`details.timeout`）。
			     正常に終わった後も、同じグループに残る子孫を `os.killpg(..., SIGKILL)` で止める（`ProcessLookupError`・`PermissionError` は無視）。標準入力への書き込みの `BrokenPipeError` は無視し、応答の検証に進む。
			  5. 作業ディレクトリを `shutil.rmtree` で消す（成功・失敗とも。`OSError` は無視。`rmtree` はシンボリックリンクをたどらない）。
			  6. 標準エラーは UTF-8（`errors="replace"`）で読み、末尾 4000 文字を `stderr_tail` にする。バックエンドに起因する誤り（D-02 の写しを含む）は、どれも `details.backend = {"language", "stderr_tail", "returncode"}` を持つ（`returncode` は時間切れで null）。
			- 戻り値 `BackendReply(request: dict, response: dict)`。`request` はプレビューが `save_plan` に渡し、`plan.json` の `request` になる。
			"""
		satisfies: ["R-01", "F-01", "F-03"]
	}
	"D-02": {
		title: "要求の options と応答の検証・誤りの写し（backend.py）"
		text: """
			要求の `options`（epic D-01・D-03 の「言語固有の引数をそのまま options に入れる」の具体化。バックエンドの Epic はこの鍵を読む）:
			- python: `--source-root`（複数可）→ `source_roots: [str]`（指定の順）、`--python-venv` → `python_venv: str`。
			- typescript: `--tsconfig`（複数可）→ `tsconfigs: [str]`。
			- 指定されたものだけを入れる（なければ `options` は `{}`）。値は CLI に渡された文字列のまま（統合核はパスとして解釈しない）。
			- 決まった言語に合わない引数があれば `INVALID_ARGUMENT`（`details.option`、`details.language`）。doctor で `--language` がないときは、各言語に自分の引数だけを渡す（合わない引数は誤りにしない）。

			応答の検証（標準出力のバイト列から）:
			1. UTF-8 で読めない、`json.loads` できない（前後の空白は許す。2つ目の JSON や余分な文字は誤り）、オブジェクトでない → `BACKEND_PROTOCOL_ERROR`（`details.field`）。標準出力が空なら `details.field: "stdout"`。
			2. `protocol` が `"sem-refactor.backend/v1"`、`ok` が真偽値。`ok: true` の鍵はちょうど `{protocol, ok, plan}`（doctor は `{protocol, ok, checks}`）、`ok: false` はちょうど `{protocol, ok, error}`。違えば `BACKEND_PROTOCOL_ERROR`。
			3. `ok: true` で終了の状態（`returncode`）が0でなければ `BACKEND_PROTOCOL_ERROR`（`details.field: "returncode"`）。`ok: false` は終了の状態を問わない（誤りの応答の後に0以外で終わってよい）。
			4. `ok: false` の `error` はオブジェクトで、`code` と `message` は文字列、`details` はオブジェクト（なければ `{}`）、ほかの鍵は誤り。`code` が epic D-09 のバックエンドの行
			   （`SYMBOL_NOT_FOUND`、`SYMBOL_AMBIGUOUS`、`DESTINATION_EXISTS`、`NAME_CONFLICT`、`UNSUPPORTED_SYNTAX`、`UNSUPPORTED_TARGET`、`INVALID_REQUEST`、`UNSUPPORTED_ENGINE`、`ENGINE_ERROR`、`BACKEND_RACE`）になければ `BACKEND_PROTOCOL_ERROR`（`details.backend_code`）。
			   あれば `SemRefactorError(code, message, details={**error.details, "backend": {...}})` を投げる（`backend` の鍵は統合核のもので上書きする）。終了コードは誤りの表から決まる。
			- 1〜4のどれかで止まったときは、プランを保存しない（保存はプレビューが、応答の検証に通った後に行う）。
			- `plan` の形と条件は、プレビュー（D-04）が `save_plan` に渡して確かめる（形の誤り・条件1は `BACKEND_PROTOCOL_ERROR`、ハッシュの違いは `BACKEND_RACE`、条件2〜4は `PLAN_CONFLICT`。iss-00006 のとおり）。`save_plan` が投げたバックエンド起因の code（`BACKEND_PROTOCOL_ERROR`、`BACKEND_RACE`）にも `details.backend` を足す。
			- doctor の `checks` はリストで、各要素はちょうど `{id: str, status: "ok"|"warning"|"error", message: str}` に任意の `hint: str|null`。違えば `BACKEND_PROTOCOL_ERROR`。
			"""
		satisfies: ["R-01", "F-01"]
	}
	"D-03": {
		title: "引数のパスの正規化と言語の振り分け（language.py、listing.py）"
		text: """
			引数のパスの正規化 `normalize_arg_path(root_real, value) -> str`（move-file の `--from`・`--to`、move-symbol の `--from`・`--to`、rename-symbol の `--file`）:
			- 空、NUL を含む、`\\` を含むものは `PATH_OUTSIDE_ROOT`（`reason: "not_normalized"`）。
			- 絶対パスは、親ディレクトリの `os.path.realpath` に葉の名前を足し、`fsrules.relative_within(…, root_real)` で `--root` からの相対にする。外なら `PATH_OUTSIDE_ROOT`（`reason: "outside_root"`）。
			- 相対パスは、成分に `..` があれば `PATH_OUTSIDE_ROOT`（`parent_reference`）。それ以外は `posixpath.normpath` で `.`・重なった `/`・末尾の `/` を除く（`.` だけになるもの、つまり `--root` 自身は `INVALID_ARGUMENT`）。
			- 結果に `boundary.check_paths(root_real, git_tops, [rel], pre_paths=<前パスに当たるもの>)` を当てる（`.git` の下、リンクの解決後に外、前パスに当たる `--from`・`--file` がシンボリックリンクそのもの）。違反はバックエンドを起動する前に止まる（F-03）。
			- rename-symbol の `--symbol`・`--to`、move-symbol の `--symbol` は空でなく NUL を含まない文字列（違えば `INVALID_ARGUMENT`）。意味はバックエンドが確かめる。

			言語の振り分け `detect_language(root_real, git_tops, rel, explicit) -> str`:
			- `explicit`（`--language`）があればそれ（argparse の `choices` で python・typescript に限る）。
			- 拡張子の表 `EXTENSIONS = {".py": "python", ".ts": "typescript", ".tsx": "typescript", ".js": "typescript", ".jsx": "typescript", ".mts": "typescript", ".cts": "typescript"}`（init-00001 の design のとおり。大文字・小文字を区別する）。
			- `rel` が `os.lstat` でディレクトリ（リンクでない）なら、`listing.list_files(root_real, git_tops, under=rel)` の各ファイルの拡張子を表で引き、見つかった言語の集合が1つならその言語。空、または2つなら `LANGUAGE_AMBIGUOUS`（`details: {path, languages: [見つかった言語の並べたもの]}`）。
			- それ以外（ファイル、まだないパス）は `rel` の拡張子を表で引き、なければ `LANGUAGE_AMBIGUOUS`（`details: {path, languages: []}`、`hint` に `--language` の指定）。

			対象のファイルの一覧 `list_files(root_real, git_tops, *, under=None) -> list[str]`（`--root` からの相対の POSIX 表記、並べたもの）:
			- `git_tops` が空でなければ `git --literal-pathspecs -C <root_real> ls-files -z --cached --others --exclude-standard [-- <under>]`（`GIT_DIR`・`GIT_WORK_TREE` を外した環境。`under` の `*` などを glob として解釈させない。`-C` の下の相対パスで出る）。失敗する・Git がないときは、下の歩みに切り替える。
			- そうでなければ `os.walk(root_real / under, followlinks=False)` で、成分が既知の除外（`.git`、`.venv`、`venv`、`node_modules`、`__pycache__`、`.tox`、`.nox`、`build`、`dist`）のディレクトリに入らず、シンボリックリンクでない通常のファイルを集める。
			- どちらも、`boundary.check_lexical_path` に通らないもの（`.git` の下など）を除く。存在しない（index にだけある）もの、通常のファイルでないものは、読む側（D-06）が飛ばす。
			"""
		satisfies: ["R-01", "F-03"]
	}
	"D-04": {
		title: "プレビューの流れ（preview.py、state.py）"
		text: """
			`preview(*, operation, root, args_raw, language_explicit, options_raw, timeout, env=None) -> dict`（CLI の3つのコマンドが呼ぶ）:
			1. `root_real = resolve_root(root)`、`git_tops = git_worktree_tops(root_real)`、状態ディレクトリを決めて `check_state_dir`（F-06、バックエンドを起動する前。F-03）。
			2. 引数のパスを正規化して境界を確かめ（D-03）、言語を決め（D-03）、`options` を組む（D-02）。
			3. `run_backend`（D-01）→ 応答の検証（D-02）。
			4. `save_plan(root=root_real, plan=response["plan"], language, operation, request=reply.request, env=env, preview=True)`。
			   `save_plan` は `--root` の実パスを `O_RDONLY | O_DIRECTORY | O_NOFOLLOW` で開いた記述子を `validate_plan` と残りの検出に渡し（関数の終わりに閉じる）、
			   iss-00006 のとおり検証し（条件1、境界、ハッシュの再計算、条件2〜4、move-file の先）、続けて、検証で読んだ前パスの内容（D-09 の `validate_plan` の戻り値）から、
			   `diff.patch`（D-05）と残りの警告（D-06）を作り、`summary` を足して、`plans/<plan_id>/diff.patch` を書いてから `plan.json` を書く（`plan.json` があれば `diff.patch` もある）。
			   `preview` の既定は False で、そのときは iss-00006 のとおり `plan.json` だけを書くが、`summary` には下の項目を常に入れる（`warnings` はバックエンドの警告、`diff_path` は null）。
			5. 戻り値（`result`）: `{plan_id, operation, language, files_changed, files_moved, files_created, files_deleted, warnings, warnings_truncated, diff_path}`。

			`plan.json` の `summary`（iss-00006 の4つの件数に足す。足すのは互換）: `files_changed`、`files_moved`、`files_created`、`files_deleted`、`warnings`（上限 20 件）、`warnings_truncated`（整数、0以上）、`diff_path`（絶対パスの文字列か null）。
			`load_plan` は足した3つを、あれば形を確かめる（`warnings` はオブジェクトのリスト、`warnings_truncated` は0以上の整数、`diff_path` は文字列か null）。iss-00006 の形の `summary`（4つの件数だけ）も読める。
			要約の `warnings` = バックエンドの `warnings`（そのまま）+ 残りの警告（D-06）を、この順につなげ、先頭の 20 件を入れ、残りの数を `warnings_truncated` にする。
			保存の失敗（`plans/<plan_id>/` を作った後の失敗）では、iss-00006 のとおり、作った `diff.patch`、一時ファイル、ディレクトリを消してから誤りを返す。
			"""
		satisfies: ["R-02", "F-02", "F-03"]
	}
	"D-05": {
		title: "diff.patch の生成（preview.py）"
		text: """
			`render_diff(plan, contents: Mapping[str, bytes]) -> bytes`。`contents` は前パスの今のバイト列（ハッシュが `base_hashes` と一致したもの）。純粋な関数（ファイルシステムに触らない）。
			並びは apply と同じ: 編集だけ（パスの順）→ 移動（`from` の順）→ 作成（パスの順）→ 削除（パスの順）。各ファイルの区切り:
			- 編集だけ: `diff --git a/P b/P`、`--- a/P`、`+++ b/P`、hunk。
			- 移動: `diff --git a/F b/T`、`rename from F`、`rename to T`。編集があり内容が変わるなら続けて `--- a/F`、`+++ b/T`、hunk。
			- 作成: `diff --git a/P b/P`、`new file mode 100644`、`--- /dev/null`、`+++ b/P`、hunk（空の内容なら hunk なし）。
			- 削除: `diff --git a/P b/P`、`deleted file mode 100<元のモードの8進の下3桁、なければ 644>`、`--- a/P`、`+++ /dev/null`、hunk（空なら hunk なし）。モードは diff の表示だけのため、`contents` を読むときの `st_mode` を使う。
			hunk は `difflib.unified_diff(old_lines, new_lines, n=3, lineterm="")` の `@@` 以降を使う（行は `splitlines(keepends=True)` で分け、改行コード（CRLF を含む）を保つ）。
			最後の行に改行がなければ、その行の後に `\\ No newline at end of file` の行を足す（`-` 側と `+` 側のそれぞれ）。
			元のバイト列が UTF-8 で読めなければ、hunk の代わりに `Binary files a/P and b/P differ` の1行にする（`new_content` は文字列なので、新しい側は常に読める）。
			出力は UTF-8 のバイト列。プレビューのための表示で、`git apply` との互換は保証しない（`index` 行と `similarity index` を出さない）。
			"""
		satisfies: ["R-02"]
	}
	"D-06": {
		title: "旧パス・旧名の残りの検出（leftover.py）"
		text: """
			`find_leftovers(root_real, git_tops, root_fd, plan, contents) -> list[dict]`（epic D-08 の 2026-12-04 の版）:
			- パターン = `plan.leftover_patterns` から空の文字列を除き、重複を除いたもの（最初の出現の順）。空なら `[]` を返し、一覧も読み取りもしない。
			- 適用後のファイルの集合 = `listing.list_files(root_real, git_tops)` − `moves[].from` − `deletes` + `moves[].to` + `creates[].path`。
			- 適用後の内容: 編集のある前パス（移動しない）は `new_content`、移動の先は移動元の `new_content`（編集があれば）か `contents[from]`、作成の先は `content`、
			  ほかは対象から読む: `FileOps(root_real, git_tops, root_fd).open_parent(rel)` と `read_file`（境界を確かめた親の記述子、葉は `O_NOFOLLOW`。`PATH_OUTSIDE_ROOT`・`PATH_IS_SYMLINK`・`OSError`・なし・通常のファイルでない・1 MiB（1,048,576 バイト）を超える ものは飛ばす）。
			  1 MiB の上限は、プランの内容（`new_content`、`content`）にも当てる（UTF-8 に符号化した長さ）。
			- 内容を UTF-8 で読み（読めなければ飛ばす）、`splitlines()` の各行について、各パターンが部分文字列として含まれれば警告を1件作る:
			  `{"code": "LEFTOVER_REFERENCE", "message": "Old reference '<pattern>' remains", "path": <適用後のパス>, "line": <1から>, "text": <行の前後の空白を除き、200 文字を超えれば先頭 200 文字>, "pattern": <pattern>}`。
			- 並びは パス → 行 → パターンの順（パターンは上の順）。件数の上限はここでは設けず（要約で 20 件に切る）、数だけを数えるため、全部を返す。
			- 対象には何も書かない。`root_fd` は `save_plan` が `--root` の実パスを `O_RDONLY | O_DIRECTORY | O_NOFOLLOW` で開いたもの。
			"""
		satisfies: ["R-03"]
	}
	"D-07": {
		title: "doctor の枠組み（doctor.py）"
		text: """
			`doctor(*, root, language_explicit, options_raw, timeout, env=None) -> {"checks": [...]}`。各項目は `{id, language, status, message, hint}`。
			共通の項目（`language: null`、この順）:
			1. `root`: `resolve_root(root)` が通れば ok（`message` に実パス）。`SemRefactorError` なら error（`message` に code と message、`hint: "Pass an existing directory with --root."`）。
			2. `state_dir`: 状態ディレクトリを決め、root が使えれば `check_state_dir`（`STATE_DIR_INSIDE_TARGET` なら error、`hint` に `SEM_REFACTOR_STATE_DIR`）。
			   `make_state_directory` で作り、その下に `tempfile.mkstemp` で一時ファイルを作って消せれば ok、`OSError`・`STATE_DIR_UNWRITABLE` なら error。root が使えないときは、対象の中かどうかは確かめず、書けるかだけを見る。
			3. `git_worktree`: root が使え、`git_worktree_tops` が空でなければ ok（`message` に最上位）、空なら warning（`hint`: 残りの検出は既知の除外を除いた歩みで行う）、root が使えなければ error。
			言語の項目: 対象の言語（`--language` があればそれ、なければ `LAUNCHERS` の順）ごとに、root と state_dir が ok のときだけ `run_backend(operation="doctor", args={})` を呼び、
			応答の `checks` の各要素に `language` を付けて並べる（`hint` がなければ null）。
			`SemRefactorError`（起動できない、時間切れ、契約に合わない、誤りの応答、作業ディレクトリを作れない）なら、その言語を `{id: "backend", language, status: "error", message: "<code>: <message>", hint}` の1件にする
			（`hint` は `BACKEND_START_FAILED` で「その言語のバックエンドを入れる、または node を入れる」、`BACKEND_TIMEOUT` で「`--timeout` を延ばす」、ほかは誤りの hint か null）。root か state_dir が error なら、起動せずに同じ形の1件（`message: "skipped: root or state directory is not usable"`）。
			doctor は `ok: true` の封筒で返す（引数の誤りと予期しない例外を除く）。
			"""
		satisfies: ["R-04", "F-01", "F-03"]
	}
	"D-08": {
		title: "CLI のサブコマンド（cli.py）"
		text: """
			- 共通の引数（4つのコマンド）: `--root`（必須）、`--language {python,typescript}`、`--timeout <秒>`（`float` で読み、正の有限の数でなければ `INVALID_ARGUMENT`。既定 120）、`--json`（受け付けるだけ）。
			- 言語固有の引数（4つのコマンド）: `--source-root`（`action="append"`）、`--python-venv`、`--tsconfig`（`action="append"`）。
			- `move-file --from <path> --to <path>`、`move-symbol --from <file> --symbol <name> --to <file>`、`rename-symbol --file <file> --symbol <name> --to <new-name>`（いずれも必須）。
			  要求の `args` は move-file `{from, to}`、move-symbol `{from, symbol, to}`、rename-symbol `{file, symbol, new_name}`（`--to` の値）。パスは D-03 で正規化したもの。
			- `doctor` の要求の `args` は `{}`。
			- 封筒の `command`: 引数の先頭がサブコマンドの名前（`apply`、`doctor`、`move-file`、`move-symbol`、`rename-symbol`）ならその名前、でなければ null（引数の誤りでも、先頭が名前なら入れる）。
			- 各サブコマンドの `allow_abbrev=False`。`--help` は argparse のまま（終了コード0、封筒の対象外）。
			"""
		satisfies: ["R-01", "R-02", "R-04", "R-06"]
	}
	"D-09": {
		title: "保存と前検証の読み取りの強化（state.py。iss-00006 の E1、E4）"
		text: """
			E1（ハッシュを境界を確かめた親の記述子から読む）:
			- `validate_plan(root, git_tops, plan, request_paths, *, stale_code) -> dict[str, tuple[bytes, int]]`。前パスのハッシュの比較に使う内容を、
			  `--root` の実パスを `os.open(root, O_RDONLY | O_DIRECTORY | O_NOFOLLOW)` で開いた記述子から `FileOps(root, git_tops, root_fd).open_parent(rel)`（D-04 の境界を確かめ、実パスの成分を `O_NOFOLLOW` で1段ずつ開く）と `read_file`（葉を `O_NOFOLLOW | O_NONBLOCK`、通常のファイルだけ）で読む。
			  `open_parent` の `PATH_OUTSIDE_ROOT`（途中の置き換えは `reason: "changed_during_apply"`）と `read_file` の `PATH_IS_SYMLINK` はそのまま投げる。親がない（`FileNotFoundError`）・通常のファイルでないものは「なし」として、ハッシュの違い（`stale_code`）に数える。
			- 戻り値は前パスから `(バイト列, モード)` への対応（ハッシュが一致したものだけ。一致しなければ先に `stale_code` で止まる）。`save_plan` は diff と残りの検出にこれを使い、`apply` は使わない（apply の退避と書き込みは iss-00006 のとおり読み直す）。
			- `apply` の前検証は、すでに開いている `--root` の記述子を渡せるように、`validate_plan` に任意の `root_fd` を受け付ける（なければ自分で開いて閉じる）。
			- 境界の検査（`check_sources` など）、条件2〜4、move-file の先の検査の並びと code は iss-00006 のとおり変えない。
			E4（plan.json を非ブロック・通常ファイルとして開く）:
			- `load_plan` は `os.open(path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)` で開き、`os.fstat` が通常のファイルでなければ `BACKEND_PROTOCOL_ERROR`（`details.field: "plan"`）。`ELOOP`（シンボリックリンク）、`ENXIO`・`EOPNOTSUPP` も `BACKEND_PROTOCOL_ERROR`。
			  `ENOENT`・`ENOTDIR` は今のとおり `PLAN_NOT_FOUND`。開いた記述子から読み、UTF-8 と JSON として解釈する（読み取りの後の扱いは今のとおり）。
			"""
		satisfies: ["R-05", "F-03"]
	}
}

compatibility: """
	封筒（`sem-refactor.cli/v1`）、ChangePlan（`sem-refactor.changeplan/v1`）、バックエンドの契約（`sem-refactor.backend/v1`）の版は変えない。
	`plan.json` の `summary` に `warnings`、`warnings_truncated`、`diff_path` を足す（足すのは互換。iss-00006 の形の plan.json も読める）。
	`save_plan` の引数は、既定の値を持つ keyword の `preview` を足すだけで、既存の呼び出しはそのまま動く。`validate_plan` は戻り値を持つようになり、任意の `root_fd` を受け付ける（呼ぶのは統合核の中だけ）。
	要求の `options` の鍵（D-02）と、応答の細部（`ok: true` は終了の状態0、鍵はちょうど決めたものだけ、`checks` の要素の形）は、epic-00003・epic-00004 のバックエンドが従う。
	"""

risks: [
	"残りの検出は部分文字列の一致なので、`pkg.old` が `pkg.older` にも一致するなど、余分な警告が出る（警告なので適用は妨げない。Skill の手順で確かめる）",
	"大きなリポジトリでは、残りの検出が全ファイルを読む（1 MiB を超えるファイルは飛ばす。遅ければ Phase 2 で絞る）",
	"バックエンドの標準出力の大きさに上限を設けない（全文の `new_content` を運ぶため。契約に反して巨大な出力を返すバックエンドは、メモリを使う）",
	"`start_new_session` の子プロセスが自分で別のセッションを作った孫は、時間切れでも止められない（言語のバックエンドの Epic が、孫を自分のグループに置く）",
]
