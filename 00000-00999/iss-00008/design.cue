package spec

// 設計（Issue）。epic-00003 の design.cue の D-01〜D-04 を、この Issue の範囲で具体化する。
// 契約（要求・応答・ChangePlan・誤りの code）は epic-00002 の D-02、D-03、D-09 と iss-00007 の D-02 のとおりで、ここでは変えない。

goals: [
	"バックエンドを、標準入出力の JSON 1往復だけで試せる独立した部品にする（統合核の部品を import しない）",
	"iss-00009・iss-00010 が、影の作業コピーと ChangePlan への変換、シンボルの解決を、そのまま使えるようにする",
]

current: "統合核は Python のバックエンドの起動を登録済み（`backend._launch_python`）だが、`sem_refactor.backends.python` がないので `BACKEND_START_FAILED`（`not_installed`）になる。"
target:  "`rename-symbol` と `doctor` を、Rope を使う本物のバックエンドが返す。"

design: {
	"D-01": {
		title: "パッケージの構成と依存"
		text: """
			`src/sem_refactor/backends/__init__.py`（空）と、`src/sem_refactor/backends/python/` の下に次を置く。

			| モジュール | 責務 |
			|---|---|
			| `__init__.py` | 空（`find_spec` が見つけられるように） |
			| `__main__.py` | `sys.exit(main())` だけ |
			| `protocol.py` | 要求の読み取りと検証、応答の書き出し、`BackendError(code, message, details)`、入口 `main()`（D-02） |
			| `environment.py` | source folders、`.venv`、site-packages、対象の Python の版、Rope の版の確かめ（D-03） |
			| `workspace.py` | 影の作業コピー、ChangePlan への変換、BACKEND_RACE の検出（D-04） |
			| `symbols.py` | `ast` によるシンボルの解決、offset への変換、新しい名前の衝突の検査、モジュールの修飾名（D-05） |
			| `engine.py` | Rope を import する唯一のモジュール。Project の開き方、Rename の計算、変更の影への適用と Change の木の走査、Rope の例外の写し（D-06） |
			| `operations.py` | rename-symbol の流れ（D-07） |
			| `doctor.py` | doctor の項目（D-08） |

			- import してよいのは標準ライブラリ、`rope`（`engine.py` だけ）、`sem_refactor.backends` の下だけ。`engine.py` は、`protocol.py`・`doctor.py`・`environment.py` からモジュールの先頭で import されず、`operations.py` が版の確かめ（D-03）の後に関数の中で import する（Rope がない環境でも、入口が応答を書けるように）。`sem_refactor/__init__.py` は import の副作用がないことを確かめる（今は版の定数だけ）。
			- `pyproject.toml` の `dependencies` に `rope>=1.15,<2` を足し、`uv.lock` を更新する。`engine.py` の先頭だけ、pyright の `reportUnknown*` 系と `reportMissingTypeStubs` を `# pyright:` のコメントで緩める（ほかのモジュールは strict のまま。`engine.py` は型の付いた関数と dataclass だけを外に出す）。
			- fixture の Python のファイルは対象のコードなので、ruff と pyright の対象から外す（`pyproject.toml` の `[tool.ruff] extend-exclude` と `[tool.pyright] exclude` に `tests/fixtures`）。pytest が集めないように、fixture のファイル名に `test_` を付けず、`[tool.pytest.ini_options]` の `norecursedirs` に `fixtures` を足す。
			- 統合核は `backend.py` を変えない（起動の登録は済み）。`tests/test_backend.py` の `("python", "default", "not_installed")` の場合は、`importlib.util.find_spec` を差し替えて見つからない状態を作る形に直す。`tests/test_development.py` の `dependencies == []` の検査は、`rope>=1.15,<2` だけであることの検査に直す。
			"""
		satisfies: ["R-01"]
	}
	"D-02": {
		title: "入口と要求・応答（`protocol.py`）"
		text: """
			`main()` の流れ:
			1. 標準出力の本来の記述子を控え、`sys.stdout` を `sys.stderr` に向け替える（Rope やほかの部品の出力が応答に混ざらない）。
			2. 標準入力の全体を UTF-8 の JSON として読む（`parse_constant` で NaN などを拒む）。読めなければ `INVALID_REQUEST`。
			3. 要求を検証する: 鍵はちょうど `protocol`、`operation`、`root`、`args`、`options`、`started_at_ns`。`protocol` は `sem-refactor.backend/v1`。
			   `operation` は `rename-symbol`、`doctor`（`move-file`、`move-symbol` は `INVALID_REQUEST`、`details.reason` は `operation_not_implemented`）。
			   `root` は絶対パスの文字列で、`os.path.realpath` が既存のディレクトリ。`started_at_ns` は `bool` でない `int`。
			   `args` は操作ごとに鍵がちょうど決まる（rename-symbol `{file, symbol, new_name}`、doctor `{}`）、値は空でない文字列。
			   `options` の鍵は `source_roots`（文字列の配列）と `python_venv`（文字列）だけ。どれも違えば `INVALID_REQUEST`（`details.field`）。
			4. 起動したときの作業ディレクトリの実パスが root の実パスの中（同じを含む）なら `INVALID_REQUEST`（`details.reason` は `cwd_inside_root`）。
			5. 操作を実行する。`BackendError` はその code の誤りの応答に、`BackendError` 以外の例外は traceback を標準エラーに書いて `ENGINE_ERROR`（`details` は `{"exception": 型の名前, "message": 文}`）にする（F-04）。
			6. 応答を `json.dumps(..., ensure_ascii=False, allow_nan=False)` で、控えた標準出力に1回だけ書き、成功なら 0、誤りなら 1 で終わる。

			応答の形は epic-00002 D-03 のとおり: 成功 `{"protocol", "ok": true, "plan"}`（doctor は `"checks"`）、失敗 `{"protocol", "ok": false, "error": {"code", "message", "details"}}`。
			`BackendError` の code は D-09 のバックエンドの行（`SYMBOL_NOT_FOUND`、`SYMBOL_AMBIGUOUS`、`DESTINATION_EXISTS`、`NAME_CONFLICT`、`UNSUPPORTED_SYNTAX`、`UNSUPPORTED_TARGET`、`INVALID_REQUEST`、`UNSUPPORTED_ENGINE`、`ENGINE_ERROR`、`BACKEND_RACE`）に限り、それ以外を作ろうとしたら作る側の誤り（`ValueError`）とする。
			バックエンドは子プロセスを起動しない（D-04 の `git ls-files` は応答の前に終わり、出力を読み切る）。
			"""
		satisfies: ["R-01", "F-04", "F-06"]
	}
	"D-03": {
		title: "環境の解決（`environment.py`）"
		text: """
			- source folders: `options.source_roots` があれば、各値を root からの相対パス（絶対パスなら root の中を指すもの）として正規化し、実パスが root の中の既存のディレクトリであることを確かめる（違えば `INVALID_REQUEST`、`details.option` は `source_roots`）。
			  なければ `["."]` と、`<root>/src` がディレクトリなら `"src"`。結果は root からの相対の POSIX 表記の列（root 自身は `"."`）。
			- `.venv`: `options.python_venv`（root からの相対、または絶対。root の外でもよい）があれば、それが既存のディレクトリであること（違えば `INVALID_REQUEST`）。なければ `<root>/.venv`（なくてもよい）。
			- site-packages: `.venv` の `lib/python3.*/site-packages` のうち、ディレクトリであるものを名前の順に。中の `.pth` は読まない。
			- 対象の Python の版: `.venv/pyvenv.cfg` の `version_info`、なければ `version` の先頭の `major.minor`。`.venv` がなければ root の `pyproject.toml` の `project.requires-python` を `tomllib` で読み、
			  `>=`、`~=`、`==` の下限の `major.minor` を取る（読めない・形が違えば「不明」で、止めない）。
			- 版の確かめ（F-03）: 対象の版が CLI の `sys.version_info[:2]` より新しければ `UNSUPPORTED_ENGINE`（`details` に `target_python`、`cli_python`、`source`）。
			  Rope は import せずに、`importlib.util.find_spec("rope")` と `importlib.metadata.version("rope")` で確かめ、見つからない、または版が `>=1.15,<2` でなければ `UNSUPPORTED_ENGINE`（`details.rope`）。rename-symbol は、影を作る前にこの2つを確かめる。ChangePlan の `engine.version` も `importlib.metadata.version("rope")` の値。
			"""
		satisfies: ["R-02", "R-05", "F-03", "F-06"]
	}
	"D-04": {
		title: "影の作業コピーと ChangePlan への変換（`workspace.py`）"
		text: """
			epic-00003 D-01 の手順を、次の形で実装する。

			1. 写す集合: root が Git の worktree の中（root か祖先に `.git` のディレクトリかファイルがある。統合核の `boundary.git_worktree_tops` と同じ目印）なら、`git -C <root> ls-files -z --cached --others --exclude-standard -- .` の各行（root からの相対）。
			   この場合に `git` がない、または終了の状態が0でなければ、歩く一覧に切り替えず `UNSUPPORTED_ENGINE`（`details.reason` は `git_listing_unavailable`）。
			   目印がなければ root の下を歩き、`.git`、`.venv`、`venv`、`node_modules`、`__pycache__`、`.tox`、`.nox`、`build`、`dist` の名前のディレクトリに入らない。
			   どちらも、拡張子が `.py` か `.pyi` で、`lstat` が通常のファイルであるものだけ（シンボリックリンクと、消えたファイルは飛ばす）。
			   `git` は `subprocess.run(..., capture_output=True, timeout=...)` で、標準入力を閉じ、`GIT_*` の環境変数を消して呼ぶ（統合核の `listing.py` と同じ考え方。コードは共有しない）。
			2. 影: `tempfile.mkdtemp(prefix="shadow-", dir=<作業ディレクトリ>)`。各ファイルを `open(..., "rb")` で読み、同じ相対パスに書く。読んだバイト列の `sha256:<hex>` を元の記録として持つ。
			3. Rope の Project を影で開き（D-06）、操作の変更を計算して、影に適用する。適用と Change の木の走査は `engine.py` が行い（Rope の型は `engine.py` の外に出さない）、`workspace.py` には型の付いた記録の列 `ResourceEvent(kind: "move" | "create" | "remove", path, destination)`（ファイルの単位。フォルダーの移動・削除は、適用の前の影のその下のファイルに展開済み。`CreateFolder` は記録しない）を返す。
			   `workspace.py` はこの列を順にたどり、元の各ファイルの今の場所と、新しく作ったファイルを追う。
			4. 変換: 元の各ファイル P について、削除されていれば `deletes`、場所が変わっていれば `moves` の `{from: P, to: 今の場所}`、影の最終のバイト列が元と違えば `edits` の `{path: P, new_content}`。
			   新しく作られて最後まで残ったファイルは `creates` の `{path: 最終の場所, content}`。`base_hashes` は `edits`、`moves.from`、`deletes` のすべての P の元の記録。
			   `new_content` と `content` は、影の最終のバイト列の UTF-8 の復号（改行はそのまま。Rope は CRLF を保つ）。復号できなければ `UNSUPPORTED_TARGET`（`details.path`）。
			   各リストはパスの順に並べる。`warnings`、`conflicts`（空）、`leftover_patterns`、`engine: {"name": "rope", "version": rope.VERSION}` は操作が足す。
			5. BACKEND_RACE: 変換の後、応答の前に、すべての前パスについて元の root の `os.lstat` を取り、通常のファイルでない、消えた、または `st_mtime_ns` か `st_ctime_ns` が `started_at_ns` 以上なら `BACKEND_RACE`（`details.paths`）。
			6. 影は `finally` で `shutil.rmtree` する（成功・失敗とも、応答の前）。

			この部品は、操作を「影の場所と環境を受け取り、`engine.py` を使って計算・適用し、`ResourceEvent` の列と警告を返す関数」として受け取る形にし、iss-00009・iss-00010 が同じ変換を使えるようにする。テストは、この関数を差し替えて、影のファイルを直接動かし、記録の列を返す形でも変換を確かめられる。
			"""
		satisfies: ["R-02", "R-03", "F-06"]
	}
	"D-05": {
		title: "シンボルの解決と衝突の検査（`symbols.py`）"
		text: """
			- 形: `args.symbol` を `.` で分け、1つ（`Name`）か2つ（`ClassName.member`）の識別子でなければ `INVALID_REQUEST`。
			- 対象のファイル: 影の `args.file` のバイト列を `ast.parse` する。`SyntaxError` は `UNSUPPORTED_SYNTAX`（`details` の `path`、`line`）。
			- スコープの文: モジュール（またはクラス）の本体の文と、その中の `if`、`try`（`except`、`else`、`finally`）、`with`、`for`、`while`、`match` の本体の文を再帰でたどる。関数・クラス・ラムダ・内包の中には入らない。
			- 束縛: 定義の束縛は `def`、`async def`、`class`、`type`（3.12 以上）の名前と、`=`、注釈つきの代入、累算代入、`for`、`with ... as` の対象の `Name`（タプル・リスト・スターの中を含む）。import の束縛は `import` と `from ... import` の名前（`as` の名前、または最初の部分）。
			- 解決: `Name` はモジュールのスコープの定義の束縛から、`ClassName.member` はモジュールのスコープの `class ClassName` の文（0 なら `SYMBOL_NOT_FOUND`、2 以上なら `SYMBOL_AMBIGUOUS`）の本体の定義の束縛から探す。
			  定義の束縛が1つ以上あれば、ソースの順で最初のものを選ぶ。ただし、その名前の `def` のどれかが `property`（`@property`、`@functools.cached_property` などの名前が `property` で終わる装飾子）か `@<名前>.setter`・`.getter`・`.deleter` で装飾されていれば `UNSUPPORTED_TARGET`（`details.reason` は `property`）。定義の束縛がなく、import の束縛があれば `UNSUPPORTED_TARGET`。どちらもなければ `SYMBOL_NOT_FOUND`（`details.candidates` はそのスコープの定義の名前、重複なし、最大 50 件）。
			- 位置: `def`・`class` は文の始まりから `tokenize` で最初の `NAME` の名前のトークンを探し、`Name` はそのノードの位置を使う（行と UTF-8 のバイトの列）。
			  Rope の offset は、Rope が読む文字列（`resource.read()`。改行は `\\n` に正規化される）での文字の位置なので、その行の先頭の位置に、行の UTF-8 のバイト列の先頭 `col` バイトを復号した文字数を足して求める。
			- 新しい名前（F-05）: `str.isidentifier()` で、`keyword.iskeyword` でなく、今の名前と違うこと（違えば `INVALID_REQUEST`、`details.field` は `new_name`）。
			  宣言の場所（モジュールのスコープ、またはクラスの本体）の定義の束縛と import の束縛に新しい名前があれば `NAME_CONFLICT`（`details` に `name` と各束縛の `line`）。
			- 修飾名: source folders（D-03）のうち、ファイルを含む最も深いものからの相対パスの拡張子を除き、`/` を `.` にする（`__init__` は除く）。どれにも含まれなければ root からの相対で同じようにする。
			"""
		satisfies: ["R-04", "R-06", "F-01", "F-02", "F-05", "F-06"]
	}
	"D-06": {
		title: "Rope の使い方（`engine.py`）"
		text: """
			- Project: `rope.base.project.Project(<影>, ropefolder=None, source_folders=<D-03 の列。"." は "" にする>, python_path=<site-packages の列>, ignored_resources=["*.pyc", "*~", ".ropeproject", ".git", "__pycache__", ".venv", "venv", "node_modules"], perform_doa=False, save_objectdb=False, automatic_soa=False, soa_followed_calls=0, validate_objectdb=False, save_history=False)`。
			  `libutils.analyze_module` などの解析を自分では呼ばない。使い終わったら `project.close()`。
			- 遅い import: このモジュールは、版の確かめの後に `operations.py` の関数の中から import される（D-01）。
			- 適用: `project.do(changes)` で影に適用し、D-04 の `ResourceEvent` の列を返す（`ChangeSet` を再帰でたどり、`MoveResource`、`CreateFile`、`RemoveResource` を判別する）。
			- 改名: `Rename(project, resource, offset).get_changes(new_name, unsure=<記録して False を返す関数>)`（`docs`、`in_hierarchy` は既定の False）。`unsure` が受けた各出現の `resource.path` と `offset` から、`UNSURE_REFERENCE` の警告（`message`、`path`、`line`）を作る（同じ出現は1回）。
			- 例外の写し: `rope.base.exceptions.ModuleSyntaxError` は `UNSUPPORTED_SYNTAX`（`details.path` と、分かれば `line`）。それ以外の Rope の例外（`RefactoringError` を含む）と予期しない例外は `ENGINE_ERROR`（`details.exception`、`details.message`）。部分的な結果は捨てる。
			- `ignored_resources` と `.pyc` の禁止（`-B`）により、影の外にも対象にも書かない。`python_path` の site-packages は Rope が読むだけで、Project のリソースにならないので、Rope の変更の対象にならない。
			"""
		satisfies: ["R-02", "R-04", "F-02", "F-04"]
	}
	"D-07": {
		title: "rename-symbol の流れ（`operations.py`）"
		text: """
			1. D-03 の環境の解決と版の確かめ（F-03）。`args.file` が root の下の `*.py`・`*.pyi` の通常のファイルでなければ `UNSUPPORTED_TARGET`、存在しなければ `INVALID_REQUEST`（`details.reason` は `file_not_found`）。
			2. D-04 の影を作る。`args.file` が写す集合に入っていなければ（Git で無視された、既知の除外の下）`UNSUPPORTED_TARGET`（`details.reason` は `not_in_listing`）。D-05 で、シンボルを解決し、新しい名前を確かめ、offset を求める。
			3. D-06 で改名を計算し、影に適用し、D-04 で ChangePlan に変換する。
			4. `warnings` に `UNSURE_REFERENCE` を、`leftover_patterns` に D-05 の旧修飾名（`<モジュール>.<Name>` または `<モジュール>.<ClassName>.<member>`）を入れる。
			5. D-04 の手順5（BACKEND_RACE）の後に、成功の応答を返す。
			変更が1つもないプラン（参照がなく、定義だけを変える場合も `edits` は1件以上になる）はありえないが、空なら空のまま返す（統合核が扱う）。
			"""
		satisfies: ["R-04", "R-06", "F-06"]
	}
	"D-08": {
		title: "doctor の項目（`doctor.py`）"
		text: """
			doctor は影を作らず、Rope の Project も開かない。`checks` の各要素は `{id, status, message, hint?}`（統合核が `language: python` を付ける）。

			| id | ok | warning | error |
			|---|---|---|---|
			| `rope` | 版が範囲内（message は版） | — | import できない、または範囲外（hint: `rope>=1.15,<2` を CLI の環境に入れ直す） |
			| `cli_python` | CLI の Python の版（message は `major.minor.micro` と `sys.executable`） | — | — |
			| `target_venv` | `.venv` がある（message はパス） | ない（hint: `--python-venv` を渡す） | `options.python_venv` が存在しない |
			| `target_python` | 版が CLI 以下（message は版と出どころ） | 版が分からない | 版が CLI より新しい（hint: 対象の版以上の Python で sem-refactor を入れ直す） |
			| `source_folders` | 解決した列（message は `, ` 区切り） | — | `options.source_roots` が正しくない（hint: root の中の既存のディレクトリを渡す） |

			doctor の要求は、`options` の値が正しくなくても `INVALID_REQUEST` にせず、その項目を `error` にして、ほかの項目を返す。
			"""
		satisfies: ["R-05", "F-03"]
	}
	"D-09": {
		title: "fixture と通しのテスト"
		text: """
			- `tests/fixtures/python/<名前>/` に、対象の木（`src/pkg/...`、`pyproject.toml`）と、期待の木（`expected/` の下に、変わるファイルだけ）を置く。
			  外部の `.venv` は、fixture では `venv_template/`（`pyvenv.cfg` と `lib/python3.11/site-packages/extlib/__init__.py`）として置き、テストが一時ディレクトリの対象の `.venv/` に写す（`.venv/` は `.gitignore` で無視されるため）。
			- 通しのテストは、fixture を一時ディレクトリに写し、`git init` と最初のコミット（`-c user.name=… -c user.email=…`、`.gitignore` に `.venv/` を入れる）をしてから、
			  `SEM_REFACTOR_STATE_DIR` を別の一時ディレクトリに向け、統合核の `cli.main(["rename-symbol", "--root", …, "--language", "python", …])` を呼ぶ（偽のバックエンドに差し替えない）。
			  プレビューの前後で対象の木のバイト列が同じこと、`apply` の後に期待の木と一致すること、`git status --porcelain --ignored` が期待した変更のファイル（と、無視される `.venv/`）だけであることを確かめる。
			- バックエンドの単位のテストは、`python -I -B -m sem_refactor.backends.python` を一時ディレクトリの作業ディレクトリで子プロセスとして起動して JSON を送るか、`protocol`・`workspace`・`symbols` の関数を直接呼ぶ。
			"""
		satisfies: ["R-01", "R-02", "R-04", "R-06"]
	}
}

compatibility: "契約（`sem-refactor.backend/v1`、`sem-refactor.changeplan/v1`）は変えない。`rope` を実行時の依存に足すので、`uv tool install` の利用者の環境に Rope が入る。"

risks: [
	"Rope 1.16 は `@x.setter` の装飾子の `x` を改名しない（`def x` は改名される）。そのためプロパティの改名は D-05 で断る。プロパティを外から使う側（`obj.x = 1`）の改名を含めた対応は Phase 2",
	"`in_hierarchy` が既定の False なので、サブクラスで上書きしたメソッドは改名されない。Phase 2 で選べるようにする",
	"注釈だけで型が決まる呼び出しは Rope が確かでないとするので、書き換えずに `UNSURE_REFERENCE` で示す。数が多いと警告が多くなる（要約は上限 20 件）",
	"影の作業コピーは、大きなリポジトリで写す時間がかかる（epic-00003 の risks のとおり）",
]
