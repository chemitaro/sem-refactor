package spec

// 設計（Epic）。

goals: [
	"Python の move-file の差分を、移動に要る最小の書き換えにする",
	"文字列に残るパスを見落としにくくする",
	"実使用で手で回避した操作を、1回の sem-refactor の操作で行えるようにする",
]

design: {
	"D-01": {
		title:     "Rope の Project の設定 `pull_imports_to_top=False`"
		text:      "バックエンドが開く Rope の Project で、import を先頭へ集め直す既定の動作を止め、import をその場で書き換える。詳細は iss-00042"
		satisfies: ["R-01", "R-02", "F-01"]
	}
	"D-02": {
		title:     "残りの参照の検出の形の追加"
		text:      "統合核の残りの参照の検出で、ドットを含む名前に `\\.` と `[.]` の形も照合する。詳細は iss-00042"
		satisfies: ["R-03"]
	}
	"D-03": {
		title:     "文書"
		text:      "README の既知の制限と Troubleshooting、Skill の手順と誤りの表を直す。詳細は iss-00042"
		satisfies: ["R-04"]
	}
	"D-04": {
		title:     "受け付ける範囲の拡大"
		text:      "自分の下への移動と namespace パッケージの移動を、バックエンドの作業用のコピーの中の手順で行う。詳細は iss-00043"
		satisfies: ["R-05", "R-06", "F-01"]
	}
}
