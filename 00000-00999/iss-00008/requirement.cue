package spec

// 要件（Issue）。epic-00003 の plan.cue の slices."iss-00008" が任せた R-01、R-02、R-05、R-06、F-01、F-03、F-04、F-05 を具体化する。
// 契約は epic-00002 の design.cue の D-02（ChangePlan）、D-03（バックエンド呼び出し）、D-09（誤りの code）、
// 応答の検証の細部は iss-00007 の design.cue の D-02 に従う。Epic の設計は epic-00003 の design.cue の D-01〜D-04。

schema: "specdock/v1"

assurance: {
	level:  "standard"
	reason: "副作用のない ChangePlan を返すだけで、適用は安全核が検証し、誤りはプレビューで却下でき PR を戻せば元に戻る"
}

purpose: "Python の対象プロジェクトで、Rope を対象の外から使い、`rename-symbol` のプランを作れるようにする。あわせて、iss-00009（move-file）と iss-00010（move-symbol）が使う土台（バックエンドの入口、影の作業コピーと ChangePlan への変換、シンボルの解決、doctor）を作る。"

background: """
	統合核（iss-00006、iss-00007）は、`[sys.executable, "-I", "-B", "-m", "sem_refactor.backends.python"]` を状態ディレクトリの `tmp/` で起動し、
	標準入出力の JSON 1往復で ChangePlan を受け取る。Python のバックエンドの本体（`sem_refactor.backends.python`）はまだない。
	"""

includes: [
	"`python -I -B -m sem_refactor.backends.python` で起動する、契約 epic-00002 D-03 のバックエンドの入口（要求の検証、応答の書き出し、誤りの写し）",
	"影の作業コピーと ChangePlan への変換（epic-00003 D-01。編集・移動・作成・削除の変換と BACKEND_RACE の検出）",
	"シンボルの解決（epic-00003 D-02）と、`rename-symbol`（epic-00003 D-03 の rename-symbol の部分）",
	"Python の `doctor` の項目（epic-00003 R-05、D-04）と、`leftover_patterns`（rename-symbol の分）",
	"Rope（`rope>=1.15,<2`）を CLI の実行時の依存に足すこと",
	"Python の fixture（`tests/fixtures/python/`。`src/` レイアウトと外部 `.venv` の土台）と、統合核の CLI からの通しのテスト",
]

excludes: [
	"`move-file`（iss-00009）と `move-symbol`（iss-00010）の計算。この Issue では、その要求に `INVALID_REQUEST`（`details.reason` は `operation_not_implemented`）を返す",
	"関数内のローカル変数・引数の改名、3段以上の修飾名（`A.B.c`）、継承の階層をまたぐ改名（Rope の `in_hierarchy`）（Phase 2）",
	"対象のコードの実行（動的なオブジェクト解析）と、対象のインタープリターの起動",
	"統合核（`backend.py` の起動の登録を除く）、TypeScript のバックエンド、Skill",
]

requirements: {
	"R-01": {
		title: "バックエンドの入口が、契約 D-03 の要求を1つ読み、応答を1つ返す"
		text: """
			`python -I -B -m sem_refactor.backends.python` は、標準入力の JSON の要求 1つを検証し、標準出力に JSON の応答 1つだけを書いて終わる。
			扱う操作は `rename-symbol` と `doctor`。返す誤りの code は epic-00002 D-09 の「バックエンド」の行だけ。
			Rope やほかの部品が標準出力に書いたものは、応答に混ぜない（標準エラーへ回す）。
			バックエンドは統合核の保存・適用・起動の部品（`sem_refactor` の `state`、`apply`、`preview`、`backend`、`cli` など）を import しない。
			"""
		acceptance: [
			"子プロセスとして起動したバックエンドに doctor と rename-symbol の要求を送ると、標準出力の全体が JSON 1つで、iss-00007 の応答の検証（`backend._decode_response`）を通る",
			"`sem_refactor.backends` の下のモジュールが import するのは、標準ライブラリ、`rope`、`sem_refactor.backends` の下だけである（ソースの静的な検査で確かめる）",
			"統合核の `run_backend` が、偽のバックエンドを差し替えずに本物の Python のバックエンドを起動できる（`_launch_python` が `not_installed` を返さない）",
		]
	}
	"R-02": {
		title: "対象を汚さずに Rope の Project を開き、対象の依存を解決できる（epic-00003 R-01）"
		text: """
			影の作業コピー（R-03）を `Project(<影>, ropefolder=None, source_folders=..., python_path=..., ...)` で開き、動的な解析と保存を切る。
			source folders は `options.source_roots`（指定の順）、なければ `--root` 自身と、あれば `src/`。
			対象の `.venv`（`options.python_venv`、なければ `<root>/.venv`）の `lib/python3.*/site-packages` を `python_path` に足し、読むだけにする。`.pth` ファイルはたどらない。
			対象のインタープリターも対象のコードも実行しない。
			"""
		acceptance: [
			"`src/` レイアウトで外部の `.venv` の依存を import する fixture の Git リポジトリで、プレビューと `apply` の後、`git status --porcelain --ignored` に意図したソースの変更しか現れない（`.ropeproject/`、`__pycache__/`、プラン、キャッシュが現れない）",
			"プレビューの後、対象の木（全ファイルのパスとバイト列）がプレビューの前と同じである",
			"`.venv` の site-packages にある、対象の root を指す `.pth` ファイルがあっても、プランの前パス・後パスは対象の root からの相対パスだけで、プランは `.pth` がないときと同じである",
		]
	}
	"R-03": {
		title: "影の作業コピーで計算し、その結果を ChangePlan に変換する（epic-00003 D-01）"
		text: """
			対象の Python のファイル（`*.py`、`*.pyi`）を、作業ディレクトリ（統合核が作る、状態ディレクトリの `tmp/` の下）の中の影へ写し、
			写すときに読んだバイト列の SHA-256 を `base_hashes` にする。影に Rope の変更を適用した結果から、
			`edits`（前パスで表す）、`moves`、`creates`、`deletes`、`base_hashes` を作る（ディレクトリは入れない）。影は応答の前に消す。
			計算の途中で前パスのファイルの `st_mtime_ns` または `st_ctime_ns` が要求の `started_at_ns` 以後になっていたら `BACKEND_RACE` を返す。
			"""
		acceptance: [
			"編集だけ、ファイルの移動（編集あり・なし）、ディレクトリの移動（ファイルに展開）、作成、削除の Rope の変更を影に適用すると、それぞれ epic-00002 D-02 の条件1〜3を満たす ChangePlan になる",
			"`base_hashes` は前パスのすべてを持ち、値は写したときのバイト列の SHA-256 である。CRLF の改行のファイルの編集は CRLF を保つ",
			"応答の後、作業ディレクトリに影が残らない",
			"計算の途中で前パスのファイルを書き換えると `BACKEND_RACE` が返り、プランは返らない",
		]
	}
	"R-04": {
		title: "`rename-symbol` で、モジュールのトップレベルのシンボルとクラスのメンバーを、参照ごと改名できる（epic-00003 R-02）"
		text: """
			`args.symbol` は `Name`（モジュールのスコープの定義）か `ClassName.member`（クラスの本体の定義）。
			`ast` で定義を探して Rope の offset に変え、Rope の `Rename` で計算する。Rope が確かでないとした参照（`unsure`）は書き換えず、
			`UNSURE_REFERENCE` の警告（`path`、`line`）にする。
			"""
		acceptance: [
			"統合核の CLI から `sem-refactor rename-symbol --language python` を fixture に実行すると、プレビュー（対象は変わらない）→ `apply` の後、対象のファイルが fixture の期待のソースとバイト列で一致する",
			"別ファイルの import（`from pkg.core import compute`）と参照（`core.compute()`）も書き換わる",
			"同名の別クラスのメソッド（`A.run` と `B.run`）を、指定したほうだけ改名できる",
			"型の注釈だけで型が決まる変数を通した呼び出し（`a.run()`、`a: A`）は書き換わらず、`UNSURE_REFERENCE` の警告が要約に出る",
		]
	}
	"R-05": {
		title: "Python の `doctor` の項目を返す（epic-00003 R-05）"
		acceptance: [
			"`sem-refactor doctor --language python` の `result.checks` に、Rope の版、CLI の Python の版、対象の `.venv` の有無と Python の版、source folders の項目が、`language: python` で返る",
			"対象の Python の版が CLI の Python より新しいとき、その項目は `error` で、直し方（`hint`）を持つ。`.venv` がないときは `warning`",
		]
	}
	"R-06": {
		title: "旧名を `leftover_patterns` として統合核に渡す（epic-00003 R-06）"
		text:  "rename-symbol は、旧シンボルのドット区切りの修飾名（`<モジュール>.<Name>` または `<モジュール>.<ClassName>.<member>`）を返す。モジュールは、そのファイルを含む最も深い source folder からの相対のパスで決める。"
		acceptance: [
			"`mock.patch(\"pkg.core.compute\")` を含む fixture で `compute` を改名すると、プレビューの要約の警告に、その行の `LEFTOVER_REFERENCE` が出る",
		]
	}
}

failures: {
	"F-01": {
		title: "シンボルが見つからない、または候補が複数あるときは、候補を示して止まる（`SYMBOL_NOT_FOUND`、`SYMBOL_AMBIGUOUS`）"
		text: """
			`SYMBOL_NOT_FOUND` の `details.candidates` には、探した場所（モジュールのスコープ、またはクラスの本体）の定義の名前を、ソースの順に最大 50 件入れる。
			`ClassName.member` の `ClassName` に当たるクラスの文がモジュールのスコープに2つ以上あれば `SYMBOL_AMBIGUOUS`（`details.candidates` に各定義の `line`）。
			同じスコープの同じ名前の複数の束縛（再代入など）は1つのシンボルとして扱う。
			名前が import の束縛だけなら `UNSUPPORTED_TARGET`（定義の場所での改名を促す）。プロパティ（`@property`、`@<名前>.setter`・`.getter`・`.deleter` で装飾した定義がある名前）も `UNSUPPORTED_TARGET`（Rope 1.16 が setter の装飾子を改名せず、壊れたプランになるため）。`args.symbol` が `Name` か `A.b` の形でなければ `INVALID_REQUEST`。
			"""
	}
	"F-02": {
		title: "CLI の Python で構文を読めないファイルが操作に関わるときは止まる（`UNSUPPORTED_SYNTAX`）"
		text:  "対象のファイル（`args.file`）を `ast` で読めないとき、または Rope が計算の途中で構文の誤り（`ModuleSyntaxError`）を出したとき。`details` に `path` と、分かれば `line` を入れる。"
	}
	"F-03": {
		title: "対象の Python の版が CLI の Python より新しいときや、Rope が対応の範囲にないときは、計算せずに止まる（`UNSUPPORTED_ENGINE`）"
		text:  "対象の版は `.venv` の `pyvenv.cfg`（`version_info` か `version`）、なければ `pyproject.toml` の `requires-python` の下限（読めなければ判断しない）。Rope は import でき、版が `>=1.15,<2` であること。"
	}
	"F-04": {
		title: "Rope が例外を出したとき、またはバックエンドの予期しない例外のときは、`ENGINE_ERROR` を返し、部分的なプランを返さない"
		text:  "`details` に例外の型の名前と文を入れ、traceback は標準エラーへ書く。F-02 の構文の誤りは除く。"
	}
	"F-05": {
		title: "新しい名前が、宣言の場所ですでに定義・import されているときは止まる（`NAME_CONFLICT`）。新しい名前が識別子でない、キーワード、または今の名前と同じなら `INVALID_REQUEST`"
		text:  "宣言の場所は、モジュールのスコープ（`Name`）またはクラスの本体（`ClassName.member`）。`details` に衝突した束縛の `line` を入れる。"
	}
	"F-06": {
		title: "要求の形や値が正しくないときは、何も計算せずに `INVALID_REQUEST` を返す。操作できない種類のファイルは `UNSUPPORTED_TARGET`"
		text: """
			`INVALID_REQUEST`: JSON でない、`protocol` が違う、未知の操作、`args` や `options` の鍵の過不足・型の誤り、`root` が絶対パスの既存のディレクトリでない、
			`started_at_ns` が整数でない、`args.file` がない、`source_roots` が root の外か存在しないディレクトリ、`python_venv` が存在しないディレクトリ、
			作業ディレクトリ（起動したときの作業ディレクトリ）の実パスが root の中にある、move-file・move-symbol（この Issue では未実装）。
			ただし doctor では、`options` の値の誤り（`source_roots`、`python_venv`）を `INVALID_REQUEST` にせず、その項目を `error` にしてほかの項目を返す（R-05、design.cue D-08）。
			`UNSUPPORTED_TARGET`: `args.file` が `*.py`・`*.pyi` の通常のファイルでない（シンボリックリンクを含む）、写す集合（Git で無視されたもの、既知の除外の下のもの）に入らない、編集の結果が UTF-8 で表せない。
			`UNSUPPORTED_ENGINE`: root が Git の worktree の中（root か祖先に `.git` がある）なのに、`git` の一覧が取れない。
			"""
	}
}

constraints: [
	"Rope は `rope>=1.15,<2` で、CLI と同じ環境に入れる。対象の `.venv` には入れない（epic-00003）",
	"バックエンドは、対象のファイルに書かず、対象の中にファイルを作らない。影と一時ファイルは、起動したときの作業ディレクトリ（統合核が状態ディレクトリの下に作る）の中にだけ作る",
	"pyright の strict を保つ。型のない Rope を呼ぶ部分は1つのモジュールに閉じ、緩める規則はそのモジュールの先頭のコメントだけにする",
	"テストは一時ディレクトリの中だけで対象と状態ディレクトリを作り、`SEM_REFACTOR_STATE_DIR` を一時ディレクトリに向ける。本物の仮想環境は作らない（`.venv` は `pyvenv.cfg` と site-packages のディレクトリだけの形で作る）",
]

decisions: [
	"同じスコープの同じ名前の束縛は1つのシンボルとし、最初の定義の位置で改名する（Rope が同じスコープの束縛をまとめて改名することを、Rope 1.16 で確かめた。タスク担当、2026-12-04）",
	"プロパティの改名は、この Issue では UNSUPPORTED_TARGET で断る（Rope 1.16 が `@x.setter` の `x` を改名しないことを確かめた。壊れたプランを返さないため。タスク担当、2026-12-04、仕様レビュー round 1 の P2 を受けて）",
	"Git の worktree の中で一覧が取れないときは、歩く一覧に切り替えず UNSUPPORTED_ENGINE で止まる（無視されたファイルを書き換えないため。統合核の ListingUnavailable と同じ考え方）",
	"Rope が確かでない参照は書き換えず、`UNSURE_REFERENCE` の警告にする（Rope 1.16 では、注釈だけで型が決まる `a.run()` が unsure になることを確かめた。タスク担当、2026-12-04）",
	"move-file と move-symbol は、iss-00009・iss-00010 までは `INVALID_REQUEST`（`operation_not_implemented`）を返す（D-09 の表で最も近い code。タスク担当、2026-12-04）",
	"バックエンドの終了の状態は、成功の応答で 0、誤りの応答で 1（統合核は誤りの応答の終了の状態を見ない）",
]
