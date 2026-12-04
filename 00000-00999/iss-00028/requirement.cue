package spec

// 要件（Issue）。epic-00026 の plan.cue の slices."iss-00028" から、epic の R-06、R-07、F-03 を任された。
// 番号の対応: この Issue の R-01 = epic R-06（NUL バイト）、R-02 = epic R-07（UTF-8 BOM）、F-03 = epic F-03（安全の検査を弱めない）。

schema: "specdock/v1"

assurance: {
	level:  "standard"
	reason: "プレビューで確かめられ、誤りは apply 前の拒否か再実行で戻せる"
}

purpose: """
	Python のバックエンドが、NUL バイトを含むファイルと UTF-8 BOM の付いたファイルを、CLI を動かす Python の版に依らず同じように扱う。
	NUL バイトを含むファイルは、計画に関わるとき常に `UNSUPPORTED_SYNTAX` で拒み、BOM の付いたファイルは、計画が書き換えても BOM を保ち、BOM のないファイルと同じ結果のリファクタリングにする。
	"""

background: """
	iss-00008 の最終品質ゲートの FQG-001（P3）: CLI の Python が 3.11 のとき、NUL バイトを含む `args.file` が `UNSUPPORTED_SYNTAX` ではなく `ENGINE_ERROR` になる。
	iss-00010 の最終品質ゲートの FQG-001（P3）: move-symbol の前処理（import の書き換え）が書き換えた UTF-8 BOM 付きのファイルから BOM が落ちる。

	タスク担当の再現（2026-12-04、main 20faa5c、macOS）:
	- `ast.parse` は、NUL バイトを含むソースに対し、CPython 3.10・3.11.1・3.11.3 で `ValueError`、3.11.4・3.11.7・3.11.10・3.14 で `SyntaxError` を出す（3.11 系は 3.11.4 から `SyntaxError`）。
	- CPython 3.11.3 で、NUL バイトを含む `args.file` の rename-symbol と、計画に関わる別のファイルが NUL バイトを含む move-symbol が `ENGINE_ERROR` になった。3.14 では同じ入力が `UNSUPPORTED_SYNTAX` になった。
	- Rope の経路（Rope 1.16.0 の `rope.base.ast.parse`）は `ValueError` も `SyntaxError` に直すので、3.11.3 でも `UNSUPPORTED_SYNTAX` になった。
	- 1行目に BOM がある利用側（`from pkg.a import foo` や `import pkg.a`）があると、move-file と move-symbol が `UNSUPPORTED_TARGET`（`import_not_rewritten`）で止まり、rename-symbol は `pkg.a.foo()` を書き換えずに `LEFTOVER_REFERENCE` を出した。Rope は BOM を文字 U+FEFF として読み、1行目の import を認めないためと見る（仮説）。
	"""

includes: [
	"`src/sem_refactor/backends/python/` の、Python のソースの解析と、影の作業ツリーへの写しと、ChangePlan の内容の組み立て",
	"`tests/` と `tests/fixtures/python/` のテスト",
	"README.md の『Supported scope and known limitations』の Python の節の、NUL バイトと BOM の2文（R-03。統括の許可、2026-12-04）",
]

excludes: [
	"Python 以外の言語のバックエンド、統合核（`apply`、`preview`、`state` など）、CLI の引数",
	"UTF-8 以外の符号化（UTF-16 の BOM など）の対応。今の `UNSUPPORTED_TARGET`（Plan content must be UTF-8）などの扱いを保つ",
	"ファイルの先頭以外にある U+FEFF の扱いの変更",
	"Rope の既知の制限（epic-00026 の excludes）",
]

requirements: {
	"R-01": {
		title: "NUL バイトを含む Python のファイルを、どの Python の版でも `UNSUPPORTED_SYNTAX` で拒む"
		text: """
			sem-refactor のバックエンドが自分で Python のソースを解析する箇所（`ast.parse` を呼ぶすべての箇所）は、NUL バイト（`\\x00`）を含む内容を `ast.parse` に渡さず、構文の誤りと同じに扱う。
			- 解析できないと止める箇所（rename-symbol の `args.file`、move-symbol の移動元と既存の移動先）は、`UNSUPPORTED_SYNTAX` で拒み、`details` に `path` と、最初の NUL バイトの行（1から数える）`line` を入れる。
			- 解析できないファイルを読み飛ばして Rope に判断を任せる箇所（move-symbol と move-file の import の検査と書き換え）は、NUL バイトを含むファイルも読み飛ばす。そのファイルを Rope が読めば、今のとおり `UNSUPPORTED_SYNTAX` になる。
			計画に関わらない（Rope も sem-refactor も解析しない）ファイルに NUL バイトがあっても、新たに拒まない（今の 3.14 の動きを保つ）。
			"""
		acceptance: [
			"`ast.parse` が NUL バイトに `ValueError` を出す版（CPython 3.11.0〜3.11.3）の動きを模したテストで、NUL バイトを含む `args.file` の rename-symbol と、NUL バイトを含む別のファイルが計画に関わる move-symbol と move-file が、`ENGINE_ERROR` ではなく `UNSUPPORTED_SYNTAX` になる",
			"CI の Python 3.11 と 3.14 の両方で、同じ入力の CLI の結果が `UNSUPPORTED_SYNTAX`（終了コードは epic-00002 D-09 の表のとおり）で、プランが保存されず、対象が変わらない",
			"rename-symbol の `args.file` の NUL バイトでは、`details` の `path` が `args.file` で、`line` が最初の NUL バイトの行",
		]
	}
	"R-02": {
		title: "UTF-8 BOM の付いた Python のファイルを、BOM を保ったまま、BOM のないファイルと同じように扱う"
		text: """
			先頭に UTF-8 BOM（`EF BB BF`）がある `.py`・`.pyi` のファイルについて、rename-symbol、move-file、move-symbol の計画が、BOM のない同じ内容のファイルのときと同じ書き換えをし、
			そのファイルの ChangePlan の新しい内容（`edits` の `new_content`）の先頭に BOM を残す。書き換えない BOM のファイルは、計画に現れない（移動だけのときは `moves` だけに現れる）。
			move-symbol の前処理（import の書き換え）と Rope の書き換えのどちらの経路でも同じ。
			"""
		acceptance: [
			"BOM のある利用側のファイルを move-symbol の前処理が書き換えた後も、`new_content` の先頭に BOM が残り、ほかの行は BOM のない同じ fixture の期待の結果と同じ",
			"BOM のある定義のファイルと利用側（1行目が `from … import …` または `import …`）を含む rename-symbol、move-file、move-symbol のプレビューが成功し、各ファイルの `new_content` が、BOM のない同じ fixture の結果の先頭に BOM を足したものと同じで、`LEFTOVER_REFERENCE` などの警告も BOM のないときと同じ",
			"その計画を `apply` した後、対象のファイルの先頭の3バイトが `EF BB BF` で、`python -m compileall` が通る",
		]
	}
	"R-03": {
		title: "README の既知の制限の、NUL バイトと BOM の2文が、修正の後の事実と合う"
		text: """
			README.md の Python の既知の制限の『A source file containing NUL can yield `ENGINE_ERROR` on Python 3.11.』と『Python symbol moves may strip a UTF-8 BOM from files rewritten during import preprocessing.』の2文だけを、修正の後の動き（NUL バイトを含むファイルは、操作がそれを解析するとき `UNSUPPORTED_SYNTAX` で拒む。UTF-8 BOM は書き換えた内容でも保つ）に合わせて書き直す。
			e2e の印の付いた囲みと、ほかの節には触れない。
			"""
		acceptance: [
			"README.md に `ENGINE_ERROR on Python 3.11` の記述と『strip a UTF-8 BOM』の記述がなく、NUL バイトのファイルが `UNSUPPORTED_SYNTAX` になることと、BOM が保たれることの記述がある",
			"`tests/test_docs.py` の既存の検査（`SCOPE_TERMS` の `BOM` を含む）と e2e の囲みの検査が、変えずに通る",
		]
	}
}

failures: {
	"F-01": {
		title: "BOM を付け直した内容が、写す前の元の内容と同じファイルは、書き換えとして計画に出さない（BOM を外したことだけで差分を作らない）"
	}
	"F-02": {
		title: "NUL バイトの判定は、`ast.parse` の前に内容のバイト列で行い、Python の版ごとの例外の型の違い（`ValueError` と `SyntaxError`）に頼らない"
	}
	"F-03": {
		title: "修正で既存の安全の検査（ハッシュ、ctime/mtime、境界、ロック）が弱まらない（epic F-03）"
		text:  "`base_hashes` は、BOM を含む対象の元のバイト列のハッシュのままにする。既存のテストを消したり緩めたりしない。"
	}
}

constraints: [
	"CLI の JSON の形、終了コード、誤りのコードの意味を変えない。新しい誤りのコードは足さない（epic-00026 の constraints）",
	"対象のリポジトリを汚さない（AGENTS.md）。テストは一時ディレクトリの中だけで対象と状態ディレクトリ（`SEM_REFACTOR_STATE_DIR`）を作る",
	"テストの子プロセスに渡す環境は、iss-00015 の e2e と同じく許可した変数だけにし、実行の出力に環境変数の値を出さない",
	"`pyproject.toml`、`uv.lock`、`src/sem_refactor/cli.py`、`src/sem_refactor/backend.py`、`.github/workflows/ci.yml`、`docs/`、README.md の R-03 の2文以外は変えない（並行の Issue と触れうるため。必要になったら統括に問う）",
]

decisions: [
	"NUL バイトの判定は、sem-refactor が自分で `ast.parse` を呼ぶ箇所を1つの部品に集めて、その中で行う。Rope の経路は、Rope 1.16.0 の `rope.base.ast.parse` が `ValueError` を `SyntaxError` に直し、それを既存の `open_project` が `UNSUPPORTED_SYNTAX` に写すので、変えない。epic D-02 の『読み込みの入口で、Rope に渡す前に』は、sem-refactor が自分で読むファイル（`args.file`、移動元、移動先、import の検査の対象）を Rope に渡す前に判定することと解釈する。影の作業ツリーへの写しで NUL バイトのあるファイルをすべて拒むと、計画に関わらないファイルでも新たに止まり、R-06 の『計画に関わると』を超えるため採らない（タスク担当、2026-12-04、上の再現と Rope のソースによる）",
	"BOM は、影の作業ツリーへ写すときに `.py`・`.pyi` のファイルの先頭から外して、そのファイルの元のパスを覚え、ChangePlan の内容を組み立てるときに付け直す（epic D-02）。Rope と前処理の両方が BOM のない内容を扱うので、両方の経路で同じになる（タスク担当、2026-12-04）",
	"CI の Python 3.11 は最新の 3.11 系（3.11.4 以上）で、`ast.parse` が `SyntaxError` を出すので、3.11.0〜3.11.3 の動きはテストの中で `ast.parse` を差し替えて模す。CI の行列は変えない（タスク担当、2026-12-04）",
]
