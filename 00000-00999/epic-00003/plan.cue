package spec

// 計画（Epic）。同じバックエンドのファイルを触るので、Issue は順に進める。

goal: "Rope による Python の3操作を、fixture で固定して揃える。"

slices: {
	"iss-00008": {
		covers: ["R-01", "R-02", "R-05", "R-06", "F-01", "F-03", "F-04", "F-05"]
		text:   "バックエンドの入口と契約の処理、影の作業コピーと ChangePlan への変換（D-01。iss-00009 と iss-00010 が使う土台）、シンボルの解決（D-02）、rename-symbol、Python の doctor、残りの検出。fixture の土台（`src/` レイアウトと外部 `.venv`）もここで作る。"
	}
	"iss-00009": {
		covers: ["R-03", "R-06", "F-02"]
		text:   "move-file（モジュール、パッケージ、移動と改名の組み合わせ、`__init__.py` の作成）。"
		after: ["iss-00008"]
	}
	"iss-00010": {
		covers: ["R-04", "R-06", "F-01", "F-02"]
		text:   "move-symbol（既存・新規のファイルへの移動、再エクスポート）。"
		after: ["iss-00009"]
	}
}

verification: "各 Issue の fixture テストで、プレビュー → `apply` → 期待のソースとの一致 → 対象に `.ropeproject/` などが増えていないこと、を確かめる。"

rollback: "各 Issue の PR を revert する。"

exit: "iss-00008 から iss-00010 が完了し、Initiative R-02 の受け入れの fixture がすべて通っている。"
