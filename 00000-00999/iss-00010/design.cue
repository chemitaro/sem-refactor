package spec

// 設計（Issue）。epic-00003 の design.cue の D-01、D-03（move-symbol の部分）、D-04 を、この Issue の範囲で具体化する。
// 契約（要求・応答・ChangePlan・誤りの code・「存在」の規則）は epic-00002 の D-02、D-03、D-09 と iss-00007 の D-02 のとおりで、ここでは変えない。
// 部品の名前と責務は iss-00008 の D-01〜D-08 と iss-00009 の D-01〜D-08 に従い、足すものだけを書く。

goals: [
	"iss-00008 の影の作業コピー（`workspace.build_plan`）、ResourceEvent、ChangePlan への変換、Rope の Project の開き方と、iss-00009 の source folder・パッケージの連なり・import の解決の部品を、作り直さずに使う",
	"Rope の型は `engine.py` の外に出さず、move-symbol の規則・前処理・事後の検査は Rope を import しない部品（`movesymbol.py`）に置き、単位のテストで直接確かめられるようにする",
]

current: "バックエンドは move-symbol に `INVALID_REQUEST`（`operation_not_implemented`）を返す。統合核の `move-symbol --language python` は、その誤りで止まる。"
target:  "move-symbol が、トップレベルのクラス・関数・変数の、既存・新しいモジュールへの移動の ChangePlan を返し、統合核の CLI からプレビューと `apply` ができる。"

design: {
	"D-01": {
		title: "部品の構成（足すものと変えるもの）"
		text: """
			| モジュール | この Issue で足す・変える責務 |
			|---|---|
			| `protocol.py` | move-symbol の `args`（ちょうど `{from, symbol, to}`、空でない文字列）を受け付け、`operations.move_symbol` に渡す。`operation_not_implemented` の分岐を消す（D-02） |
			| `movesymbol.py`（新規） | Rope を import しない、move-symbol の規則: 要求とパスの検証、シンボルの解決、移動先の同名、パッケージの連なり、スター import・`__all__`・`global`（D-03）、前処理の書き換え（D-05）、事後の検査と警告（D-06）、`leftover_patterns`（D-07） |
			| `movefile.py` | 共有したい部品（source folder の選び方、パッケージの連なり、`__init__.py` の有無、相対 import の解決 `_file_package`・`_from_module`）を、`movesymbol.py` から使える公開の名前にする（振る舞いは変えない。名前の付け方と置き場所は実装の裁量で、共有の小さなモジュールに移してもよい） |
			| `symbols.py` | トップレベルの束縛の集め方（`_bindings`）を `movesymbol.py` から使えるようにする（振る舞いは変えない） |
			| `engine.py` | `ProjectSession.move_global(path, offset, destination)`: `MoveGlobal` を作って `get_changes(<移動先のファイル>)` を計算し、影に適用して ResourceEvent の列を返す（D-04） |
			| `operations.py` | `move_symbol(request, cwd)` の流れ（D-04）。rename-symbol と move-file の流れは変えない |

			- import の制約（iss-00008 の T-03）は変えない。`movesymbol.py` は標準ライブラリと `sem_refactor.backends` の下だけを import する。
			- 統合核（`src/sem_refactor/` の `backends` 以外）は変えない。`backend.py` の Python の起動の登録は済んでいる。
			"""
		satisfies: ["R-01", "R-02", "R-03"]
	}
	"D-02": {
		title: "要求の受け付け（`protocol.py`）"
		text: """
			- `operation` が `move-symbol` のとき、`args` の鍵はちょうど `from`、`symbol`、`to`、値は空でない文字列（違えば `INVALID_REQUEST`、`details.field` は `args`。今の検証と同じ形）。
			- `operation` の受け付ける値に `move-symbol` を足し、`_execute` が `operations.move_symbol` を呼ぶ。
			- `options`、`root`、`started_at_ns`、作業ディレクトリの検証、応答の書き出し、例外の写しは iss-00008 の D-02 のまま。
			"""
		satisfies: ["R-01"]
	}
	"D-03": {
		title: "要求・パス・シンボルの規則（`movesymbol.py`。影の前と影の上）"
		text: """
			影を作る前（元の対象の上。Rope を開く前）に、次の順に確かめ、最初に当たった誤りを返す。

			1. `symbol`: `str.isidentifier()` で `keyword.iskeyword` でない（ドットを含めば識別子でない）。違えば `INVALID_REQUEST`（`details.field` は `symbol`）。
			2. `from`: iss-00009 と同じ `lstat` のたどり方（`workspace.source_lstat`）。ない → `INVALID_REQUEST`（`source_not_found`）。シンボリックリンク・通常のファイルでない・`.py` でない → `UNSUPPORTED_TARGET`（`not_a_module`）。名前が `__init__.py` → `init_module`。
			3. `to == from` → `INVALID_REQUEST`（`same_path`）。`to` が `.py` で終わらない → `INVALID_REQUEST`（`field` は `to`、`reason` は `not_a_module_path`）。名前が `__init__.py` → `UNSUPPORTED_TARGET`（`init_module`）。
			4. source folder: `from` と `to` のそれぞれを含む最も深い source folder（iss-00009 の `_containing_folder`）。ない → `outside_source_folders`。
			   `to` のその source folder からの各部分（最後は `.py` を除く）が識別子でキーワードでない。違えば `INVALID_REQUEST`（`not_a_module_path`）。
			5. `to` の有無: `source_lstat` で `to` をたどる。ある → 通常のファイルでなければ（シンボリックリンク、ディレクトリなど）`UNSUPPORTED_TARGET`（`not_a_module`）。
			   ない（`FileNotFoundError`）→ 親のディレクトリが `source_lstat` でディレクトリとしてあること。なければ（途中がファイル・シンボリックリンクの場合を含む）`UNSUPPORTED_TARGET`（`destination_parent_missing`）。
			6. 移動元の構文と束縛: `from` の内容を `ast.parse`（誤りは `UNSUPPORTED_SYNTAX`、`path`、`line`）。トップレベルの束縛（`symbols._bindings(module.body)` と同じ集め方、NFKC で比べる）のうち名前が `symbol` のもの:
			   0件 → `SYMBOL_NOT_FOUND`（candidates はクラス・関数・代入の名前、最大50）。2件以上 → `SYMBOL_AMBIGUOUS`（candidates は `{"line": ...}` の列）。
			   1件で、import → `UNSUPPORTED_TARGET`（`import`）。文が `module.body` の直下でない → `not_top_level`。
			   `ClassDef`、`FunctionDef`、`AsyncFunctionDef` は可。`Assign` は対象がちょうど1つの `Name`、`AnnAssign` は対象が `Name` で値があるときだけ可。それ以外 → `unsupported_assignment`。
			   定義の文の行の範囲（装飾子があれば最初の装飾子の行から、`end_lineno` まで）に、`module.body` のほかの文の行（`lineno` から `end_lineno`）が重なる → `shared_line`（`details.line` は重なった文の `lineno`）。Rope 1.16 は行の単位で移すため。
			   移動元のどこかの `ast.Global` の名前に `symbol` がある → `global_statement`。
			   移動元のトップレベルの `__all__` への代入（`Assign`・`AnnAssign` の値、`AugAssign` の `+=` の値）がリスト・タプルで、その文字列の要素に `symbol` がある → `listed_in_all`。
			7. 移動先の同名（F-02）: `to` があれば内容を `ast.parse`（誤りは `UNSUPPORTED_SYNTAX`）。トップレベルの束縛のうち名前が `symbol` のものから、`module.body` の直下の `ImportFrom` で、`_from_module`（`to` の場所で解決）が移動元のモジュール名 S と同じで、その別名の `name` が `symbol`、`asname` が `None` か `symbol` のものを除き、残れば `DESTINATION_EXISTS`（`path` は `to`、`symbol`、`line` は最初の件）。

			影の上（`build_plan` の操作の関数の中。Rope を開く前）で確かめる:
			8. `from`、ある `to` が影にない → `UNSUPPORTED_TARGET`（`not_in_listing`）。
			9. パッケージの連なり（Rope 1.16 の `libutils.modname` が正しい名前を作れること。iss-00009 の `check_listing` と同じ考え方）: 移動元の親 P と移動先の親 Q のそれぞれについて、それを含む source folder を F とし、
			   F より下で P（Q）まで（P、Q を含む）の各ディレクトリに影の `__init__.py` がなければ `source_not_in_package`（`destination_not_in_package`）、`details.path` はそのディレクトリ。P、Q が F そのものなら連なりは空で通る。
			   F の影に `__init__.py` がある（`"."` では root の直下）→ `source_folder_is_package`（`details.path` は F）。
			10. スター import: 移動元と移動先を除く影の各 Python のファイルの、すべての階層の `ImportFrom` で、`_from_module` が S で、名前に `*` があるもの → `UNSUPPORTED_TARGET`（`star_import`、`path`、`line`）。構文の誤りのファイルは飛ばす。

			モジュール名: ファイルを含む最も深い source folder からの相対パスの `.py` を除き `.` でつなぐ（S は `from` から、移動先のモジュール名 D は `to` から）。`symbols.qualified_name` と同じ考え方。
			"""
		satisfies: ["R-01", "F-01", "F-02", "F-03", "F-05"]
	}
	"D-04": {
		title: "move-symbol の流れ（`operations.py`）と Rope の使い方（`engine.py`）"
		text: """
			1. iss-00008 の D-03 で環境を解決し、版を確かめる（F-05。rename-symbol と同じ順）。
			2. D-03 の手順1〜7（影の前）。
			3. `workspace.build_plan` で影を作る（`include_tree` なし）。
			4. 影の中で（操作の関数の中で）:
			   a. D-03 の手順8〜10。元の各 Python のファイルの相対パスと内容を記録する（事後の検査の「元」。move-file と同じく影を歩いて読む）。
			   b. `engine.open_project` で Project を開く（iss-00008 の D-06 の設定のまま）。
			   c. `to` がなければ、`ProjectSession.create_file(to)` で空のモジュールを作る（`create` の ResourceEvent。親のディレクトリが影になければ、先に `create_folder` で作る。ディレクトリは ChangePlan に入らない）。
			   d. 前処理（D-05）: 書き換えた各ファイルの内容を、`ProjectSession.changes()` の `edit` に入れて `apply_changes` で影に適用する（変更がなければ何もしない）。
			   e. `ProjectSession.move_global(from, offset, to)`: offset は D-03 の手順6の束縛の位置（`symbols.SymbolLocation.offset`。クラス・関数は名前の字句の位置）。
			      `rope.refactor.move.MoveGlobal(project, resource, offset)` を作り（`create_move` が `MoveGlobal` 以外を返す場合を避けるため直接作る）、`get_changes(<to のファイル>)` を計算して影に適用する。
			      計算の間だけ `project.prefs` の `imports.preferred_import_style` を `"from-global"` にし、終われば元に戻す（ほかの操作の出力を変えない）。
			   f. 事後の検査（D-06）を、適用の後の影に行う（誤りなら `UNSUPPORTED_TARGET` で止まる）。警告を作る。
			   g. 適用した変更の ResourceEvent の列（c〜e の順）と警告を返す。
			5. `build_plan` が ChangePlan に変換し、BACKEND_RACE を確かめる（iss-00008 の D-04 のまま）。新しいモジュールは `create` の後に Rope が内容を書くので、`creates` の `content` は最終の内容になる。
			6. 応答の `plan` は、変換の結果に、`warnings`（D-06 の `IMPORT_REMOVED`）、`conflicts`（空）、`leftover_patterns`（D-07）、`engine`（rename-symbol と同じ）を足す。

			Rope の例外の写し（`ModuleSyntaxError` → `UNSUPPORTED_SYNTAX`、ほか → `ENGINE_ERROR`）は iss-00008 の D-06 と同じ部品を通す。
			Rope の型（`Resource`、`ChangeSet`）は `engine.py` の外に出さず、`move_global` は相対パスの文字列と offset を受け、`ResourceEvent` の列を返す。
			"""
		satisfies: ["R-01", "R-02", "R-03", "F-05"]
	}
	"D-05": {
		title: "前処理: 名前で import する文の書き換え（`movesymbol.py`）"
		text: """
			入力は、影の各 Python のファイルの相対パスと内容（バイト列）、S、D、`symbol`、source folders。出力は、変わったファイルの新しい内容。Rope を使わず `ast` と `tokenize` で行う。

			- 対象のファイル: 移動元（`from`）と移動先（`to`）を除くすべて。構文の誤りのファイルは飛ばす（関わるなら Rope が `UNSUPPORTED_SYNTAX` にする）。
			- 対象の文: `ast.walk` で見つかるすべての階層の `ImportFrom` で、`_from_module(node, <そのファイルのパッケージ>)` が S と同じで、別名のどれかの `name` が `symbol` のもの。
			- 新しいモジュールの書き方 M': 元の文が絶対（level 0）なら D。相対（level L）なら、そのファイルのパッケージから L-1 段上がった基準 B（`_from_module` と同じ計算の `m` を除いた部分）を求め、D が B の下（`B.` で始まる）なら `"." * L + D[len(B)+1:]`、そうでなければ D（絶対）。
			- 書き換え: 文の範囲（`lineno`・`col_offset` から `end_lineno`・`end_col_offset`。列は UTF-8 のバイトの位置）を置き換える。
			  - 別名がすべて `symbol` のもの: `from <M'> import <別名の列>`（`name as asname` の形を保つ）の1文。
			  - ほかの名前もあるもの: `from <元の書き方のモジュール> import <残りの別名の列>` と `from <M'> import <symbol の別名の列>` の2文を、改行と、元の文の最初の行の行頭の空白でつなぐ。
			    元の書き方のモジュールは `"." * level + (module or "")`。別名の列は `, ` でつなぎ、括弧を使わない1行にする。
			  - 次の形は書き換えずに `UNSUPPORTED_TARGET`（`import_not_rewritable`、`path`、`line`）: 2文にする文で、最初の行の文の前に空白以外がある（`;` の後ろなど）、または最後の行の文の後に空白とコメント以外がある。文の範囲の中にコメントの字句がある（括弧の中のコメントを失わないため）。
			  - 1つのファイルの複数の文は、後ろの文から置き換える。
			- 移動先（`to`）がすでにあるとき: その `module.body` の直下の `ImportFrom` で、`_from_module` が S（相対・絶対を問わない）で、別名に `name` が `symbol`（`asname` が `None` か `symbol`）を含むものから、その別名を除く。
			  別名がそれだけの文は消す（文の範囲を消し、文の行がほかに空白とコメント以外を持たなければ、その行を改行ごと消す）。ほかの名前もある文は `from <元の書き方のモジュール> import <残りの別名の列>` の1文に置き換える。
			  範囲の置き換えと `import_not_rewritable` の規則は上と同じ（文の範囲の中にコメントがある、文の前・後に `;` などのほかの文がある、なら止める）。
			  Rope 1.16 の `MoveGlobal` は、移動先の移動元からの import を、文のモジュールの名前が S と一致し、かつ（クラス・関数のとき）未使用になったものだけ消し、相対の文と、変数の import は残す（仕様レビュー round 1 の P2 と、実装担当の再現。2026-12-04）。
			  関数の中などのものは除かず、残れば D-06 の `import_not_rewritten` で止まる。
			- 前処理の後、書き換えた文は D の `symbol` を指す（移動の前の影では D にまだ定義がないが、Rope の `MoveGlobal` はその文を旧のシンボルの出現と見なさず、触らない。タスク担当が Rope 1.16 で確かめた）。
			"""
		satisfies: ["R-02", "R-04", "F-03"]
	}
	"D-06": {
		title: "事後の検査と警告（`movesymbol.py`）"
		text: """
			Rope を使わず、`ast` だけで行う（requirement F-04）。入力は、元の各 Python のファイルの相対パスと内容（D-04 の手順4a の記録）、前処理の後で Rope の計算の前の各 Python のファイルの内容（「Rope の前」）、最終の各 Python のファイルの相対パスと内容（影。新しいモジュールを含む）、S、D、`symbol`、`from`、`to`、source folders。
			ファイルは移動しないので、元と最終は同じ相対パスで対応する。構文の誤りの最終のファイルは、この検査では飛ばす。

			- 名前の束縛の集め方（ファイルごと、すべての階層）: `import S`（別名なし）は名前の列 `S` そのもの（ドットつき）、`import S as x` は `x`、`from P import m [as y]` で `P + "." + m` が S のものは `y` か `m`（相対の `P` は `_from_module` で解決）。これらを「S に束縛した名前」とする。
			- `import_not_rewritten`: 最終の各ファイル（移動元を含む）の、すべての階層の `ImportFrom` で、解決したモジュールが S で、別名の `name` が `symbol` のもの。
			- `reference_not_rewritten`: 移動元以外の最終の各ファイルで、`ast.Attribute` の `attr` が `symbol` で、その `value` を `.` でつないだ名前（`Name` と `Attribute` だけの連なり）が、そのファイルの S に束縛した名前のどれかと同じもの。
			- `move_incomplete`: 最終の移動元のトップレベルの束縛（D-03 の集め方）に、import でない `symbol` が残る、または最終の移動先のトップレベルの、import でない `symbol` の束縛がちょうど1つでない。
			- `circular_import`: 「A が B をトップレベルで import する」を、A の `module.body` から関数・クラスの本体と `if TYPE_CHECKING:`・`if typing.TYPE_CHECKING:` の本体を除いて集めた `Import`・`ImportFrom` に、B（`import B`、`import B as x`、`from B import ...`、`from <B の親> import <B の最後の部分>`。相対は解決して）を指すものがある、とする。
			  最終の移動元が D を、最終の移動先が S を、ともにトップレベルで import し、かつ元の内容でそうでなかった（移動先が新しいときは元を空とする）なら止める。`line` は移動先の側の文。
			- `destination_name_collision`: 最終の移動先のトップレベルの束縛の名前ごとの数が2以上で、元の移動先での数が1以下のもの。`line` は2つ目の束縛。
			- `import_removed_in_use`: 各ファイル F（移動元、既存の移動先、利用側。新しい移動先は Rope の前に import がないので当たらない。モジュール名 M_F）について、Rope の前の内容のトップレベル（`module.body` から関数・クラスの本体を除いた階層）の import の束縛の名前のうち、最終の内容のトップレベルの束縛にない名前 N を「消えた名前」とする。
			  F 以外の最終のファイルに、M_F から N を名前で import する文（すべての階層。解決したモジュールが M_F、別名の `name` が N）か、M_F に束縛した名前を通した `<名前>.N` の参照があれば止める。`path` は参照したファイル。
			  M_F に束縛した名前の集め方は、上の「S に束縛した名前」の S を M_F に置き換えたもの。
			- 最初に見つかった1件（上の順の理由ごとに、ファイルの相対パスの順、行の順）を `details` の `reason`、`path`、`line` に入れ、ほかの件数（すべての理由の合計から1を引いた数）を `details.count` に入れる。
			- 警告 `IMPORT_REMOVED`: `import_removed_in_use` で止めなかった消えた名前 N（ファイル F）のうち、次の当然消えるものを除いたものについて、
			  `{"code": "IMPORT_REMOVED", "message": "Rope removed the unused import of <N> from <F>", "path": <F>}` を、F の相対パスの順、N の名前の順に足す（行は、前処理の前後で変わりうるので入れない）。
			  除くもの: S そのものを束縛する import（`import S`、`import S as x`、`from <S の親> import <S の最後の部分>`。`import S` が束縛する先頭の名前を含む）、`symbol` を名前で import する文、F が移動元のとき、元の移動元で移すシンボルの定義の文の中で使われていた名前（`ast.walk` の `Name` の `id`、`Attribute` の連なりの先頭）。
			"""
		satisfies: ["F-04", "R-02", "R-04"]
	}
	"D-07": {
		title: "`leftover_patterns`（`movesymbol.py` または `operations.py`）"
		text: """
			`symbols.qualified_name(from, source_folders, symbol)` の1つ（`pkg.a.Foo`）を返す。
			統合核は部分文字列で照合するので、`mock.patch("pkg.a.Foo")` や `"pkg.a.Foo"` の文字列が警告に出る。前処理と Rope の後の import の文（`from pkg.b import Foo`）は、この文字列を含まない。
			"""
		satisfies: ["R-05"]
	}
	"D-08": {
		title: "fixture と通しのテスト"
		text: """
			- `tests/fixtures/python/move_symbol/` に、iss-00009 と同じ形（対象の木、`pyproject.toml`、`.gitignore`、`venv_template`）の fixture を1つ置き、場合ごとの期待の木を `expected_<場合>/`（`apply` の後の対象の木のうち `.git/` と `.venv/` を除くすべてのファイル）に置く。
			- 対象の木（`src/` レイアウト、`src/pkg/` は通常のパッケージ）:
			  - `src/pkg/models.py`（移動元）: クラス `Widget`（装飾子とコメントを持ち、移動元が import している別のモジュール `src/pkg/base.py` の名前と外部 `.venv` の依存を使う。移動元自身の関数・定数は使わない）、関数 `build`（`Widget` を使う。移動元に残れば移動元が移動先から `Widget` を import する）、変数 `LIMIT = 10`（注釈つきでもよい）、使われていない import 1つ（`IMPORT_REMOVED` の確かめ）。
			  - `src/pkg/__init__.py`: 相対の再エクスポート `from .models import Widget`。`src/pkg/api.py`: 絶対の再エクスポート `from pkg.models import Widget`（と `__all__`）。
			  - 利用側: 絶対の名前の import、相対の名前の import、別名、関数の中の import、複数の名前の文、`import pkg.models` の属性参照、`from pkg import models` の属性参照、`import pkg.models as m` の属性参照、`from pkg import Widget`（再エクスポートの利用）。
			  - `src/pkg/helpers.py`（既存の移動先）: ほかの定義を持つモジュール。
			  - `mock.patch("pkg.models.Widget")` を含むテストのようなモジュール（ファイル名に `test_` を付けない）。
			- 場合（それぞれ別の一時のリポジトリで実行）: `class_existing`（`Widget` → `src/pkg/helpers.py`）、`class_new`（`Widget` → `src/pkg/widgets.py`）、`function_new`（`build` → `src/pkg/builders.py`）、`variable_existing`（`LIMIT` → `src/pkg/helpers.py`）、`variable_new`（`LIMIT` → `src/pkg/settings.py`）。
			  これで、どの場合も移動先は移動元を import せず（`Widget` が使う名前は `base.py` から入る）、循環 import にならない。細部（名前、行の並び）は実装の裁量で、どの場合も F-04 で止まらず通ること。
			- 通しのテストは iss-00009 の `test_python_integration.py` の形（一時の Git リポジトリ、`SEM_REFACTOR_STATE_DIR`、統合核の `cli.main`、偽のバックエンドを使わない）で、
			  プレビューの前後で対象の木が同じこと、`apply` の後に `.git/`・`.venv/` を除く対象の木が期待の木とパスとバイト列で一致すること、
			  `git status --porcelain --ignored` が意図した変更（編集、作成）と `.venv/` だけであること、要約の警告（`LEFTOVER_REFERENCE`、`IMPORT_REMOVED`）を確かめる。
			  さらに `apply` の後の木で、子プロセスの Python（`sys.executable -I -B`、`PYTHONPATH` を `src` と fixture の `.venv` の site-packages、作業ディレクトリは一時ディレクトリ）が利用側のモジュールを import し、移したシンボルを使えることを確かめる（R-02、R-04）。
			- 単位のテストは、子プロセスのバックエンドに JSON を送るか、`movesymbol`・`operations` の関数を直接呼ぶ。Rope を import するのは `engine.py` を通す形だけにする（iss-00008 のテストの方針）。
			"""
		satisfies: ["R-02", "R-03", "R-04", "R-05", "R-06"]
	}
}

compatibility: "契約（`sem-refactor.backend/v1`、`sem-refactor.changeplan/v1`）は変えない。統合核は変えない。rename-symbol、move-file、doctor の振る舞いは変わらない（共有の部品は名前を公開するだけで、Rope の import の形の設定は move-symbol の計算の間だけ）。"

risks: [
	"Rope の `MoveGlobal` は、移動先に移したシンボルを import の直後に空行2つで入れ、後ろのコードとの空行を詰め、移動元の空行を残すことがある。fixture の期待の木で固定し、利用者はプレビューで確かめる",
	"Rope は移動元のモジュールの使われていない import をすべてと、移動先と利用側の移動元からの使われていない import を消す。副作用のための import の消失は `IMPORT_REMOVED` の警告で示し、外から使われているものは止める",
	"Rope が利用側に `from D import <symbol>` を足すとき、そのファイルに同じ名前の別のものがあると隠す。移動先の衝突（F-02、`destination_name_collision`）は止めるが、利用側の衝突は確かめない（Phase 2 の提案）",
	"`if`・`try` の中の条件つきの import の文も前処理で書き換えるので、`try: from pkg.a import Foo except ImportError:` の代わりの経路も移動先を指す。意図した書き換えとみなす",
	"文字列の中の参照（`importlib`、`mock.patch`、`__all__` の文字列、`getattr`）は書き換えず、`leftover_patterns` の警告で示すだけ（`__all__` の素の名前は修飾名を含まないので警告に出ない。移動元の `__all__` は F-03 で止める）",
	"同じ名前のスタブ（`a.pyi`）は更新しない。Phase 2",
]
