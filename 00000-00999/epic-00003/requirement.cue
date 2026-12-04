package spec

// 要件（Epic）。Rope による Python バックエンド。init-00001 から R-01、R-02、R-05、F-03、F-05、F-06 を任された。
// バックエンドは epic-00002 の design.cue の D-02（ChangePlan）と D-03（呼び出しの契約）に従う。

schema: "specdock/v1"

assurance: {
	level:  "standard"
	reason: "副作用のない ChangePlan を返すだけで、適用前に安全核が検証し、誤りは利用者がプレビューで却下でき PR を戻せば元に戻る"
}

purpose: "Python の対象プロジェクトで、モジュールの移動、トップレベルのシンボルの移動、シンボルの改名を、import と参照の更新まで含めて ChangePlan にする。"

includes: [
	"`python -m sem_refactor.backends.python` で起動する、契約 D-03 のバックエンド",
	"対象の外から Rope の Project を開く設定（`ropefolder=None`、source folders、対象の `.venv` の site-packages）",
	"`rename-symbol`、`move-file`、`move-symbol` と、Python の `doctor` の項目",
	"Python の fixture（`tests/fixtures/python/`）と回帰テスト",
]

excludes: [
	"関数内のローカル変数・引数の改名、`topackage`、再エクスポートの方針の選択（Phase 2）",
	"対象のコードの実行（動的なオブジェクト解析）",
]

requirements: {
	"R-01": {
		title: "対象を汚さずに Rope の Project を開き、対象の依存を解決できる"
		text: """
			対象の外の影の作業コピー（design.cue D-01）を `Project(<影>, ropefolder=None, source_folders=..., python_path=..., ignored_resources=[...])` で開く。
			バックエンドは `python -I -B` で、対象の外の作業ディレクトリから起動される（epic-00002 D-03）。
			source folders は `--source-root`（複数可）、なければ `--root` と、あれば `src/`。対象の `.venv`（`--python-venv`、なければ `<root>/.venv`）の
			`lib/python3.*/site-packages` を `python_path` に足す。対象のインタープリターも対象のコードも実行しない。
			動的な解析と objectdb の保存を切る（`perform_doa=False`、`save_objectdb=False` など）。
			"""
		acceptance: [
			"`src/` レイアウトで外部の `.venv` の依存を import する fixture で、3つの操作のプランを作った後、対象に `.ropeproject/` も `__pycache__` も増えない",
		]
	}
	"R-02": {
		title: "`rename-symbol` で、モジュールのトップレベルのシンボルとクラスのメンバーを、参照ごと改名できる"
		text:  "`--symbol` は `Name` か `ClassName.member`。`ast` で定義を探して Rope の位置（offset）に変える。"
		acceptance: [
			"別ファイルの import と参照も書き換わる",
			"同名の別クラスのメソッド（`A.run` と `B.run`）を、指定したほうだけ改名できる",
		]
	}
	"R-03": {
		title: "`move-file` で、モジュールとパッケージ（ディレクトリ）を移動・改名し、import を更新できる"
		acceptance: [
			"絶対 import と相対 import の両方が更新される",
			"移動と改名を同時に行える（`pkg/a.py` → `pkg/sub/b.py`）",
			"移動先の親のパッケージに `__init__.py` がなければ、`creates` で作る",
			"パッケージ（ディレクトリ）の移動では、中の Python 以外のファイル（`py.typed`、データファイルなど）のうち、Git が追跡している、または無視されていないもの（design.cue D-01 の手順1の集合）も `moves` に入り、元のディレクトリに残らない。Git が無視しているファイルは移動せず、残れば警告で示す",
		]
	}
	"R-04": {
		title: "`move-symbol` で、トップレベルのクラス・関数・変数を、既存または新しいファイルへ移動できる"
		acceptance: [
			"移動元、移動先、利用側の import が更新される",
			"移動先のファイルがなければ `creates` で作る",
			"`__init__.py` で再エクスポートしているシンボルを移しても、再エクスポートが新しい場所を指す",
		]
	}
	"R-05": {
		title: "Python の `doctor` の項目を返す"
		acceptance: [
			"Rope の版、CLI の Python の版、対象の `.venv` の有無と Python の版（`pyvenv.cfg`）、source folders を返し、対象の版が CLI より新しければ、操作が止まる（F-03）ので error と直し方を返す",
		]
	}
	"R-06": {
		title: "旧モジュールパスと旧名を、`leftover_patterns` として統合核に渡す"
		acceptance: [
			"`importlib.import_module(\"pkg.old\")` や `mock.patch(\"pkg.old.Cls\")` を含む fixture で、統合核の警告に `LEFTOVER_REFERENCE` が出る",
		]
	}
}

failures: {
	"F-01": {
		title: "シンボルが見つからない、または候補が複数あるときは、候補を示して止まる（`SYMBOL_NOT_FOUND`、`SYMBOL_AMBIGUOUS`）"
	}
	"F-02": {
		title: "移動先がすでにあるとき（move-file）や、移動先に同名のシンボルがあるとき（move-symbol）は止まる（`DESTINATION_EXISTS`）"
	}
	"F-03": {
		title: "CLI の Python で構文を読めないファイルが対象の操作に関わるときは止まる（`UNSUPPORTED_SYNTAX`）。対象の Python の版（`.venv` の `pyvenv.cfg`、なければ `pyproject.toml` の `requires-python` の下限）が CLI の Python より新しいときは、計算せずに止まる（`UNSUPPORTED_ENGINE`）"
	}
	"F-04": {
		title: "Rope が例外を出したときは、誤りの応答（`ENGINE_ERROR`）を返し、部分的なプランを返さない"
	}
	"F-05": {
		title: "rename-symbol の新しい名前が、宣言の場所（モジュールのトップレベル、またはクラスの本体）ですでに定義・import されているときは止まる（`NAME_CONFLICT`）。新しい名前が識別子でない、またはキーワードなら `INVALID_REQUEST`"
	}
}

constraints: [
	"Rope は `rope>=1.15,<2` で、CLI と同じ環境に入れる。対象の `.venv` には入れない",
	"バックエンドは統合核の保存・適用の部品を import しない",
]
