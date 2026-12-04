package spec

// 設計（Issue）。epic-00003 の design.cue の D-01、D-03（move-file の部分）、D-04 を、この Issue の範囲で具体化する。
// 契約（要求・応答・ChangePlan・誤りの code・「存在」の規則）は epic-00002 の D-02、D-03、D-09 と iss-00007 の D-02 のとおりで、ここでは変えない。
// 部品の名前と責務は iss-00008 の design.cue の D-01〜D-08 に従い、足すものだけを書く。

goals: [
	"iss-00008 の影の作業コピー（`workspace.build_plan`）、ResourceEvent、ChangePlan への変換、Rope の Project の開き方を、作り直さずに使う",
	"Rope の型は `engine.py` の外に出さず、move-file の流れは `operations.py`、パスの規則は Rope を import しない部品に置く",
]

current: "バックエンドは move-file に `INVALID_REQUEST`（`operation_not_implemented`）を返す。統合核の `move-file --language python` は、その誤りで止まる。"
target:  "move-file が、モジュールとパッケージの移動・改名の ChangePlan を返し、統合核の CLI からプレビューと `apply` ができる。"

design: {
	"D-01": {
		title: "部品の構成（足すものと変えるもの）"
		text: """
			| モジュール | この Issue で足す・変える責務 |
			|---|---|
			| `protocol.py` | move-file の `args`（ちょうど `{from, to}`、空でない文字列）を受け付ける。`operation_not_implemented` は move-symbol だけに残す（D-02） |
			| `movefile.py`（新規） | Rope を import しない、move-file のパスの規則: 要求の検証、移動先の存在（epic-00002 D-02 の規則の小さな写し）、source folder とモジュール名、新しいディレクトリと `__init__.py`、手順の順、`leftover_patterns`、移動の後の import の事後の検査（D-03、D-04、D-08） |
			| `workspace.py` | `build_plan` に、影に写す集合を広げる引数（移動するパッケージのディレクトリの下の、Python 以外の通常のファイル）と、そこでシンボリックリンクを見つけたら止める扱いを足す。今の呼び出し（rename-symbol）の振る舞いは変えない（D-06） |
			| `engine.py` | `ProjectSession` に、フォルダーの作成、モジュール・パッケージの改名（`Rename`、offset なし）、移動（`MoveModule`）、外を指す相対 import の絶対 import への書き換え（`ImportOrganizer` の部品を filter つきで）を足す。どれも変更を影に適用し、ResourceEvent の列と警告を返す（D-05） |
			| `operations.py` | `move_file(request, cwd)` の流れ（D-05）。rename-symbol の流れは変えない |
			| `protocol.py` の操作の振り分け | `move-file` を `operations.move_file` に渡す |

			- import の制約（iss-00008 の T-03）は変えない。`movefile.py` は標準ライブラリと `sem_refactor.backends` の下だけを import する。
			- 統合核（`src/sem_refactor/` の `backends` 以外）は変えない。`backend.py` の Python の起動の登録は済んでいる。
			"""
		satisfies: ["R-01", "R-02", "R-03"]
	}
	"D-02": {
		title: "要求の受け付け（`protocol.py`）"
		text: """
			- `operation` が `move-file` のとき、`args` の鍵はちょうど `from` と `to`、値は空でない文字列（違えば `INVALID_REQUEST`、`details.field` は `args`。今の検証と同じ形）。
			- `move-symbol` は今までどおり `INVALID_REQUEST`（`details.reason` は `operation_not_implemented`）。
			- `options`、`root`、`started_at_ns`、作業ディレクトリの検証、応答の書き出し、例外の写しは iss-00008 の D-02 のまま。
			"""
		satisfies: ["R-01"]
	}
	"D-03": {
		title: "パスとモジュール名の規則（`movefile.py`）"
		text: """
			入力は root（実パス）、`from`、`to`、D-03（iss-00008）の source folders の列。次の順に確かめ、最初に当たった誤りを返す（どれも影を作る前、Rope を開く前）。

			1. `from` の種類: root から `lstat` で（途中のシンボリックリンクをたどらずに。iss-00008 の `workspace.source_lstat` と同じ開き方）たどる。ない → `INVALID_REQUEST`（`source_not_found`）。
			   シンボリックリンク・通常のファイルでもディレクトリでもない → `UNSUPPORTED_TARGET`（`not_a_module`）。
			   ファイル: 名前が `__init__.py` → `UNSUPPORTED_TARGET`（`init_module`）。拡張子が `.py` でない（`.pyi` を含む）→ `UNSUPPORTED_TARGET`（`not_a_module`）。
			   ディレクトリ: source folder のどれかと同じ → `UNSUPPORTED_TARGET`（`source_folder`）。中に `__init__.py` の通常のファイルがない → `UNSUPPORTED_TARGET`（`namespace_package`）。
			2. `to == from` → `INVALID_REQUEST`（`same_path`）。ディレクトリで、`to` が `from` の下 → `INVALID_REQUEST`（`destination_inside_source`）。
			3. source folder: `from` と `to` のそれぞれについて、それを含む（下にある）最も深い source folder を選ぶ（root 自身 `"."` はすべてを含む）。ない → `UNSUPPORTED_TARGET`（`outside_source_folders`、`details.path`）。
			   ただし `from` がディレクトリのときは、`from` 自身と同じ source folder は含むものに数えない（手順1で止まっている）。
			4. モジュール名: `to` の、その source folder からの相対の各部分（ファイルなら最後の部分から `.py` を除いたもの）が `str.isidentifier()` で、`keyword.iskeyword` でないこと。
			   ファイルの `from` で `to` が `.py` で終わらない、または部分がモジュール名でない → `INVALID_REQUEST`（`details.field` は `to`、`details.reason` は `not_a_module_path`）。
			   `to` の名前が `__init__.py` → `UNSUPPORTED_TARGET`（`init_module`）。
			5. 存在（F-01）: epic-00002 D-02 の規則で `to` を確かめる。`to` そのものを `lstat` し、あれば存在する。ただし、名前を `casefold` で畳んで `from` と同じで、`os.path.samestat` が `from` と同じなら、大文字・小文字だけの改名として存在しない。
			   `to` そのものがなければ、root から親へ向かう途中の各階層を `lstat` し、ディレクトリでないもの（シンボリックリンクはたどった先がディレクトリでないもの）があれば存在する。
			   大文字・小文字を区別しないファイルシステムでは、`lstat` がその区別をせずに見つけるので、畳んだ名前の規則は `lstat` が満たす（統合核の `fsrules.destination_exists` と同じ結果。コードは共有しない）。
			   存在すれば `DESTINATION_EXISTS`（`details.path` は `to`）。
			6. 新しいディレクトリ: `to` の親から上へ、root に `lstat` で存在しないディレクトリの列を作る（root に近い順）。そのうち、手順3の `to` の source folder より下のもの（source folder 自身を除く）が、`__init__.py` を作る先になる（R-02、requirement の decisions）。

			手順の順（D-05 が使う）: `from` の親を P、名前を a（ファイルは `.py` を除いた幹）、`to` の親を Q、名前を b とする。
			- P == Q: 改名だけ。
			- P != Q で a == b: 移動だけ。
			- P != Q で a != b: 移動と改名の組み合わせ。途中の場所は「移動してから改名」なら `Q/<from の名前>`、「改名してから移動」なら `P/<to の名前>`。
			  前者が手順5の規則で存在しなければ前者、存在して後者が存在しなければ後者、どちらも存在すれば `DESTINATION_EXISTS`（`details.reason` は `intermediate_exists`、`details.path` は前者の途中の場所）。
			"""
		satisfies: ["R-01", "R-02", "F-01", "F-02"]
	}
	"D-04": {
		title: "`leftover_patterns`（`movefile.py`）"
		text: """
			`from` を含む最も深い source folder（D-03 の手順3）からの相対パスから作る。ファイルは `.py` を除く。
			- ドット区切り: 各部分を `.` でつなぐ（`pkg/a.py` → `pkg.a`、`pkg/sub` → `pkg.sub`）。
			- スラッシュ区切り: 各部分を `/` でつなぐ（`pkg/a`、`pkg/sub`）。
			この順の2つを返す。部分が1つ（source folder の直下の `a.py`）なら、ドット区切りとスラッシュ区切りが同じ `a` になるので1つだけ返す。
			統合核は部分文字列で照合するので、新しい名前が旧名で始まる（`pkg.a` → `pkg.alpha`）と、新しい import も警告に出る（risks）。
			"""
		satisfies: ["R-04"]
	}
	"D-05": {
		title: "move-file の流れ（`operations.py`）と Rope の使い方（`engine.py`）"
		text: """
			1. iss-00008 の D-03 で環境を解決し、版を確かめる（F-03。rename-symbol と同じ順）。
			2. D-03 のパスの規則を当てる（影の前）。
			3. `workspace.build_plan` で影を作る。`from` がディレクトリなら、D-06 の「写す集合を広げる」引数に `from` を渡す。
			4. 影の中で（操作の関数の中で）:
			   a. `from` が影にない（ファイル）、または `from/__init__.py` が影にない（ディレクトリ）→ `UNSUPPORTED_TARGET`（`not_in_listing`）。
			      移動（P != Q）のときは、Rope が正しいモジュール名を作れること（F-02）を影で確かめる。S を Q を含む source folder（D-03 の手順3）とする。
			      Q == S → `destination_not_in_package`（`details.path` は Q）。S より下で Q まで（Q を含む）の各ディレクトリ D が、D-03 の手順6の新しいディレクトリでなく、影に `D/__init__.py` がない → `destination_not_in_package`（`details.path` は D）。
			      P を含む source folder を S' とし、P != S' なら、S' より下で P まで（P を含む）の各ディレクトリに影の `__init__.py` がない → `source_not_in_package`。
			      S または（P != S' のとき）S' の影に `__init__.py` がある（root の `"."` では root の直下）→ `source_folder_is_package`。
			      これで、Q が既存なら Q と祖先は影にもあり（`__init__.py` を写しているので）、Rope の `MoveModule` が Q を既存のフォルダーとして扱う（Q の名前のファイルへの移動にならない）。
			   b. `engine.open_project` で Project を開く（iss-00008 の D-06 の設定のまま）。
			   c. 移動（P != Q）があるとき: D-03 の手順6の新しいディレクトリを、影の上で Rope のフォルダーとして作る（ディレクトリは ChangePlan に入らない）。`__init__.py` を作る先には、`ProjectSession.create_file` で空の `__init__.py` を作る（`create` の ResourceEvent になる）。
			   d. `from` がディレクトリで、移動（P != Q）があるとき: パッケージの中の各 Python のモジュールについて、Rope の `ImportTools.relatives_to_absolutes(pymodule, import_filter=...)` を、
			      「`from ... import` で level が1以上、かつ解決した先のリソースがパッケージの外（パッケージのフォルダーそのものでも、その下でもない）」の文だけを選ぶ filter で計算し、
			      内容が変わったものを `ChangeContents` の変更として影に適用する（解決できない文は選ばない）。
			   e. D-03 の手順の順に、`MoveModule(project, resource).get_changes(<Q のフォルダー>)` と `Rename(project, resource, None).get_changes(<新しい名前>, unsure=...)` を計算し、それぞれ影に適用する（2つ目は1つ目の適用の後の影から計算する）。
			      改名の新しい名前は、ファイルは `.py` を除いた幹、ディレクトリはその名前。`unsure` は rename-symbol と同じく、書き換えずに `UNSURE_REFERENCE` の警告にする。
			      `Rename` がモジュールの改名で `MoveResource` 以外のリソースの変更を出しても、そのまま適用する（rename-symbol のような `MoveResource` の除外はしない）。
			   f. D-08 の事後の検査を、適用の後の影に行う（誤りなら `UNSUPPORTED_TARGET` で止まる）。
			   g. 適用した変更の ResourceEvent の列（c〜e の順）と警告を返す。iss-00008 の `apply_changes` が、`ChangeSet` を走査してフォルダーの移動をファイルに展開する。
			5. `build_plan` が ChangePlan に変換し、BACKEND_RACE を確かめる（iss-00008 の D-04 のまま）。
			6. 応答の `plan` は、変換の結果に、`warnings`（UNSURE_REFERENCE、D-06 の IGNORED_FILES_NOT_MOVED の順）、`conflicts`（空）、`leftover_patterns`（D-04）、`engine`（rename-symbol と同じ）を足す。

			Rope の例外の写し（`ModuleSyntaxError` → `UNSUPPORTED_SYNTAX`、ほか → `ENGINE_ERROR`）は iss-00008 の D-06 と同じ部品を通す。`MoveModule` の `RefactoringError`（例: 名前空間パッケージ）は D-03 で先に止めるが、残れば `ENGINE_ERROR`。
			Rope の型（`Resource`、`ChangeSet`、`PyModule`）は `engine.py` の外に出さず、`ProjectSession` の新しい公開の関数は、相対パスの文字列と `ResourceEvent`・警告の列だけを受け渡す。
			"""
		satisfies: ["R-01", "R-02", "R-03", "F-03"]
	}
	"D-06": {
		title: "影に写す集合を広げる（`workspace.py`）"
		text: """
			`build_plan(..., include_tree: str | None = None)`（名前は実装の裁量）を足す。`None` なら今までどおり（rename-symbol）。
			値があれば、写す集合（iss-00008 の D-04 の手順1の一覧。Git の一覧、または既知の除外を除いて歩いた一覧）のうち、そのディレクトリの下にある Python 以外のパスも写す。
			- その一覧のパスが、写す前の `lstat` でシンボリックリンクなら `UNSUPPORTED_TARGET`（`details.reason` は `symlink_in_package`、`details.path`）。通常のファイルでない・消えたものは今までどおり飛ばす。
			- 写したバイト列のハッシュは元の記録になり、Rope のフォルダーの移動で動けば `moves` と `base_hashes` に入る（内容は変わらないので `edits` に入らず、UTF-8 でなくてもよい）。BACKEND_RACE の確かめにも入る。
			- 移動しないファイルの警告（R-03）: 元の対象の `include_tree` の下を、シンボリックリンクをたどらずに歩き、写したパスに入らない通常のファイルとシンボリックリンク（Git が無視しているもの、Git の外の既知の除外の下のもの）を数える。
			  1つ以上あれば `{"code": "IGNORED_FILES_NOT_MOVED", "message": "<数> file(s) under <from> are not moved (e.g. <最大5件の相対パス>)", "path": <from>}` を `WorkspaceResult.warnings` の後ろに足す。
			Rope は Python 以外のファイルを読まず、`ignored_resources`（iss-00008 の D-06）にも当たらないので、フォルダーの移動で一緒に動く。
			"""
		satisfies: ["R-03", "F-02", "F-03"]
	}
	"D-08": {
		title: "移動の後の import の事後の検査（`movefile.py`）"
		text: """
			Rope を使わず、`ast` だけで行う（requirement F-04）。入力は、元の各 Python のファイルの相対パスと内容（影に写したもの）、ResourceEvent から分かる各ファイルの最終の場所と最終の内容、旧モジュールパスと新しいモジュールパス（D-04 と同じ作り方。新しいほうは `to` から）、source folders。
			- モジュールパスの求め方: ファイルを含む最も深い source folder からの相対パスの `.py`・`.pyi` を除き、`__init__` を除いて `.` でつなぐ（`symbols.qualified_name` と同じ考え方）。パッケージ（`__init__`）のファイルでは、そのパッケージ自身が相対 import の基準になる。
			- 相対の解決: level が L の `from <dots><m> import ...` は、ファイルのパッケージ（モジュールなら親、`__init__` ならそのパッケージ）から L-1 段上がり、`m` があれば足す。パッケージの段より多く上がるものは「解決できない」。
			- 文の列: `ast.walk` で、モジュールのすべての階層の `Import` と `ImportFrom` を集める。構文の誤りのファイルは、この検査では飛ばす（Rope がすでに `UNSUPPORTED_SYNTAX` にしているか、関わらないファイル）。
			- 写像: 名前 N が旧 O と同じなら新 W、`O.` で始まるなら `W.` に置き換え、それ以外は N のまま。
			- `import_not_rewritten`: 最終の内容の各文が指すパス（`import A.B` の `A.B`、`from M import n` の `M` と `M.n`。相対の `M` は最終の場所で解決）が O と同じか `O.` で始まり、かつ W と同じでも `W.` で始まるものでもない。大文字・小文字だけの改名でも、文字列のまま比べる。
			- `relative_import_not_rewritten`: 最終の内容の相対の各 `ImportFrom` について、最終の場所で解決できないか、解決した `M` が、そのファイルの元の内容・元の場所のすべての `ImportFrom`（絶対と、元の場所で解決できた相対）の `M` を写像で写した集合に入っていない。
			  ただし、元の内容・元の場所に、同じ level と `m` の相対の `ImportFrom` があり、それが元の場所でも解決できなかった（移動の前から壊れていた）なら、その文は止めない。新しく作った `__init__.py`（空）は対象にならない。
			- 最初に見つかった1件（ファイルの最終の場所の順、行の順）を `details` の `path` と `line` に入れ、ほかの件数を `details.count` に入れる。
			"""
		satisfies: ["F-04", "R-02", "R-03"]
	}
	"D-07": {
		title: "fixture と通しのテスト"
		text: """
			- `tests/fixtures/python/` に、iss-00008 と同じ形（対象の木、`pyproject.toml`、期待の木 `expected/`）の fixture を足す。move-file では移動と作成で木の形が変わるので、
			  `expected/` は「apply の後の対象の木のうち、`.git/` と `.venv/` を除くすべてのファイル」とする（変わったファイルだけではない）。
			- `move_module`: `src/pkg/` に、移動するモジュール（中に相対 import）、それを絶対 import・相対 import・`import ... as`・`from pkg import <モジュール>` で使うモジュール、
			  `importlib.import_module("pkg.<旧>")` と `mock.patch("pkg.<旧>.<クラス>")` を含むテストのようなモジュール（ファイル名に `test_` を付けない）と、外部 `.venv` の依存の import。
			  移動と改名の組み合わせで、移動先は新しいディレクトリ（`__init__.py` が作られる）。
			- `move_package`: `src/pkg/sub/`（`__init__.py`、中を指す相対 import、外を指す相対 import、中の絶対 import、`py.typed`、データファイル）と、それを外から使うモジュール。
			  テストが、Git の `.gitignore` で無視されるファイル（例: `src/pkg/sub/cache.tmp`）を Git の外で足し、移動と改名の組み合わせ（新しい親のディレクトリへ）を行う。
			- 通しのテストは iss-00008 の `test_python_integration.py` の形（一時の Git リポジトリ、`SEM_REFACTOR_STATE_DIR`、統合核の `cli.main`、偽のバックエンドを使わない）で、
			  プレビューの前後で対象の木が同じこと、`apply` の後に `.git/`・`.venv/`・意図した無視のファイルを除く対象の木が期待の木とパスとバイト列で一致すること、
			  `git status --porcelain --ignored` が意図した変更（移動元の削除、移動先・作成の追加、編集）と無視されるもの（`.venv/`、意図した無視のファイル）だけであること、
			  要約の警告（LEFTOVER_REFERENCE、IGNORED_FILES_NOT_MOVED）を確かめる。
			- バックエンドの単位のテストは、子プロセスのバックエンドに JSON を送るか、`movefile`・`operations`・`workspace` の関数を直接呼ぶ。Rope を import するのは `engine.py` を通す形だけにする（iss-00008 のテストの方針）。
			"""
		satisfies: ["R-02", "R-03", "R-04", "R-05"]
	}
}

compatibility: "契約（`sem-refactor.backend/v1`、`sem-refactor.changeplan/v1`）は変えない。統合核は変えない。rename-symbol と doctor の振る舞いは変わらない（`build_plan` の新しい引数は省略できる）。"

risks: [
	"Rope の `MoveModule` は、移動したモジュールの相対 import を絶対 import に書き換え、利用側の import の文の並びを変えることがある。fixture の期待の木で固定し、利用者はプレビューで確かめる",
	"統合核の残りの検出は部分文字列で照合するので、新しい名前が旧名で始まる（`pkg.a` → `pkg.alpha`）と、正しく書き換わった import も `LEFTOVER_REFERENCE` に出る（統合核の照合の改善は、この Issue の範囲外の提案）",
	"同じ名前のスタブ（`a.pyi`）は、`a.py` の移動で一緒に動かない（パッケージの移動では一緒に動く）。Phase 2",
	"大文字・小文字を区別しないファイルシステムでの大文字・小文字だけの改名は、存在の規則では通すが、通しのテストは Linux と macOS の CI の既定のファイルシステムに依る（単位のテストで規則を確かめる）",
	"文字列の中のモジュールパス（`importlib`、`mock.patch`）は書き換えず、`leftover_patterns` の警告で示すだけ",
]
