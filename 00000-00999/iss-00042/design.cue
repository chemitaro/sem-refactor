package spec

// 設計（Issue）。親の epic-00041 design D-01〜D-03 を具体化する。CLI の封筒と終了コードは変えない。

goals: [
	"Python の move-file の差分を、移すモジュールのパスの置き換えだけにする",
	"エスケープしたドットの形の古い名前を、残りの参照の警告に出す",
	"実使用で詰まった点と Rope の問題を、利用者とエージェントに届ける",
]

current: """
	- `backends/python/engine.py` の `_project()` は Rope の `Project` を `pull_imports_to_top` を指定せずに作る（既定 True）。`ProjectSession.move_module`（`MoveModule.get_changes`）、`rename_module`（`_rename` の `Rename.get_changes`、location なし）、`preserve_package_imports`（`ImportTools.relatives_to_absolutes`）が、Rope の `ModuleImports.get_changed_source()` を通る。
	- `move_global` は `prefs.imports.preferred_import_style` を try/finally で一時的に変えて戻す（同じ形の前例）。
	- `leftover.py` の `_matcher(pattern)` は、`/` を含む名前は部分文字列、そのほかは `re.escape(pattern)` の両端に識別子の境界を付けた正規表現で照合する。
	"""

target: """
	- move-file の3つの Rope の呼び出しは、`pull_imports_to_top=False` の間に行い、終わったら元に戻す。
	- `_matcher` は、`/` を含まない名前の `.` を、`.`・`\\+.`・`[.]` のいずれかに当てる。
	- README と SKILL.md と docs/reference.md が新しい説明を持つ。
	"""

design: {
	"D-01": {
		title: "move-file の間だけ import をその場で書き換える（`engine.py`）"
		text: """
			- `ProjectSession` に、`self._project.prefs.pull_imports_to_top` を False にし、`finally` で元の値に戻す context manager（例 `_imports_in_place()`）を足す。
			- `move_module` と `preserve_package_imports` は、変更の計算（`get_changes`、`relatives_to_absolutes`）と適用（`apply_changes`）をこの中で行う。`rename_module` は `_rename` の呼び出しをこの中で行う（`rename`（シンボルの改名）の経路は変えない）。`move_global` と `create_file`、`apply_changes` 単独の呼び出しは変えない。
			- 適用（`project.do`）が設定を読まないとしても、計算と適用を同じ範囲に入れて、設定の範囲を呼び出しの単位にそろえる。
			- テスト（`tests/test_python_move_file.py` に足す。既存の `move_request` と `put` と `run_python_backend` を使う）:
			  (a) モジュールの移動: `env.py` に、`import sys`、`from os import path`、空行、`sys.path.insert(0, path.dirname(__file__))`、`FLAG = 1`、空行、`from pkg.old.rec import X  # noqa`、`from pkg.old.rec import (  # keep` ＋ `    Z,` ＋ `)`、`import pkg.old.rec  # noqa: E402`、`from pkg.keep import Y`、空行、`print(X, Y, Z, pkg.old.rec)` を置き、`pkg/old/rec.py`（`X`、`Z` を定義）を `pkg/new/rec.py` へ移す（`pkg/new/__init__.py` は既存）。backend の応答の `env.py` の新しい内容が、元の内容の `pkg.old.rec` をすべて `pkg.new.rec` に置き換えたものとバイトで一致する（タスク担当が D-01 の試作で、この形のコメントと折り返しが保たれることを実測した）。
			  (b) パッケージの移動: 同じ `env.py` で、`pkg/old`（`__init__.py` と `rec.py`）を `pkg/new/old` へ移し、`pkg.old.rec` から `pkg.new.old.rec` への置き換えだけであることを確かめる。
			  (c) 同じ親の中の改名: `pkg/old/rec.py` を `pkg/old/renamed.py` へ移し（`rename_module` の経路）、`pkg.old.rec` から `pkg.old.renamed` への置き換えだけであることを確かめる。
			  (f) 親からの取り込み: `env2.py` に `import sys`、空行、`sys.path.insert(0, \".\")`、空行、`from pkg.old import rec  # noqa`、空行、`print(rec)` を置き、`pkg/old/rec.py` を `pkg/new/rec.py` へ移す。新しい内容で、`pkg.new` から `rec` を取り込む import の文が `sys.path.insert` の行より後にあり、import 以外の行（`import sys` を除く文と空行でない行）の順と内容が元と同じであることを確かめる（コメントの消失は Rope の制限で、確かめない）。
			  (d) 改行だけの `__init__.py`: `pkg/old/__init__.py` と `pkg/old/inner/__init__.py` を `\\n` にしたパッケージを `pkg/new/old` へ移し、応答に、移した `__init__.py` の中身の変更が無い（edit が無いか、新しい内容が `\\n`）ことを確かめる。
			  (e) 設定の復帰: `ProjectSession` を `open_project` で開き、`move_module`（成功）と、`MoveModule` が例外を投げる場合（例 存在しない親）の後に、`prefs.pull_imports_to_top` が開いた時の値（True）に戻っていることを確かめる。
			- 期待の更新: `tests/fixtures/python/move_module/expected/src/pkg/relative.py` を、元の `relative.py` の空行を保った `import pkg.dest.new\\n\\nwidget = pkg.dest.new.Widget()\\n` にする（requirement の decisions）。ほかの期待とテストは変えない。もしほかに落ちるテストがあれば、止まってタスク担当に問う。
			- 実装担当は、D-01 の context manager を外した状態（一時的な変異）で (a)・(b)・(d) のそれぞれが落ちることを確かめ、(c) と (f) の結果（落ちるか通るか）とともに report に書く（変異はコミットしない）。(a)・(b)・(d) のどれかが変異でも通るときは、止まってタスク担当に問う。
			"""
		satisfies: ["R-01", "R-02", "R-03", "F-01"]
	}
	"D-02": {
		title: "エスケープしたドットの照合（`leftover.py`）"
		text: """
			- `_matcher` の `/` を含まない枝で、パターンを `.` で分け、各部分を `re.escape` し、`(?:\\.|\\\\+\\.|\\[\\.\\])` でつなぐ（`.` を含まない名前は今と同じ式になる）。両端の境界の判定（`_IDENTIFIER_CHAR` の最初と最後の文字）は今のまま。
			- `/` を含む名前の枝は変えない。警告の項目（`code`、`message`、`path`、`line`、`text`、`pattern`）は変えない。
			- テスト: `tests/test_leftover.py` の `test_preview_leftover_pattern_boundaries` の parametrize に場合を足す（既存の場合は変えない）: 内容 `"pkg[.]old\\npkg\\\\.old\\npkg\\\\\\\\.old\\npkg[.]old[.]sub\\n"`（テキストでは `pkg[.]old`、`pkg\\.old`、`pkg\\\\.old`、`pkg[.]old[.]sub`）でパターン `pkg.old` の4行すべてに出る場合と、`"pkg[.]older\\nmypkg[.]old\\npkg_old\\n"` で何も出ない場合。
			- `docs/reference.md` の `LEFTOVER_REFERENCE` の行か残りの参照の説明に、ドットの名前は `\\.` と `[.]` の形も照合することを足す。
			"""
		satisfies: ["R-04", "F-01"]
	}
	"D-03": {
		title: "文書（README、SKILL.md）"
		text: """
			- SKILL.md の「Reading errors」の表に `STATE_DIR_UNWRITABLE` の行を足す: 既定の状態ディレクトリに書けない（サンドボックスなど）。対象と Git の木の外の書けるディレクトリを `SEM_REFACTOR_STATE_DIR` にし、preview と apply に同じ値を渡す。
			- SKILL.md の手順4（Verify）に、移動は import のパスを書き換えるが並べ替えや折り返しはしないので、対象が使う整形の道具を、変更したファイルに限ってかける（例 `ruff check --select I --fix <files>`）ことを足す。
			- SKILL.md の手順5（leftovers）に、文字列のパスを `/`、`.`、`\\.`、`[.]`、タプル、`Path` の組み立ての形で探すこと、ファイルやモジュールを走査して見つけるテストは、走査先が在ることと見つけた件数が1以上であることを確かめること（古いパスのままだと何も見つけずに通る）を足す。rg の例を `'pkg\\.old|pkg\\[\\.\\]old|pkg\\\\\\.old|pkg/old|OldName'` の形に広げる（実装の時に rg で実際に当たることを確かめる）。
			- README の「Known limitations」の Python の節に足す: (0) Rope は、親のパッケージから移すモジュールを取り込む形（`from pkg.old import rec`）を別のパッケージへ移すとき、文を作り直す。行末のコメントが消え、同じ親からの複数の文が1つにまとまる（文の位置は保たれる）。diff を確かめ、要ればコメントを手で戻す。(1) Rope 1.16 の既定（`pull_imports_to_top=True`）は、変更するファイルのトップレベルの import をすべて先頭の塊へ集め直し、`sys.path` の操作などの後の import の順を壊し、改行だけのファイルを空にする。sem-refactor は move-file の間だけこれを False にして避ける。move-symbol は新しい import の置き場所にこの既定を使うので、move-symbol で変更されるファイルでは、import が先頭の塊へ動くことがある（diff を確かめる）。(2) 移動は import のパスを書き換えるだけで、並べ替えと折り返しはしないので、対象の整形の道具をかける。General の節の残りの参照の項に、ドットの名前は `.`・`\\.`・`[.]` の形を照合し、タプル、`Path` の組み立て、文字列の連結、正規表現の選択肢に分かれた名前は見つけられないことを足す。
			- README の e2e の印の付いた囲みには触れない。
			- テスト（`tests/test_docs.py`）: SKILL.md の Reading errors の節に `STATE_DIR_UNWRITABLE` と `SEM_REFACTOR_STATE_DIR`、手順の節に `[.]`、`Path`、`--select I` があること、README の Known limitations の Python の節に `pull_imports_to_top`、改行だけのファイル（例 `blank line` か `newline`）、`from pkg.old import rec` の形の作り直し、General の節に `[.]` と `Path` があることを、節ごとに切り出して確かめる。SKILL.md の手順の節に `\\.` と `tuple`（タプル）と、走査するテストの件数（例 `at least one`）があることも確かめる。
			"""
		satisfies: ["R-05"]
	}
}

compatibility: "CLI の JSON、終了コード、誤りと警告のコードは変えない。move-file の差分は、移すモジュールのパスの置き換え以外の import の移動と空行の削除がなくなる（今の差分より小さくなる）。残りの参照の警告は、今まで出なかった形の行で増えうる（警告だけで plan を止めない）。"

risks: [
	"Rope の `Rename`（モジュールの改名）や `MoveModule` が、新しい import を足す場合（例 `from pkg import old` を `import` の形に変えるとき）、False の `_rewrite_imports` は新しい文を `_get_new_import_lineno` の位置に入れる: 既存の Python の move-file のテスト（integration の各 fixture）を通して確かめる",
	"`\\\\+\\.` の照合で、正規表現でない文字列（例 Windows のパス `pkg\\.old`）にも警告が出る: 警告だけで、利用者が確かめる対象として妥当",
]
