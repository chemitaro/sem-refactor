package spec

// 設計（Issue）。epic-00026 の D-05（Python の部分と、統括が追記した docstring・from __future__ の並べ替え）を具体化する。
// 既存の設計（epic-00002〜epic-00005）の契約（封筒、終了コード D-09、誤りのコードの意味）は変えない。

goals: [
	"整形を、テキストを受けてテキストを返す純粋な関数にし、Rope なしで単体で確かめられるようにする",
	"変えるのは継ぎ目の空行、ファイルの先頭と末尾の空行、R-02 の並べ替えだけにし、変更していない部分には触れない",
	"整形の後の内容を、今の check_result がそのまま調べる（安全の検査を弱めない）",
]

current: """
	- `operations.move_symbol` の `operate` は、`move.rewrite_imports`（前処理）と `project.move_global`（Rope の MoveGlobal）の結果を、そのまま影の木に残し、`move.check_result` の後に `build_plan` が ChangePlan にする。
	- Rope は、元のファイルから定義を消すときに前後の空行を整えず（docstring の後の空行を消す、末尾に `\\n\\n\\n` を残す）、移動先では import の後（import がなければファイルの先頭）に定義を入れ、後ろの文との間に空行を入れない。
	- Rope の `File.read` は改行を `\\n` にそろえ、`File.write` は読んだときの改行（`\\r\\n` など）と符号化に戻して書く（rope.base.fscommands）。
	"""

target: "R-01、R-02 を満たし、F-01、F-02 を守る。既存のテストは消さず緩めず、move_symbol の期待の fixture は空行だけを直す。"

design: {
	"D-01": {
		title: "整形の部品 layout.py（純粋な関数）"
		text: """
			- 新しいモジュール `src/sem_refactor/backends/python/layout.py` に、`tidy_module(original: str | None, final: str, *, keep_header: bool) -> str` を置く。
			  `original` は移動の前の内容（新しいファイルは `None`）、`final` は Rope の後の内容で、どちらも改行を `\\n` にそろえた文字列。`keep_header` は移動先のときだけ真（D-02）。
			- `final` を `ast.parse` できないとき、または `original` が与えられて読めないときは、`final` をそのまま返す（F-01。今の check_result などがそのまま扱う）。
			- トップレベルの文のまとまり（segment）: `module.body` の各文の行の範囲（開始はデコレータを含めた最小の行、終わりは `end_lineno`）。範囲が重なる・同じ行を分け合う文（`a = 1; b = 2`）は1つのまとまりにする。
			  まとまりの鍵は、その範囲の行の文字列（行末を含む）。定義かどうかは、まとまりに `FunctionDef`・`AsyncFunctionDef`・`ClassDef` があるかで決める。
			- 間（gap）: 隣り合う2つのまとまりの間の行（空行とコメントの行）。ファイルの先頭（最初のまとまりの前）と末尾（最後のまとまりの後）も間として扱う。
			- 継ぎ目の判定: `final` で隣り合う鍵の組 (P, N) が、`original` でも隣り合う組として現れれば変更していない間とし、現れなければ継ぎ目とする（`original` が `None` なら、すべて継ぎ目）。
			- 変更していない間: Rope は変更していない組の間の空行も変えることがある（例: docstring と残る最初の def の間の2行を0行にする）。そこで、`final` の間と `original` のその組の間が、空行を除いて同じ行の並び（コメント）なら、`final` の間を `original` の間の行に戻す。空行以外が違えば、`final` の間をそのままにする。同じ組が `original` に2回以上現れるときは、最初の組の間を使う。（仕様の変更 1、2026-12-05: 実装担当の S-03 前の問い msg_e3bf79d8fca1 による。R-01 の「変更していない隣り合わせの間の空行は変えない」を、移動の前の内容に対して守るため）
			- 継ぎ目の空行: 間の先頭から続く空行（P の直後の空行の並び）だけを、P か N が定義なら2行に、そうでなければ min(今の行数, 2) にする。間のコメントの行と、コメントより後ろの空行は変えない。
			- 先頭: `final` の最初のまとまりの鍵が `original` の最初のまとまりの鍵と違えば（`original` が `None` を含む）、ファイルの先頭の、最初の空でない行より前の空行を落とす。
			- 末尾: `final` の最後のまとまりの鍵が `original` の最後のまとまりの鍵と違えば、最後の空でない行の後を改行1つにする。まとまりが1つもなく、空でない行もなければ空文字列を返す（今の `a.py` の編集の期待 `\"\"` を保つ）。
			- 空行とは、空白だけの行（`str.strip() == \"\"`）。ただし複数行の文字列や括弧の中の行は、まとまりの範囲の中にあるので対象にならない（F-01）。
			- 守り（F-01）: 返す前に、整形の後の空でない行の並びが、整形の前（D-02 の並べ替えの後）の空でない行の並びと同じことを確かめ、違えば `final` をそのまま返す。
			"""
		satisfies: ["R-01", "F-01"]
	}
	"D-02": {
		title: "移動先の docstring と from __future__ の並べ替え（layout.py）"
		text: """
			- `keep_header` が真で `original` があるとき、`original` の先頭の見出し（header）を求める: `module.body` の先頭から続く、モジュールの docstring（最初の文が文字列の定数の `Expr`）と `from __future__` の `ImportFrom` のまとまりの鍵の並び。空なら何もしない。
			- `final` で、見出しの最後の鍵のまとまりより前に、見出しにないまとまりがあれば、それらを、元の並びのまま、見出しの最後のまとまりの直後へ移す。移すときは、まとまりとその前の間（コメントを含む）を一緒に動かす。
			  見出しの鍵が `final` に全部そろっていないとき（Rope が見出しを書き換えたとき）は、並べ替えない。
			- 並べ替えた後の文字列に、D-01 の継ぎ目・先頭・末尾の規則を当てる（並べ替えで隣り合わせが変わった所は継ぎ目になる）。
			- 継ぎ目: `tidy_module` の引数だけで確かめられる。Rope の今の結果では docstring だけの移動先で起き、`from __future__` は関数の単体のテストで確かめる。
			"""
		satisfies: ["R-02", "F-01"]
	}
	"D-03": {
		title: "move_symbol への接続（operations.py）"
		text: """
			- `operations.move_symbol` の `operate` の中、`project.move_global` の後、`open_project` の with の中で、元のファイルと移動先のそれぞれについて:
			  `final = project.read_source(path)`（Rope が改行を `\\n` にそろえる）、`original` は `originals[path]` を `movesymbol._apply_import_rewrites` と同じ方法（`tokenize.detect_encoding` と `newline=None` の読み）で文字列にしたもの（移動先が新しいファイルなら `None`）。
			  `tidied = tidy_module(original, final, keep_header=(path == move.destination))` が `final` と違えば、`project.changes()` に `edit(path, tidied)` を足して `project.apply_changes` で書く（Rope が元の改行と符号化に戻す。BOM の扱いは今の前処理と同じ経路）。
			- 書いた後の影の木の内容で、今どおり `move.check_result(originals, before_rope, _python_sources(shadow))` を呼ぶ（F-02）。`before_rope` は変えない。
			- 返す警告、`leftover_patterns`、`engine` の形は変えない。整形で新しい警告のコードは出さない。
			- 継ぎ目: バックエンドのテスト（`run_python_backend` と `parse_change_plan`）で、ChangePlan の `edits`・`creates` の内容を確かめる。CLI からの apply は `tests/test_python_integration.py` の fixture で確かめる。
			"""
		satisfies: ["R-01", "R-02", "F-02"]
	}
	"D-04": {
		title: "fixture と既存の期待"
		text: """
			- R-14 の再現の fixture `tests/fixtures/python/move_symbol_layout/` を足す: `src/app/__init__.py`、docstring だけで import のない `src/app/util.py`（定義3つ）、docstring だけの `src/app/notes.py`、利用側の `src/app/main.py`、`pyproject.toml`。
			  移動の場合ごとの期待のディレクトリ（`expected_<case>`）を置き、`test_python_integration.py` の今の move_symbol の CLI と apply のテストと同じ形で、CLI でプレビューと apply を行い、木が期待と一致することを確かめる。対象の準備は今の `_fixture` を使い、CLI の引数（`--source-root src` など）は今の move_symbol のテストに合わせる（仮想環境が要れば `venv_template` を置く）。
			- 既存の `tests/fixtures/python/move_symbol/expected_*` は、修正の後の出力に合わせて空行だけを直す。直した後で、期待のファイルと直す前のファイルが、空行を除いて同じことを、作業の中で確かめる（`diff -B` など）。
			"""
		satisfies: ["R-01", "R-02", "F-02"]
	}
}

compatibility: "ChangePlan の形、警告、誤りのコード、終了コードは変えない。move-symbol の出力の空行と、docstring だけの移動先での文の位置だけが変わる。"

risks: [
	"継ぎ目の判定が鍵の文字列の一致に頼るので、同じ文字列のまとまりが2つあるファイルでは、変更していない間を継ぎ目と見ることがある: そのときも規則は PEP 8 の形に寄せるだけで、空行以外は変えない（F-01 の守り）",
	"Rope の版で挿入の位置が変わる: 単体のテストで規則そのものを確かめ、バックエンドのテストは結果の形（空行の数、docstring の位置）で確かめる",
]
