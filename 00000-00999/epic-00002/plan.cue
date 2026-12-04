package spec

// 計画（Epic）。

goal: "偽のバックエンドで、プレビュー、保存、検証、適用、戻しの全経路が確かめられた統合核を用意し、言語のバックエンドが契約だけを見て作れるようにする。"

slices: {
	"iss-00006": {
		covers: ["R-01", "R-03", "F-01", "F-02", "F-03", "F-04", "F-06", "F-07"]
		text: """
			パッケージの骨格と品質ゲート（ruff、pyright、pytest、GitHub Actions の macOS と Linux）、CLI の封筒と終了コード（D-09）、
			ChangePlan の形と条件の検証（D-02）、境界の検証（D-04）、状態ディレクトリとプランの保存の部品（D-05 のうち保存）、`apply`（D-06）。
			テストは、ChangePlan を直接作って保存し、`apply` する形で行う。
			"""
	}
	"iss-00007": {
		covers: ["R-02", "R-04", "R-05", "R-06", "F-03", "F-05"]
		text: """
			バックエンドの子プロセス呼び出し（D-03）と言語の振り分け、`move-file`・`move-symbol`・`rename-symbol` のプレビュー（要約、diff、D-05）、
			旧パスの残りの検出（D-08）、`doctor` の枠組み（D-07）。テスト用の偽のバックエンドで端から端まで確かめる。
			"""
		after: ["iss-00006"]
	}
}

verification: "iss-00007 の完了時点で、偽のバックエンドを使った `move-file` → `apply` の端から端のテストと、F-01〜F-07 の拒否のテストが、macOS と Linux の CI で通っている。"

rollback: "各 Issue の PR を revert する。まだ利用者はいない。"

exit: "iss-00006 と iss-00007 が完了し、epic-00003 と epic-00004 が D-02、D-03、D-09 だけを読んでバックエンドを作り始められる。"
