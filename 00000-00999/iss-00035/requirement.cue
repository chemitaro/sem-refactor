package spec

// 要件（Issue）。epic-00026 の plan.cue の slices."iss-00035" から、epic の R-15 を任された。
// 番号の対応: この Issue の R-01 = epic R-15。R-02 は iss-00035 の再現で見つけ、統括の判断（2026-12-05、msg_77d3030726f7・msg_cc48e7f6c562）でこの Issue に含めた（epic D-05 の追記）。
// F-01 はこの Issue で足した境界の条件、F-02 = epic F-03。

schema: "specdock/v1"

assurance: {
	level:  "standard"
	reason: "プレビューで確かめられ、誤りは apply 前の拒否か Git で戻せる"
}

purpose: """
	Python の move-symbol が書き換える元のファイルと移動先のファイルを、PEP 8 の空行の形（トップレベルの定義の間は2行、ファイルの末尾は改行1つ）と、
	モジュールの docstring・`from __future__` の import を先頭に置く形に保ち、移動の後に利用者が手で整形しなくてよいようにする。
	"""

background: """
	統括の手の確認（2026-12-05、epic-00026 の report.md の R-14）で、docstring だけで import のない `app/util.py` から関数を新しいファイルへ移すと、
	docstring の後の空行が消え、最後の定義を移すと元のファイルの末尾に空行が残ることが分かった。
	タスク担当の再現（2026-12-05、main 0c2e6b1）では、ほかに次が起きた。Rope が元のファイルに足した import と次の定義の間が0行になる。
	既存の移動先では、移した定義と既存の文の間が0行か1行になり、移動先が docstring だけ（import なし）だと、移した定義が docstring の前に入り、docstring がモジュールの docstring でなくなる。
	"""

includes: [
	"`src/sem_refactor/backends/python/` の move-symbol の後処理（新しい部品と operations.py の move_symbol への接続）",
	"`tests/` と `tests/fixtures/python/` のテストと fixture（既存の move_symbol の期待の fixture の空行の直しを含む）",
]

excludes: [
	"rename-symbol と move-file の整形",
	"元のファイルと移動先以外のファイル（import を書き換えた利用側）の空行",
	"関数・クラスの中の空行、変更していないトップレベルの文の間の空行",
	"新しいファイルの改行の形（Rope が作る `\\n`）",
	"統合核（`src/sem_refactor/` のバックエンド以外）、CLI、JSON の形、終了コード、誤りのコード",
]

requirements: {
	"R-01": {
		title: "move-symbol の後、元のファイルと移動先の、変更した場所の周りの空行が PEP 8 の形になる"
		text: """
			元のファイルと移動先のそれぞれで、移動で隣り合わせが変わったトップレベルの文の間（継ぎ目）の空行を、どちらかの文が定義（`def`、`async def`、`class`。デコレータを含む）なら2行にし、そうでなければ2行を上限にする。
			ファイルの最初の文が変わったら、ファイルの先頭の空行を落とす。最後の文が変わったら、ファイルの末尾を改行1つにする（文が1つもなければ空のファイル）。
			変更していない隣り合わせの間の空行と、文の中（関数の本体、複数行の文字列）は変えない。元のファイルの改行の形（`\\r\\n` を含む）と符号化は保つ。
			"""
		acceptance: [
			"docstring だけで import のないファイルから最初の定義を新しいファイルへ移すと、元のファイルの docstring と次の定義の間が2行、移動先が定義で始まり改行1つで終わる",
			"最後の定義を移すと、元のファイルが前の定義の本体の後の改行1つで終わる",
			"途中の定義を移すと、元のファイルの前後の定義の間が2行で、ほかの空行は変わらない",
			"既存の移動先（定義だけ、import と文、docstring と定義）へ移すと、移した定義と隣の文の間が2行で、既存の文の間の空行は変わらない",
			"Rope が元のファイルに足した import と次の定義の間が2行になる",
			"変更していない隣り合わせ（例: 代入と定義が0行で並ぶ）の空行、関数の本体と複数行の文字列の中の空行は変わらない",
			"`\\r\\n` の元のファイルは `\\r\\n` のまま、符号化の宣言のあるファイルは同じ符号化のまま整う",
		]
	}
	"R-02": {
		title: "移動先のモジュールの docstring と `from __future__` の import が、移動の後も先頭に残る"
		text: """
			移動の前の移動先が docstring か `from __future__` の import（またはその両方）で始まり、Rope の結果でそれらより前に別の文が入ったときは、
			その文を、元の並びのまま、先頭の docstring と `from __future__` の import の後ろへ移す。そのうえで R-01 の空行の規則を当てる。
			"""
		acceptance: [
			"docstring だけ（import なし）の既存の移動先へ定義を移すと、移動先が docstring で始まり、`ast.get_docstring` が元の docstring を返し、その後に2行の空行と移した定義が続く",
			"docstring と `from __future__` の import で始まる移動先で、移動の後の先頭が同じ docstring と `from __future__` の import のままで、移動先が compile できる",
			"先頭より前に文が入らないとき（今の Rope の結果で docstring・`from __future__` の後ろに入るとき）は、文の順を変えない",
		]
	}
}

failures: {
	"F-01": {
		title: "整形は空行と、R-02 の文の並べ替えだけを変え、ほかの文字を変えない"
		text:  "整形の前と後で、空行を除いた行の並び（R-02 の並べ替えのときは、移した文のまとまりの位置だけが違う）が同じになる。整形の前の内容が構文として読めないときは、整形しない（今の検査がそのまま止める）。"
	}
	"F-02": {
		title: "既存の安全の検査（ハッシュ、ctime/mtime、境界、ロック）と move-symbol の検査（check_result）を弱めない"
		text:  "整形は Rope の結果の後、check_result の前に影の木の中で行い、check_result は整形の後の内容を調べる。既存のテストは消さず、条件を緩めない。既存の fixture の期待の書き換えは、空行の違いだけにする。"
	}
}

constraints: [
	"JSON の形、終了コード、誤りのコードの意味を変えない（epic-00026 の constraints）",
	"整形はバックエンドの中で ChangePlan を作る前に行い、統合核は変えない（epic D-05）",
	"対象のリポジトリを汚さない。テストは一時ディレクトリの中だけで対象と状態ディレクトリを作る（`SEM_REFACTOR_STATE_DIR` を一時ディレクトリに向ける）",
	"新しい依存を足さない（`pyproject.toml`、`uv.lock` を変えない）",
]

decisions: [
	"R-02 をこの Issue に含める（統括、2026-12-05、msg_77d3030726f7・msg_cc48e7f6c562。epic D-05 に統括が追記）",
	"継ぎ目で定義が隣にないときは、空行を増やさず2行を上限にするだけにする（代入どうしの並びなど、元の書き手の形を残すため。タスク担当、2026-12-05）",
	"整形するのは元のファイルと移動先だけにする（利用側の import の書き換えは1行の置き換えで、空行の形を崩さないため。タスク担当、2026-12-05）",
]
