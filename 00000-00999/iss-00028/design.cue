package spec

// 設計（Issue）。epic-00026 の D-02 を具体化する。統合核と CLI の契約（epic-00002〜epic-00005）は変えない。

goals: [
	"Python の版に依らず、NUL バイトのファイルの扱いを1か所で決める",
	"BOM の扱いを影の作業ツリーの出入り口（写すときと ChangePlan を組み立てるとき）だけに閉じ込め、Rope と前処理には BOM のない内容だけを見せる",
]

current: """
	- `ast.parse` の呼び出しが、`symbols.resolve_symbol`、`movesymbol._parse`、`SymbolMove.rewrite_imports`、`SymbolMove.check_star_imports`、`movesymbol._parsed_modules`、`movefile._imports` に散らばり、どれも `SyntaxError` だけを捕まえる。CPython 3.11.0〜3.11.3 では NUL バイトで `ValueError` が漏れ、`protocol._run` の汎用の捕捉で `ENGINE_ERROR` になる。
	- `workspace._copy_sources` は元のバイト列をそのまま影に写す。BOM は Rope に文字 U+FEFF として読まれ、1行目の import を Rope が認めない。前処理（`movesymbol._apply_import_rewrites`）は `utf-8-sig` で読んで BOM を外した文字列を返し、Rope の `ChangeContents` がそれを BOM なしで書く。
	"""

target: """
	- 自前の解析は、新しい部品 `backends/python/source.py` の2つの関数だけが `ast.parse` を呼び、NUL バイトをその前に判定する。
	- 影には BOM を外した内容を写し、BOM のあったファイルの元のパスを `_changes` に渡して、新しい内容に BOM を付け直す。
	"""

design: {
	"D-01": {
		title: "Python のソースの解析の部品（`backends/python/source.py`）"
		text: """
			新しいモジュール `src/sem_refactor/backends/python/source.py` に、次の2つの関数を置く（名前は実装担当が決めてよいが、役割と挙動はこのとおり）。
			- `parse_module(content: bytes, path: str) -> ast.Module`: `content` に `b"\\x00"` があれば、`ast.parse` を呼ばずに `BackendError("UNSUPPORTED_SYNTAX", "source code string cannot contain null bytes", {"path": path, "line": <最初の NUL の行>})` を投げる。行は `content[:index].count(b"\\n") + 1`（`\\r` だけの改行は数えない。行番号は目安で、`path` と code が契約）。なければ `ast.parse(content, filename=path)` を呼び、`SyntaxError` を今の `movesymbol._parse` と同じ形（`error.msg`、`details` の `path` と、あれば `line`）の `UNSUPPORTED_SYNTAX` に写す。
			- `try_parse_module(content: bytes) -> ast.Module | None`: NUL バイトがあれば `None`、`SyntaxError` なら `None`、それ以外は木を返す。
			置き換える箇所: `symbols.resolve_symbol` と `movesymbol._parse` は `parse_module`、`SymbolMove.rewrite_imports`、`SymbolMove.check_star_imports`、`movesymbol._parsed_modules`、`movefile._imports` は `try_parse_module`（`None` のときは今の `SyntaxError` のときと同じ扱い）。
			`backends/python/` の中で `ast.parse` を直接呼ぶのは `source.py` だけにする（テストで grep して確かめる）。
			Rope の経路（`engine.open_project` の `ModuleSyntaxError` の写し）は変えない。
			"""
		satisfies: ["R-01", "F-02"]
	}
	"D-02": {
		title: "影の作業ツリーの出入り口での BOM の外しと付け直し（`workspace.py`）"
		text: """
			- `_copy_sources` は、`.py`・`.pyi` のファイルの内容が `codecs.BOM_UTF8` で始まれば、その3バイトを外して影に書き、そのパスを BOM の集合に入れる。`hashes` は今のとおり元のバイト列（BOM を含む）の `_hash`。戻り値は、ハッシュの辞書と BOM の集合の両方を返す形に変える（例: 小さな dataclass）。`.py`・`.pyi` 以外（move-file のパッケージの中のデータのファイル）は今のとおりそのまま写す。
			- `_changes` は、元のパスが BOM の集合にあるファイルについて、影の最終のパスの内容の先頭に BOM を付けた内容を、その元のファイルの新しい内容とみなす。この内容のハッシュを元のハッシュと照らして、同じなら `edits` に出さない（F-01）。違えば `new_content` は BOM を付けた内容を復号した文字列（先頭が U+FEFF）。`moves`、`deletes`、`base_hashes` の決め方は変えない（`base_hashes` は元のバイト列のハッシュ。F-03）。
			- `creates`（Rope や前処理が新しく作るファイル）には BOM を付けない。
			- `build_plan` は、`_copy_sources` の結果を `_changes` に渡すだけで、`operation` の呼び方、`_check_race`、`_ignored_files_warning` の動きは変えない（`_ignored_files_warning` と `_check_race` にはハッシュの辞書の鍵を今のとおり渡す）。
			- 操作の関数（`operations.py`）と検査（`movesymbol.py`、`movefile.py`）は影の内容を読むので、BOM のない内容を見る。root から直接読む検証（`validate_move_symbol` の `_read_module`）は `ast.parse` が BOM を扱うので変えない。ただし `_read_module` が返す位置（`SymbolLocation`）は、影の BOM のない内容に当てはめても同じ位置を指すこと（`ast` の列は BOM を除いた行で数えるため）を、BOM の付いた移動元の move-symbol のテストで確かめる。
			"""
		satisfies: ["R-02", "F-01", "F-03"]
	}
	"D-03": {
		title: "前処理の符号化の扱い（`movesymbol._apply_import_rewrites`）"
		text: "影の内容は BOM を外してあるので、前処理が返す文字列にも BOM はない。BOM は D-02 の `_changes` が付け直す。`_apply_import_rewrites` の `tokenize.detect_encoding` による復号はそのまま残す（coding 宣言の扱いを変えない）。前処理だけを単体で呼ぶテスト（BOM のある `bytes` を渡す既存の形）があれば、その期待は変えない。"
		satisfies: ["R-02"]
	}
	"D-04": {
		title: "テストの観測点"
		text: """
			- 版の違いを模す: `source.py` の単体のテストで、NUL バイトのときに `ast.parse` が呼ばれないことを、`ast.parse` を `ValueError` を投げる関数に差し替えて確かめる（3.11.0〜3.11.3 の動き）。同じ差し替えで、バックエンドの rename-symbol（`args.file` に NUL）、move-symbol（計画に関わる別のファイルに NUL、`rewrite_imports` と `check_star_imports` と `_parsed_modules` の経路）、move-file（`check_imports` の経路）を、Python のバックエンドの操作の関数（`operations.py` の関数か、`protocol` の入口）を同じプロセスで呼ぶ形（子プロセスでは差し替えが効かないため）で確かめ、`ENGINE_ERROR` にならないこと（`UNSUPPORTED_SYNTAX` か、読み飛ばして Rope に任せた結果）を見る。
			- 本物の版: CLI（`cli.main` か子プロセス）で、NUL バイトのファイルの3操作が `UNSUPPORTED_SYNTAX` になり、状態ディレクトリにプランがなく、対象のバイト列が変わらないことを確かめる。CI の 3.11 と 3.14 の両方で動く。
			- BOM: BOM のない fixture と、同じ内容で `.py` のファイルの先頭に BOM を足した写しの両方で、3操作のプレビューの結果（`edits` の `new_content` の BOM を除いた部分、`moves`、`creates`、`deletes`、警告の code とパス）が同じで、BOM のファイルの `new_content` が U+FEFF で始まることを比べる。1つは `apply` まで行い、先頭の3バイトと `compileall` を確かめる。fixture は `tests/fixtures/python/` に足すか、テストの中で既存の fixture に BOM を足して作る（実装担当が決める）。
			- 子プロセスを使うテストは、許可した環境変数だけを渡し（iss-00015 の e2e と同じ考え方）、`SEM_REFACTOR_STATE_DIR` を一時ディレクトリに向ける。
			"""
		satisfies: ["R-01", "R-02", "F-01", "F-02", "F-03"]
	}
	"D-05": {
		title: "README の既知の制限の2文（R-03）"
		text: "README.md の Python の節の2文を、例えば『A Python source file containing NUL bytes is refused with `UNSUPPORTED_SYNTAX` when the operation needs to parse it.』と『A UTF-8 BOM at the start of a Python file is kept in rewritten content.』のように置き換える（文面は実装担当が決めてよい。`BOM` の語を残す）。iss-00029・iss-00030 も README を触るので、PR の前に origin/main を取り込み、衝突はこの2文だけを残す形で解く。"
		satisfies: ["R-03"]
	}
}

compatibility: "JSON の形、終了コード、誤りのコードは変えない。sem-refactor が自分で解析する経路（`parse_module`）の NUL バイトのときの `UNSUPPORTED_SYNTAX` の `message` は、Python の版に依らず `source code string cannot contain null bytes` になる（3.12 以上の `ast` の文と同じ）。Rope の経路は Rope の `ModuleSyntaxError` の文のまま。BOM のファイルは、今は失敗するか BOM を落としていた計画が、BOM を保つ計画になる。"

risks: [
	"BOM の付け直しの漏れで、書き換えないファイルが edits に出る: F-01 のテストで、BOM のファイルが書き換えない計画に現れないことを確かめる",
	"`_copy_sources` の戻り値の変更が、ほかの呼び出し元を壊す: 呼び出し元は `build_plan` だけであることを確かめ、既存のテストをすべて通す",
]
