package spec

// 設計（Epic）。

design: {
	"D-01": {
		title: "プロジェクトの開き方（`project.py`）"
		text: """
			要求の `root` と `options`（`source_roots`、`python_venv`）から Rope の Project を作る部品。`ropefolder=None`、
			`ignored_resources` に `.git`、`.venv`、`venv`、`node_modules`、`__pycache__`、`.tox`、`.nox`、`build`、`dist` を入れる。
			Rope の Change（`ChangeSet`）を、適用せずに ChangePlan（D-02）に変える変換もここに置く（`ChangeContents` → `edits`、
			`MoveResource` → `moves`（ディレクトリはファイルに展開）、`CreateFile`/`CreateFolder` → `creates`、`RemoveResource` → `deletes`）。
			`base_hashes` は、触るファイルを読んだバイト列から計算する。
			"""
		satisfies: ["R-01", "F-04"]
	}
	"D-02": {
		title: "シンボルの解決（`symbols.py`）"
		text:  "`ast` で対象ファイルを読み、`Name` はモジュールのトップレベルの定義、`Class.member` はクラスの本体の定義を探す。名前の識別子の位置を、Rope の offset（文字の位置）に変える。0件・複数件は F-01。"
		satisfies: ["R-02", "R-04", "F-01", "F-03"]
	}
	"D-03": {
		title: "操作（`operations.py`）"
		text: """
			- rename-symbol: `rope.refactor.rename.Rename(project, resource, offset).get_changes(new_name)`。
			- move-file: `rope.refactor.move.MoveModule` と、改名を伴うときは `Rename` を組み合わせる（handoff 3.1）。移動先がすでにあれば F-02。
			- move-symbol: `rope.refactor.move.create_move`（`MoveGlobal`）。移動先のファイルがなければ、空のモジュールを作ってから計算した結果を `creates` と `edits` にまとめる（対象には書かず、Rope の仮のメモリの上で扱う方法は Issue で決める）。
			"""
		satisfies: ["R-02", "R-03", "R-04", "F-02"]
	}
	"D-04": {
		title: "doctor と残りの検出"
		text:  "doctor は R-05 の項目を返す。各操作の応答に、旧ドット区切りのモジュールパス、旧スラッシュ区切りのパス、旧シンボル名（修飾名）を `leftover_patterns` として入れる。"
		satisfies: ["R-05", "R-06"]
	}
}

risks: [
	"Rope の move-symbol は、移動先が存在しないと計算できない。対象に書かずに新しいファイルを扱う方法（仮のコピーの上で計算する、Rope の FileSystemCommands を差し替えるなど）を iss-00010 で確かめる",
	"Rope の `MoveModule` と `Rename` の組み合わせは、相対 import の書き方を変えることがある（fixture で期待の形を固定する）",
]
