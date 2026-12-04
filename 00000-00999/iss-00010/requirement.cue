package spec

// 要件（Issue）。epic-00003 の plan.cue の slices."iss-00010" が任せた R-04、R-06、F-01、F-02 を、move-symbol の範囲で具体化する。
// 契約は epic-00002 の design.cue の D-02（ChangePlan と「存在」の規則）、D-03（バックエンド呼び出し）、D-09（誤りの code）。
// Epic の設計は epic-00003 の design.cue の D-01（影の作業コピー）、D-03（move-symbol の部分。2026-12-04 の前処理の追記を含む）、D-04（leftover_patterns）。
// 土台（入口、影の作業コピーと ChangePlan への変換、ResourceEvent、doctor、iss-00009 の source folder と import の解決の部品）は作り直さずに使う。

schema: "specdock/v1"

assurance: {
	level:  "standard"
	reason: "副作用のない ChangePlan を返すだけで、適用は安全核が検証し、誤りはプレビューで却下でき PR を戻せば元に戻る"
}

purpose: "Python の対象プロジェクトで、モジュールのトップレベルのクラス・関数・変数を、既存または新しいモジュールへ移し、移動元・移動先・利用側の import と参照の更新まで含めた ChangePlan にし、統合核の `move-symbol --language python` からプレビューと `apply` ができるようにする。"

background: """
	iss-00008 と iss-00009 で、Python のバックエンドの入口、影の作業コピーと ChangePlan への変換、rename-symbol、move-file、doctor ができた。
	move-symbol の要求には、今は `INVALID_REQUEST`（`details.reason` は `operation_not_implemented`）を返している。
	統合核は move-symbol の `--from`・`--to` を root からの相対の POSIX 表記に正規化し、`--symbol` を空でない文字列として渡す（`args` は `{from, symbol, to}`。epic-00002 D-03）。
	タスク担当が Rope 1.16.0 の `MoveGlobal` を確かめた（2026-12-04）: 移動元・移動先の本体、移動するシンボルが使う名前の import、モジュール属性を通した参照（`pkg.a.Foo`、`a.Foo`、`x.Foo`）は書き換える。
	一方、相対 import（`from .a import Foo`）、別名（`from pkg.a import Foo as F2`）、関数の中の `from pkg.a import Foo` は書き換えず、`__init__.py` の再エクスポート `from pkg.a import Foo` は未使用として消す。
	移動元のモジュールの、使われていない import も消す。
	実装担当が S-01 の前に再現した（2026-12-04）: 移動先が移動元から変数を `from pkg.a import value`（`as value` を含む）で import していると、Rope はその文を消さず、移動の後の移動先の import が `ImportError` になる（クラスでは消える）。
	`value = 1; keep = 2` の `value` を移すと、Rope は同じ行の `keep` まで移す。移動先が移動元の名前を使い、移動元がまだ移したシンボルを使うと、互いに import しあう（循環 import）。
	"""

includes: [
	"バックエンドの move-symbol（要求の検証、シンボルの解決、移動先の同名の確かめ、Rope の `MoveGlobal` による計算、ChangePlan への変換）",
	"トップレベルのクラス・関数（`async def` を含む）・変数（1つの名前への代入）の、既存のモジュールと新しいモジュール（`creates`）への移動",
	"利用側の、名前でシンボルを import する文（相対、別名、関数の中、`__init__.py` の再エクスポート）の、影の上の前処理による書き換え（統括の判断、2026-12-04）",
	"Rope が書き換えなかった参照・import、循環 import、移動先の名前の衝突、Rope が消して外から使われている import を、移動の後の事後の検査で見つけて止めること",
	"move-symbol の `leftover_patterns`（旧の修飾名）",
	"Python の fixture（`tests/fixtures/python/`）と、統合核の CLI からの通しのテスト、README の開発の節の追記",
]

excludes: [
	"クラスのメンバー（`Class.member`）、入れ子の関数、条件の中（`if`、`try` など）の定義、複数の名前への代入（`a, b = ...`、`a = b = ...`）、注釈だけの宣言の移動",
	"`__init__.py` から・への移動、`.pyi` のモジュールからの移動と `.pyi` への移動、同名の `.pyi` の更新（Phase 2）",
	"移動先の新しいディレクトリの作成（移動先の親のディレクトリはすでにあること。Phase 2）",
	"source folder と名前空間パッケージの扱い（移動元・移動先の親が、source folder そのもの、または source folder から `__init__.py` の連なりの中にあること。Rope 1.16 の `libutils.modname` の制限。iss-00009 と同じ。Phase 2）",
	"スター import（`from <移動元> import *`）、移動元の `__all__` に名前が入っている移動、移動元の `global` 文が名前を指す移動（止める。Phase 2）",
	"文字列の中の参照（`importlib`、`mock.patch`、`__all__` の文字列、`getattr`）の書き換え（`leftover_patterns` の警告で示すだけ）",
	"import の文の形の整え（Rope が足す import の位置、空行の数、並び。fixture で固定する）",
	"統合核（`backend.py` の起動の登録を含め、変えない）、TypeScript のバックエンド、Skill",
]

requirements: {
	"R-01": {
		title: "バックエンドが move-symbol の要求を受け付け、ChangePlan を返す"
		text: """
			要求の `args` は `{from, symbol, to}`。`from`・`to` は root からの相対の POSIX 表記の空でない文字列（統合核が正規化して渡す）、`symbol` は空でない文字列。
			`from` は移動元のモジュール（`.py`）、`to` は移動先のモジュールのパス（`.py` まで含む）、`symbol` は移動元のトップレベルの名前1つ（ドットを含まない識別子）。
			"""
		acceptance: [
			"子プロセスとして起動したバックエンドに move-symbol の要求を送ると、成功の応答の `plan` が統合核の ChangePlan の検証（epic-00002 D-02 の条件1〜4）と iss-00007 の応答の検証（`backend._decode_response`）を通る",
			"`operation_not_implemented` の誤りは、どの操作でも返らなくなる",
		]
	}
	"R-02": {
		title: "トップレベルのクラス・関数・変数を既存のモジュールへ移し、移動元・移動先・利用側を更新できる（epic-00003 R-04）"
		text: """
			移動元から定義（直前の連続したコメントの行と装飾子を含む。Rope の範囲）が消え、移動先に入る。移動したシンボルが移動元の名前や import を使っていれば、移動先にその import が入る。
			移動元がまだそのシンボルを使っていれば、移動元に移動先からの import が入る。
			利用側の、名前で import する文（`from pkg.a import Foo`、`from .a import Foo`、`from pkg.a import Foo as F2`、関数の中の `from pkg.a import Foo`、`from pkg.a import Foo, bar` のような複数の名前の文）と、
			モジュール属性を通した参照（`import pkg.a` の `pkg.a.Foo`、`from pkg import a` の `a.Foo`、`import pkg.a as x` の `x.Foo`、`from . import a` の `a.Foo`）が、移動先のシンボルを指す。
			Rope が足す import は `from <移動先のモジュール> import <名前>` の形にする（Rope の `imports.preferred_import_style` を `from-global`）。書き換えの形（import の位置、空行、並び）は Rope と前処理の出力のとおりとし、fixture の期待の木で固定する。
			"""
		acceptance: [
			"クラス、関数、変数のそれぞれを既存のモジュールへ移すと、上に挙げた import と参照のすべての形が移動先を指し、移動元に定義が残らず、移動先に定義が1つだけある",
			"移動先がすでに移動元からそのシンボルを import していた（`from pkg.a import Foo`）とき、その import が消え、`DESTINATION_EXISTS` にならない",
			"移動の後の対象の木で、利用側・移動元・移動先のモジュールを import して、移したシンボルを使える（通しのテストで、`apply` の後の木を子プロセスの Python で import して確かめる）",
		]
	}
	"R-03": {
		title: "移動先のモジュールがなければ、`creates` で作る（epic-00003 R-04）"
		text:  "移動先のファイルがなく、その親のディレクトリがあるとき、影の上で空のモジュールを作ってから計算し、新しいファイルは `creates` の `content` に最終の内容（移したシンボルと、それが要る import）を入れる。"
		acceptance: [
			"関数と変数とクラスを新しいモジュールへ移すと、`creates` に1件（最終の内容）が入り、`edits` に移動元と利用側が入る",
		]
	}
	"R-04": {
		title: "`__init__.py` で再エクスポートしているシンボルを移しても、再エクスポートが新しい場所を指す（epic-00003 R-04）"
		text:  "`__init__.py` の `from .a import Foo`、`from pkg.a import Foo`（使われていない import の形の再エクスポート。`__all__` の有無を問わない）が、移動先からの import に変わり、パッケージの名前 `pkg.Foo` が移動の後も同じクラスを指す。"
		acceptance: [
			"相対と絶対の再エクスポートのそれぞれで、`apply` の後の `__init__.py` が移動先から import し、`from pkg import Foo` を使う利用側が動く",
		]
	}
	"R-05": {
		title: "旧の修飾名を `leftover_patterns` として統合核に渡す（epic-00003 R-06）"
		text:  "move-symbol は、移動元を含む最も深い source folder からのモジュールパスとシンボルの名前をつないだ旧の修飾名（`pkg.a.Foo`）を1つ返す（iss-00008 の `symbols.qualified_name` と同じ作り方）。"
		acceptance: [
			"`mock.patch(\"pkg.a.Foo\")` を含む fixture で移すと、プレビューの要約の警告に、その行の `LEFTOVER_REFERENCE` が出る",
		]
	}
	"R-06": {
		title: "統合核の CLI から、対象を汚さずにプレビューと `apply` ができる（epic-00003 R-01、init-00001 R-01）"
		acceptance: [
			"統合核の CLI から `sem-refactor move-symbol --language python` を、クラス・関数・変数の、既存のモジュールと新しいモジュールへの移動の fixture に実行すると、プレビューで対象の木（全ファイルのパスとバイト列）が変わらず、`apply` の後に対象の木が fixture の期待の木とパスとバイト列で一致する",
			"`apply` の後の `git status --porcelain --ignored` に、意図した作成・編集のファイルと、無視される `.venv/` だけが現れる（`.ropeproject/`、`__pycache__/`、プラン、キャッシュが現れない）",
		]
	}
}

failures: {
	"F-01": {
		title: "シンボルが見つからない、または候補が複数あるときは、候補を示して止まる（`SYMBOL_NOT_FOUND`、`SYMBOL_AMBIGUOUS`。epic-00003 F-01）"
		text: """
			移動元のモジュールのトップレベルで（`if`・`try` などの中を含み、関数・クラスの本体は含まない）、`symbol` を束縛する文（定義、代入、import）を数える（iss-00008 の `symbols` と同じ集め方。NFKC で比べる）。
			0件 → `SYMBOL_NOT_FOUND`（`details.candidates` にトップレベルのクラス・関数・代入の名前、最大50）。2件以上 → `SYMBOL_AMBIGUOUS`（`details.candidates` に各件の `line`）。
			"""
	}
	"F-02": {
		title: "移動先のトップレベルに同名のものがあるときは、計算せずに止まる（`DESTINATION_EXISTS`。epic-00003 F-02）"
		text: """
			移動先のモジュールがあり、そのトップレベル（F-01 と同じ集め方）に `symbol` を束縛する文があれば `DESTINATION_EXISTS`（`details` に `path`（`to`）、`symbol`、`line`）。
			ただし、移動元のモジュールから同じシンボルを同じ名前で import する文（`from <移動元> import <symbol>`。相対を含み、`as` がないか `as <symbol>`）で、モジュールの本体の直下にあるものは数えない（R-02。前処理がその別名を移動先から除く。design.cue D-05）。関数の中などにあるものは数えないが、移動の後に残れば F-04 の `import_not_rewritten` で止まる。
			"""
	}
	"F-03": {
		title: "要求・移動元・移動先・シンボルが move-symbol の対象にならないときは、計算せずに止まる（`INVALID_REQUEST`、`UNSUPPORTED_TARGET`）"
		text: """
			`INVALID_REQUEST`: `args` の鍵が `{from, symbol, to}` でない・値が空か文字列でない（`details.field` は `args`）、`symbol` が識別子でない（ドットを含む、キーワード。`details.field` は `symbol`）、
			`from` がない（`details.reason` は `source_not_found`）、`to` が `from` と同じ（`same_path`）、`to` が `.py` で終わらない、または source folder からの各部分がモジュール名でない（`details.field` は `to`、`details.reason` は `not_a_module_path`）。
			`UNSUPPORTED_TARGET`（`details.reason` で区別し、`details.path` を入れる）: `from` がシンボリックリンクか通常のファイルでないか `.py` でない、または既存の `to` がシンボリックリンクか通常のファイルでない（`not_a_module`。`.py` でない `to` は存在を見る前に `INVALID_REQUEST` の `not_a_module_path`）、
			`from` または `to` の名前が `__init__.py`（`init_module`）、`from` または既存の `to` が写す集合に入らない（`not_in_listing`）、どの source folder にも入らない（`outside_source_folders`）、
			`to` がなく、その親のディレクトリがない（`destination_parent_missing`）、移動元・移動先の親が source folder から `__init__.py` の連なりの中にない（`source_not_in_package`、`destination_not_in_package`）、
			それを含む source folder のディレクトリそのものに `__init__.py` がある（`source_folder_is_package`）、
			シンボルが import（`import`）、条件などの中の定義（`not_top_level`）、1つの名前への代入でない（`unsupported_assignment`）、定義の文の行（装飾子から最後の行まで）にほかの文がある（`shared_line`、`details.line`）、移動元の関数の `global` 文がその名前を指す（`global_statement`）、
			移動元の `__all__`（トップレベルのリスト・タプルの文字列の代入と `+=`）に名前が入っている（`listed_in_all`）、
			移動元・移動先でないファイルが移動元からスター import する（`star_import`、`details.line`）、前処理で書き換えられない形の import の文（`import_not_rewritable`、`details.line`。design.cue D-05）。
			"""
	}
	"F-04": {
		title: "移動の後に、旧の場所を指す import・参照、循環 import、移動先の名前の衝突、外から使われている import の消失があれば、プランを返さずに止まる（`UNSUPPORTED_TARGET`）"
		text: """
			前処理と Rope の計算を影に適用した後、影のすべての Python のファイルを `ast` で確かめ、次のどれかがあれば `UNSUPPORTED_TARGET` で止まる（`details` に `reason`、`path`（root からの相対）、`line`、ほかの件数 `count`）。
			- 旧の場所から名前で import する文が残る（`import_not_rewritten`）。
			- 移動元のモジュールに束縛した名前を通した `<名前>.<symbol>` の参照が残る（`reference_not_rewritten`。移動元のファイルを除く）。
			- 移動元から定義が消えていない、または移動先にトップレベルの定義が1つでない（`move_incomplete`）。
			- 移動元と移動先が、互いにトップレベルで import しあう（`circular_import`。`if TYPE_CHECKING:` の中を除く。移動の前からそうだったものは止めない）。
			- 移動先のトップレベルで、移動の前は1回だけ（または0回）束縛していた名前を、2回以上束縛する（`destination_name_collision`）。
			- Rope が消したトップレベルの import（移動元、移動先、利用側のファイル。Rope は移動元のすべての未使用の import と、移動先と利用側の移動元からの未使用の import を消す）の名前を、ほかのファイルがそのファイルのモジュールから名前で import しているか、そのモジュールに束縛した名前を通して参照している（`import_removed_in_use`）。
			これは計算の誤りではなく、この Issue で扱わない書き換えなので `UNSUPPORTED_TARGET` とし、`ENGINE_ERROR` にしない。
			"""
	}
	"F-05": {
		title: "構文の誤り、Rope の例外、版の不一致、計算の途中の変更では、部分的なプランを返さずに止まる（iss-00008、iss-00009 と同じ）"
		text: """
			移動元・移動先の構文の誤り（`ast`）と、関わるファイルの構文の誤り（Rope の `ModuleSyntaxError`）は `UNSUPPORTED_SYNTAX`（`details.path`、あれば `line`）、
			それ以外の Rope の例外（`RefactoringError` を含む）と予期しない例外は `ENGINE_ERROR`、対象の Python の版が CLI より新しい・Rope が範囲外なら計算の前に `UNSUPPORTED_ENGINE`、
			前パスのファイルが計算の途中で変わったら `BACKEND_RACE`。
			"""
	}
}

constraints: [
	"epic-00003 D-01 を守る: 計算は影の作業コピーの上だけで行い、Rope の Project は iss-00008 の設定（`ropefolder=None`、動的な解析と保存を切る）で開き、Rope の計算は `MoveGlobal.get_changes()` だけを使い、その変更を影に `project.do` で適用する。`libutils.analyze_module` などの解析を自分では呼ばない",
	"影の上の自前の import 文の書き換え（前処理）は、D-01 の手順3の「次の段の変更」として足してよい（統括の判断、2026-12-04。epic-00003 の design.cue の D-03 の move-symbol の項に追記済み）。書き換えた内容は Rope の変更（`ChangeContents`）として影に適用し、対象には書かない",
	"バックエンドは対象のファイルに書かず、対象の中にファイルを作らない。統合核の部品を import しない（iss-00008 の T-03 の静的な検査を保つ）",
	"契約（`sem-refactor.backend/v1`、`sem-refactor.changeplan/v1`、D-09 の code の表）は変えない。警告の code（`IMPORT_REMOVED`）は ChangePlan の `warnings` の自由な code として足す",
	"pyright の strict を保つ。Rope を import するのは `engine.py` だけ",
	"テストは一時ディレクトリの中だけで対象と状態ディレクトリを作り、`SEM_REFACTOR_STATE_DIR` を一時ディレクトリに向ける。本物の仮想環境は作らない",
]

decisions: [
	"Rope の `MoveGlobal` が書き換えない、名前で import する文（相対、別名、関数の中、`__init__.py` の再エクスポート）は、`MoveGlobal` の前に影の上で自前の前処理で書き換える（提案 A。統括の判断、2026-12-04。条件: 文の種類ごとに fixture のテスト、事後の検査で漏れと循環 import を止める、扱えない形は警告か UNSUPPORTED_TARGET にする）",
	"Rope が足す import の形は `from <モジュール> import <名前>`（`preferred_import_style` を `from-global`）にする。既定の `import pkg.b` と `pkg.b.Foo` の形は、元のコードの書き方から離れるため。設定は move-symbol の計算のときだけにし、rename-symbol と move-file の出力を変えない（タスク担当、2026-12-04。Rope 1.16 で確かめた）",
	"移動先がすでにある・ないは、パスの `lstat` で決める（epic-00002 D-02 の「存在」の規則の、ファイルの有無の部分）。ある移動先は写す集合の通常の `.py` であること。大文字・小文字だけ違う既存のファイルは、写す集合に同じ綴りのパスがないので `not_in_listing` で止まる（タスク担当、2026-12-04）",
	"移動先の新しいディレクトリは作らない。iss-00009 の `__init__.py` の作成の規則を、シンボルの移動に持ち込まないため（タスク担当、2026-12-04）",
	"循環 import は止める。互いにトップレベルで `from ... import` しあうと、どちらから import しても途中の初期化のモジュールから名前を取れず `ImportError` になるため（タスク担当が Rope 1.16 の出力で確かめた、2026-12-04）",
	"Rope が移動元・移動先・利用側の使われていない import を消すことは受け入れ、外から使われているもの（再エクスポート）は F-04 で止め、移動の結果として当然消えるもの（移動元のモジュールそのものの import、移したシンボルの import、移したシンボルだけが使っていた import）以外は `IMPORT_REMOVED` の警告で示す（副作用のための import の消失を利用者がプレビューで見られるように。タスク担当、2026-12-04。仕様レビュー round 1 と round 2 の P2 を受けて利用側と移動先にも広げた）",
	"移動先がすでに移動元からそのシンボルを名前で import している文（本体の直下）は、Rope に任せず前処理でその別名を除く（文に別名がそれだけなら文を消す）。Rope 1.16 は変数のときにその文を消さないため（実装担当の再現を受けた仕様の変更。推奨の案をタスク担当が採った、2026-12-04）",
	"定義の文の行に `;` でほかの文がある移動は止める。Rope はその行ごと移すため（実装担当の再現を受けた仕様の変更、2026-12-04）",
	"move-symbol の `symbol` は、トップレベルの名前1つだけ。クラスのメンバーの移動は Rope の `MoveMethod` の別の意味になり、epic-00003 R-04 の範囲（トップレベル）の外（タスク担当、2026-12-04）",
]
