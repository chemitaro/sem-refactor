package spec

// 計画（Epic）。同じバックエンドのファイルを触るので、Issue は順に進める。epic-00003 とは並行に進める。

goal: "対象の tsserver による TypeScript の3操作を、fixture で固定して揃える。"

slices: {
	"iss-00011": {
		covers: ["R-01", "R-02", "R-05", "R-06", "F-01", "F-02", "F-04", "F-06", "F-07", "F-09"]
		text:   "`backends/typescript/` の土台とビルド・CI（D-01）、tsserver の解決と対話、プラグインを読み込ませない起動の確認（D-02）、編集の変換（D-03）、rename-symbol、TypeScript の doctor、fixture の土台（D-06）。"
	}
	"iss-00012": {
		covers: ["R-03", "R-06", "F-03", "F-08"]
		text:   "move-file（ファイル、ディレクトリ、パス別名、複数の tsconfig の網羅の方法の確定、barrel）。"
		after: ["iss-00011"]
	}
	"iss-00013": {
		covers: ["R-04", "R-06", "F-02", "F-05", "F-08"]
		text:   "move-symbol（`Move to file`、新しいファイルへの移動、移動先の同名の宣言の拒否）。あわせて、iss-00012 が move-file で作る複数の tsconfig の文脈の仕組みを rename-symbol にも適用する（iss-00011 は標準の文脈1つと TSCONFIG_NOT_SEARCHED の警告で終えた。2026-12-04 統括の判断）。"
		after: ["iss-00012"]
	}
}

verification: "各 Issue の fixture テストで、プレビュー → `apply` → 期待のソースとの一致と fixture の `tsc --noEmit` → 対象に新しいファイルが増えていないこと、を確かめる。"

rollback: "各 Issue の PR を revert する。"

exit: "iss-00011 から iss-00013 が完了し、Initiative R-03 の受け入れの fixture がすべて通っている。"
