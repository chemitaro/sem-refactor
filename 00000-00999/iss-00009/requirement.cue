package spec

// 要件（Issue）。epic-00003 の plan.cue の slices."iss-00009" が任せた R-03、R-06、F-02 を、move-file の範囲で具体化する。
// 契約は epic-00002 の design.cue の D-02（ChangePlan と「存在」の規則）、D-03（バックエンド呼び出し）、D-09（誤りの code）。
// Epic の設計は epic-00003 の design.cue の D-01（影の作業コピー）、D-03（move-file の部分）、D-04（leftover_patterns）。
// 土台（入口、影の作業コピーと ChangePlan への変換、ResourceEvent、doctor）は iss-00008 のものを作り直さずに使う。

schema: "specdock/v1"

assurance: {
	level:  "standard"
	reason: "副作用のない ChangePlan を返すだけで、適用は安全核が検証し、誤りはプレビューで却下でき PR を戻せば元に戻る"
}

purpose: "Python の対象プロジェクトで、モジュール（`.py`）とパッケージ（`__init__.py` のあるディレクトリ）の移動・改名を、import の更新まで含めた ChangePlan にし、統合核の `move-file --language python` からプレビューと `apply` ができるようにする。"

background: """
	iss-00008 で、Python のバックエンド（`sem_refactor.backends.python`）の入口、影の作業コピーと ChangePlan への変換、rename-symbol、doctor ができた。
	move-file の要求には、今は `INVALID_REQUEST`（`details.reason` は `operation_not_implemented`）を返している（iss-00008 の decisions）。
	統合核は move-file の `--from`・`--to` を root からの相対の POSIX 表記に正規化し、`request.to`（ディレクトリの移動の先）を `apply` で確かめる（epic-00002 D-06）。
	"""

includes: [
	"バックエンドの move-file（要求の検証、移動先の存在の確かめ、Rope の `MoveModule` と `Rename` による計算、ChangePlan への変換）",
	"モジュールとパッケージの、移動・改名・移動と改名の組み合わせと、移動先の新しいディレクトリへの `__init__.py` の作成",
	"パッケージの移動での、中の Python 以外のファイルの移動と、移動しない（Git が無視している）ファイルの警告",
	"move-file の `leftover_patterns`（旧ドット区切りのモジュールパスと旧スラッシュ区切りのパス）",
	"Python の fixture（`tests/fixtures/python/`）と、統合核の CLI からの通しのテスト、README の開発の節の追記",
]

excludes: [
	"move-symbol（iss-00010）。この Issue の後も `INVALID_REQUEST`（`operation_not_implemented`）のまま",
	"名前空間パッケージ（`__init__.py` のないディレクトリ）の移動、`.pyi` のモジュールの移動、`__init__.py` そのものの移動（Phase 2）",
	"source folder の直下への移動（移動先の親が source folder そのもの）と、移動元・移動先の親までの途中に `__init__.py` のないディレクトリがある移動（Rope 1.16 の `MoveModule` が、source folder と名前空間パッケージを考慮せずに新しいモジュール名を作り、壊れた import になるため。同じディレクトリの中の改名は対象。Phase 2）",
	"再エクスポートの方針の選択、`topackage`（epic-00003 の excludes）",
	"Rope 1.16 が書き換えない位置の import（関数・クラスの本体の中の相対 import、関数の中の `from pkg import a` など）の書き換え。移動の後に壊れるものは F-04 で検出して止める（Phase 2）",
	"統合核（`backend.py` の起動の登録を含め、変えない）、TypeScript のバックエンド、Skill",
	"統合核の残りの検出（`leftover.py`）の照合のしかた（部分文字列の一致）の変更",
]

requirements: {
	"R-01": {
		title: "バックエンドが move-file の要求を受け付け、ChangePlan を返す"
		text: """
			要求の `args` は `{from, to}`（どちらも root からの相対の POSIX 表記の空でない文字列。統合核が正規化して渡す）。
			`to` は移動先の新しいパスそのもの（ファイルなら `.py` まで含むパス、パッケージなら新しいディレクトリのパス）で、`mv` のように既存のディレクトリの中へ入れる意味は持たない。
			move-symbol は、この Issue の後も `INVALID_REQUEST`（`details.reason` は `operation_not_implemented`）を返す。
			"""
		acceptance: [
			"子プロセスとして起動したバックエンドに move-file の要求を送ると、成功の応答の `plan` が統合核の ChangePlan の検証（epic-00002 D-02 の条件1〜4）と iss-00007 の応答の検証（`backend._decode_response`）を通る",
			"move-symbol の要求は、今までどおり `INVALID_REQUEST`（`operation_not_implemented`）の応答になる",
		]
	}
	"R-02": {
		title: "モジュール（`.py`）を移動・改名し、それを指す import と参照を更新できる（epic-00003 R-03）"
		text: """
			同じディレクトリの中の改名（`pkg/a.py` → `pkg/alpha.py`）、別のディレクトリへの移動（`pkg/a.py` → `pkg/sub/a.py`）、移動と改名の組み合わせ（`pkg/a.py` → `pkg/sub/b.py`）を扱う。
			対象の全モジュールの、絶対 import（`import pkg.a`、`import pkg.a as x`、`from pkg.a import f`、`from pkg import a`）と相対 import（`from ..a import f`、`from . import a`）と、
			それを通した参照（`pkg.a.f()`、`a.f()`）を新しい場所に合わせて書き換える。移動したモジュールの中の相対 import は、移動の後も同じものを指す（Rope の `MoveModule` は絶対 import に書き換える）。
			書き換えの形（import の文の並び、絶対・相対の別）は Rope の出力のとおりとし、fixture の期待の木で固定する。
			Rope が書き換えなかった import が移動の後に壊れるときは、プランを返さずに止まる（F-04）。
			"""
		acceptance: [
			"改名、移動、移動と改名の組み合わせのそれぞれで、別のファイルの絶対 import と相対 import と参照が新しいモジュールを指し、`moves` に `{from, to}` が1件、書き換わったファイルが `edits` に入る",
			"移動したモジュールの中の相対 import（`from . import b`、`from .b import x`）が、移動の後も元と同じモジュールを指す形になる",
			"移動先の親のディレクトリが対象にまだないとき、その新しいディレクトリのうち、移動先を含む source folder（design.cue D-03）より下のものすべてに、空の `__init__.py` が `creates` で入る。すでにあるディレクトリには `__init__.py` を作らない（`__init__.py` のない既存のディレクトリへの移動は F-02 で止まる）",
		]
	}
	"R-03": {
		title: "パッケージ（`__init__.py` のあるディレクトリ）を移動・改名し、import と参照を更新できる（epic-00003 R-03）"
		text: """
			パッケージの改名（`pkg/sub` → `pkg/subpkg`）、移動（`pkg/sub` → `other/sub`）、移動と改名の組み合わせ（`pkg/sub` → `other/renamed`）を扱う。
			パッケージの外から中を指す import と参照、パッケージの中から中を指す絶対 import を書き換える。パッケージの中から外を指す相対 import（`from ..a import f`）は、
			移動（親のディレクトリが変わる場合）の後も同じものを指すよう、移動の前に絶対 import に書き換える（パッケージの中を指す相対 import はそのまま残す）。
			ChangePlan はファイルの単位（ディレクトリは `moves` に展開）で、パッケージの中の Python 以外のファイル（`py.typed`、データファイルなど）のうち、
			epic-00003 D-01 の手順1の集合（Git が追跡している、または無視していないもの。Git の外では既知の除外の外のもの）に入るものも `moves` と `base_hashes` に入る。
			Rope が書き換えなかった import が移動の後に壊れるときは、プランを返さずに止まる（F-04）。
			"""
		acceptance: [
			"パッケージの改名、移動、移動と改名の組み合わせのそれぞれで、外からの絶対 import・相対 import・参照と、中の絶対 import が新しい場所を指し、中を指す相対 import は変わらない。移動では、中から外を指す相対 import が絶対 import になって元と同じものを指す",
			"パッケージの中の `py.typed` とデータファイルが `moves` に入り、`apply` の後に元のディレクトリに残らない",
			"Git が無視しているパッケージの中のファイル（`__pycache__/` の下などを含む）は移動せず、プランの `warnings` に `IGNORED_FILES_NOT_MOVED` の警告が1件（`path` は移動元のディレクトリ）出る。そのようなファイルがなければ出ない",
		]
	}
	"R-04": {
		title: "旧モジュールパスを `leftover_patterns` として統合核に渡す（epic-00003 R-06）"
		text:  "move-file は、旧ドット区切りのモジュールパス（`pkg.a`、パッケージは `pkg.sub`）と、旧スラッシュ区切りのパス（`pkg/a`、`pkg/sub`）を返す。どちらも、移動元を含む最も深い source folder（design.cue D-03）からの相対で、`.py` を除く。"
		acceptance: [
			"`importlib.import_module(\"pkg.old\")` と `mock.patch(\"pkg.old.Cls\")` を含む fixture でモジュールを移動すると、プレビューの要約の警告に、それらの行の `LEFTOVER_REFERENCE` が出る",
		]
	}
	"R-05": {
		title: "統合核の CLI から、対象を汚さずにプレビューと `apply` ができる（epic-00003 R-01、init-00001 R-01）"
		acceptance: [
			"統合核の CLI から `sem-refactor move-file --language python` を、モジュールの移動と改名の組み合わせ、パッケージの移動と改名の組み合わせの fixture に実行すると、プレビューで対象の木（全ファイルのパスとバイト列）が変わらず、`apply` の後に対象の木が fixture の期待の木とパスとバイト列で一致する",
			"`apply` の後の `git status --porcelain --ignored` に、意図した移動・作成・編集のファイルと、無視される `.venv/`（と fixture が意図して置いた無視されるファイル）だけが現れる（`.ropeproject/`、`__pycache__/`、プラン、キャッシュが現れない）",
		]
	}
}

failures: {
	"F-01": {
		title: "移動先がすでにあるときは、計算せずに止まる（`DESTINATION_EXISTS`）"
		text: """
			epic-00002 D-02 の「存在」の規則を、元の対象（影ではない）に当てる。`to` そのものに同じ名前（大文字・小文字を区別しないファイルシステムでは畳んだ名前）のものが種類を問わずあるか、
			`to` の途中の階層にディレクトリでないものがあれば存在する。ただし、`to` と `from` が大文字・小文字だけ違い、同じファイル・ディレクトリ（`os.path.samestat`）を指すなら、大文字・小文字だけの改名として存在しないとみなす。
			移動と改名の組み合わせで、途中の場所（design.cue D-03 の「手順の順」）がどちらの順でも存在するときも `DESTINATION_EXISTS`（`details.reason` は `intermediate_exists`）。`details` に `path` を入れる。
			"""
	}
	"F-02": {
		title: "移動元・移動先が move-file の対象にならないときは、計算せずに止まる（`INVALID_REQUEST`、`UNSUPPORTED_TARGET`）"
		text: """
			`INVALID_REQUEST`: `args` の鍵が `{from, to}` でない、`from` が存在しない（`details.reason` は `source_not_found`）、`to` が `from` と同じ（`same_path`）、
			ディレクトリの `to` が `from` の下（`destination_inside_source`）、`to` の source folder からの各部分が Python のモジュール名（識別子で、キーワードでない）でない、
			またはファイルの `from` に対して `to` が `.py` で終わらない（`details.field` は `to`、`details.reason` は `not_a_module_path`）。
			`to` の名前が `__init__.py` なら `UNSUPPORTED_TARGET`（`init_module`）。
			`UNSUPPORTED_TARGET`（`details.reason` で区別）: `from` がシンボリックリンクか、通常のファイル・ディレクトリでない（`not_a_module`）、`.py` 以外のファイル（`.pyi` を含む。`not_a_module`）、`__init__.py` そのもの（`init_module`）、
			`__init__.py` のないディレクトリ（`namespace_package`）、source folder そのもの（`source_folder`）、写す集合に入らない（`not_in_listing`）、
			`from` または `to` がどの source folder にも入らない（`outside_source_folders`）、移動するパッケージの中の写す集合にシンボリックリンクがある（`symlink_in_package`、`details.path`）。
			移動（`from` と `to` の親が違う）のときはさらに、移動先の親 Q が source folder そのもの、または source folder より下の Q までのディレクトリに、`__init__.py` が写す集合になく、この移動で作る新しいディレクトリでもないものがある（`destination_not_in_package`）、
			移動元の親 P が source folder でなく、source folder より下の P までのディレクトリに `__init__.py` が写す集合にないものがある（`source_not_in_package`）、
			Q を含む source folder、または（P が source folder そのものでないとき）P を含む source folder のディレクトリそのものに `__init__.py` がある（`source_folder_is_package`）。どれも `details.path` に当たったディレクトリを入れる。
			"""
	}
	"F-04": {
		title: "Rope が書き換えなかった import が、移動の後に壊れるときは、プランを返さずに止まる（`UNSUPPORTED_TARGET`）"
		text: """
			Rope 1.16 は、関数・クラスの本体の中の相対 import を絶対 import に変えず、関数の中の `from pkg import a` を書き換えないことがある（実装担当が再現: パッケージの中の関数の `from ..shared import value` が、移動の後に `ModuleNotFoundError` になるプランが警告なしに通った。2026-12-04）。
			移動・改名を影に適用した後、影のすべての Python のファイルの、すべての階層の import の文を確かめ、次のどれかがあれば `UNSUPPORTED_TARGET` で止まる（`details` に `path`（影の最終の場所、root からの相対）と `line`）。
			- 旧名の参照が残る（`import_not_rewritten`）: 文が指すモジュールパス（`import A.B` の `A.B`、`from M import n` の `M` と `M.n`。相対の `M` は、そのファイルの最終の場所で解決した名前）が、移動元の旧モジュールパスと同じか、その下（`<旧>.` で始まる）で、新しいモジュールパスと同じでもその下でもない（`pkg/a.py` → `pkg/a/b.py` の `pkg.a.b` を旧名の参照とみなさない）。
			- 相対 import の先が変わる（`relative_import_not_rewritten`）: 最終の内容の相対 import（level 1 以上）が、最終の場所で解決できない（パッケージより上へ上がりすぎる）か、解決した `M` が、同じファイルの元の内容・元の場所の import の文が指していた `M` を移動の写像（旧モジュールパスとその下を新しいモジュールパスに置き換える）で写した名前のどれとも一致しない。
			  ただし、同じ文が元の内容・元の場所でもすでに解決できなかった（移動の前から壊れていた）場合は止めない。
			これは計算の誤りではなく、この Issue で扱わない書き換えなので `UNSUPPORTED_TARGET` とし、`ENGINE_ERROR` にしない。
			"""
	}
	"F-03": {
		title: "構文の誤り、Rope の例外、版の不一致、計算の途中の変更では、部分的なプランを返さずに止まる（iss-00008 と同じ）"
		text: """
			関わるファイルの構文の誤り（Rope の `ModuleSyntaxError`）は `UNSUPPORTED_SYNTAX`、それ以外の Rope の例外（`RefactoringError` を含む）と予期しない例外は `ENGINE_ERROR`、
			対象の Python の版が CLI より新しい・Rope が範囲外なら計算の前に `UNSUPPORTED_ENGINE`、前パスのファイル（移動する Python 以外のファイルを含む）が計算の途中で変わったら `BACKEND_RACE`。
			"""
	}
}

constraints: [
	"epic-00003 D-01 を守る: 計算は影の作業コピーの上だけで行い、Rope の Project は iss-00008 の設定（`ropefolder=None`、動的な解析と保存を切る）で開き、Rope の変更はリファクタリングの部品が返す変更（`get_changes()` と、同じく変更を返す import の整理の部品）だけを影に適用し、`libutils.analyze_module` などの解析を自分では呼ばない",
	"バックエンドは対象のファイルに書かず、対象の中にファイルを作らない。統合核の部品を import しない（iss-00008 の T-03 の静的な検査を保つ）",
	"契約（`sem-refactor.backend/v1`、`sem-refactor.changeplan/v1`、D-09 の code の表）は変えない。警告の code（`IGNORED_FILES_NOT_MOVED`）は ChangePlan の `warnings` の自由な code として足す",
	"pyright の strict を保つ。Rope を import するのは `engine.py` だけ",
	"テストは一時ディレクトリの中だけで対象と状態ディレクトリを作り、`SEM_REFACTOR_STATE_DIR` を一時ディレクトリに向ける。本物の仮想環境は作らない",
]

decisions: [
	"`__init__.py` は、移動先の親のディレクトリのうち、対象にまだなく、移動先を含む source folder より下のものにだけ作る。すでにある `__init__.py` のないディレクトリ（名前空間パッケージとして使われうる）には作らず、そこへの移動は `destination_not_in_package` で止める（epic-00003 R-03 の「移動先の親のパッケージに `__init__.py` がなければ作る」の、意味を保つ解釈。既存の名前空間パッケージの意味を変えず、Rope が正しいモジュール名を作れる場合だけを扱うため。タスク担当、2026-12-04）",
	"移動（親が変わる）は、移動元・移動先の親が source folder より下の通常のパッケージの連なりにある場合に限る。Rope 1.16 の `libutils.modname` は `__init__.py` の連なりだけで名前を作り source folder を見ないので、`src/pkg/a.py` → `src/a.py` が `import src.a` になり、名前空間のディレクトリの下では名前が途中で切れること、root の直下への移動では `from pkg import a` が消えることを確かめた（仕様レビュー round 1 の P1。タスク担当、2026-12-04）",
	"パッケージの中から外を指す相対 import は、移動の前に影の上で絶対 import に書き換える。Rope 1.16 の `MoveModule` は、パッケージ（フォルダー）の移動で中のモジュールの相対 import を書き換えず、外を指すものが壊れることを確かめた。Rope の `relatives_to_absolutes` を、外を指す文だけに絞る filter で使えば、中を指す相対 import を残したまま直せることも確かめた（タスク担当、2026-12-04）",
	"パッケージの中の Python 以外のファイルは、影に写して Rope のフォルダーの移動と一緒に動かし、iss-00008 の ResourceEvent の変換で `moves` にする（epic-00003 D-03 の「同じ移動の `moves` に足す」と同じ結果を、変換の部品を作り直さずに得る。タスク担当、2026-12-04）",
	"`to` は移動先のパスそのもので、既存のディレクトリを指せば `DESTINATION_EXISTS`（epic-00002 D-02 の規則と、統合核の `request.to` の扱いに合わせる）",
	"移動と改名の組み合わせは「移動してから改名」を既定にし、その途中の場所がすでにあるときだけ「改名してから移動」にする（epic-00003 D-03。タスク担当、2026-12-04）",
	"Rope が書き換えない位置の import は、変換の手段を足さず、移動の後の影の import を ast で確かめる事後の検査（F-04）で止める。Rope の内部の範囲（どの位置の文を扱うか）に依らずに、壊れたプランを返さないため（実装担当の再現を受けた仕様の変更。選択肢は、検出して止める・変換の手段を足す、の2つで、タスク担当が前者に決めた。2026-12-04）",
	"Rope の import の書き換えの形（`MoveModule` が移動したモジュールの相対 import を絶対 import にすること、import の文の並びが変わること）は受け入れ、fixture で固定する（epic-00003 の risks。Rope 1.16 で確かめた。タスク担当、2026-12-04）",
]
