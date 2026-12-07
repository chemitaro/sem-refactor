package spec

// 計画（Epic）。

goal: "実使用で見つかった問題を2つの Issue で直し、それぞれ最終品質ゲートと PR の CI に合格してマージする。"

slices: {
	"iss-00042": {
		covers: ["R-01", "R-02", "R-03", "R-04", "F-01"]
		text:   "Rope の設定、残りの参照の検出、文書"
	}
	"iss-00043": {
		covers: ["R-05", "R-06", "F-01"]
		text:   "自分の下への移動と namespace パッケージの移動"
		after: ["iss-00042"]
	}
}

verification: "子の Issue ごとに最終品質ゲートと PR の CI。2つのマージの後に、この開発環境へ導入して手で確かめる（利用者の指示 2026-12-04）。"
exit:         "2つの Issue がマージされ、手の確かめを report.md に記録した。"
