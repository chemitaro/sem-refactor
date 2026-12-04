package spec

// 設計（Epic）。契約は epic-00002 の design.cue の D-02、D-03、D-09 に従う。

design: {
	"D-01": {
		title: "影の作業コピーと ChangePlan への変換（`workspace.py`）"
		text: """
			Rope の変更を順に適用する必要がある操作（移動と改名の組み合わせ、まだない移動先）を、対象に書かずに計算するため、
			**影の作業コピー** で計算する。

			1. 要求の `root` の Python のファイル（`*.py`、`*.pyi`）と、パッケージの判定に要るファイルを、状態ディレクトリの下の一時ディレクトリへ写す。
			   写す集合は Git の worktree なら `git ls-files --cached --others --exclude-standard`、そうでなければ既知の除外（`.git`、`.venv`、`venv`、`node_modules`、`__pycache__`、`.tox`、`.nox`、`build`、`dist`）を除いたもの。
			   写すときに読んだバイト列の SHA-256 を記録する（これが `base_hashes` になるので、計算の内容とハッシュは同じバイト列から出る）。
			2. 影のコピーを `Project(<影>, ropefolder=None, source_folders=..., python_path=..., ignored_resources=[...])` で開き、
			   動的な解析と保存を切る（`perform_doa=False`、`save_objectdb=False`、`automatic_soa=False`、`soa_followed_calls=0`、`validate_objectdb=False`、`save_history=False`。根拠は init-00001 の Artifact `artifacts/20261204t022258z--engines-deep-research-report.md`。iss-00008 で使う Rope の版で確かめる）。`libutils.analyze_module` などの解析を自分では呼ばない。
			   python_path には対象の `.venv`（`--python-venv`、なければ `<root>/.venv`）の `lib/python3.*/site-packages` を足す（読むだけ）。
			3. 操作を Rope で計算し（`get_changes()`）、影のコピーに `project.do(changes)` で適用する。必要なら次の段の変更を、適用後の影から計算して続ける。
			   適用した Change の列から、移動（`MoveResource`、ディレクトリはファイルに展開）、作成、削除を記録する。
			4. 影のコピーの最終の状態と元の記録を比べ、`edits`（内容が変わったファイル、前パスで表す）、`moves`、`creates`、`deletes`、`base_hashes` を作る。ディレクトリの作成と削除は ChangePlan に入れない（epic-00002 D-02）。
			5. 影のコピーは応答の後に消す。
			"""
		satisfies: ["R-01", "F-04"]
	}
	"D-02": {
		title: "シンボルの解決（`symbols.py`）"
		text:  "`ast` で対象ファイルを読み、`Name` はモジュールのトップレベルの定義、`Class.member` はクラスの本体の定義を探す。名前の識別子の位置を、Rope の offset（文字の位置）に変える。0件・複数件は F-01。CLI の Python で読めない構文は F-03。"
		satisfies: ["R-02", "R-04", "F-01", "F-03"]
	}
	"D-03": {
		title: "操作（`operations.py`）"
		text: """
			- rename-symbol: `rope.refactor.rename.Rename(project, resource, offset).get_changes(new_name)`。計算の前に、`ast` で宣言の場所（モジュールのトップレベル、またはクラスの本体）に新しい名前の定義・代入・import がないことを確かめる（あれば F-05 の `NAME_CONFLICT`）。
			- move-file: 改名だけなら `Rename`（モジュールのリソースに対して）、移動なら `MoveModule`、移動と改名の組み合わせは「移動してから改名」を影の上で順に行う。
			  移動先の親のパッケージに `__init__.py` がなければ、影の上で作ってから計算する（結果は `creates`）。移動先が存在すれば F-02（epic-00002 D-02 の規則）。パッケージの移動では、影に写していない Python 以外のファイル（元の対象の、D-01 の手順1と同じ集合のうち、そのディレクトリの下のもの）を、同じ移動の `moves` に足し、そのハッシュを `base_hashes` に入れる。
			- move-symbol: `rope.refactor.move.create_move`（`MoveGlobal`）。移動先のファイルがなければ、影の上で空のモジュールを作ってから計算する（結果は `creates` と `edits` の組み合わせ。新しいファイルは `creates` の `content` に最終の内容を入れる）。移動先に同名のトップレベルの定義があれば F-02。
			  Rope 1.16 の `MoveGlobal` は相対 import・別名・関数の中の import を書き換えず、`__init__.py` の再エクスポートを消すので、計算の前に、移動元・移動先以外のファイルの「移動元からそのシンボルを名前で import する文」を `ast` の位置で影の上だけ書き換える前処理を足し、計算の後に旧の場所を指す参照の残りと循環 import を事後に検査して止める（2026-12-04 統括の判断。影の上の自前の書き換えは D-01 の手順3の「次の段の変更」に当たり、対象には書かない）。
			"""
		satisfies: ["R-02", "R-03", "R-04", "F-02", "F-05"]
	}
	"D-04": {
		title: "doctor と残りの検出"
		text:  "doctor は R-05 の項目を返す。各操作の応答に、旧ドット区切りのモジュールパス、旧スラッシュ区切りのパス、旧シンボル名（修飾名）を `leftover_patterns` として入れる。"
		satisfies: ["R-05", "R-06"]
	}
}

risks: [
	"影の作業コピーは、大きなリポジトリで写す時間がかかる（Python のファイルだけを写し、時間を doctor と要約に出す。遅ければ Phase 2 で差分の写しを検討する）",
	"Rope の `MoveModule` と `Rename` の組み合わせは、相対 import の書き方を変えることがある（fixture で期待の形を固定する）",
	"対象の .venv に、対象自身を指す editable install があると、影のファイルと元のファイルが混ざって解決されうる（iss-00008 で解決の経路を確かめ、混ざるなら元の root を python_path から外す）",
]
