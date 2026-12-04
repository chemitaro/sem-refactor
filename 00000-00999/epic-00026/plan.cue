package spec

// 計画（Epic）。

goal: "Phase 1 の残りの不具合を直し、この開発環境で手の確認まで済ませる。"

slices: {
	"iss-00027": {
		covers: ["R-01", "R-02", "R-03", "R-04", "R-05", "F-01", "F-03"]
		text:   "統合核（`preview.py`、`apply.py`、`fileops.py`、`state.py`、`leftover.py`）。ほかの Issue と並行できる。"
	}
	"iss-00028": {
		covers: ["R-06", "R-07", "F-03"]
		text:   "Python のバックエンド（`src/sem_refactor/backends/python/`）。並行できる。"
	}
	"iss-00029": {
		covers: ["R-08", "R-09", "R-10", "F-02", "F-03"]
		text:   "TypeScript のバックエンド（`src/sem_refactor/backends/typescript/`）。`--timeout` を渡す部分だけ `backend.py` に触れうる。並行できる。"
	}
	"iss-00030": {
		covers: ["R-11", "R-12", "R-13", "R-14"]
		text:   "Skill の導入、README、揺れるテスト。R-14（この環境での導入と手の確認）は、4つの Issue のマージの後に統括が行う。"
	}
	"iss-00035": {
		covers: ["R-15"]
		text:   "Python のバックエンドの整形。並行できる。"
	}
	"iss-00036": {
		covers: ["R-16"]
		text:   "TypeScript のバックエンドの整形。並行できる。"
	}
	"iss-00037": {
		covers: ["R-17", "R-18", "R-19", "R-20"]
		text:   "統合核の残り、`--version`、文書。R-20（手の確認のやり直し）は、3つの Issue のマージの後に統括が行う。"
	}
}

verification: "各 Issue の PR の CI（6つのジョブ）が通り、FQG の closure.md が PR の先頭のコミットを指す。最後に統括が R-14 を行う。"

rollback: "各 Issue の PR を revert する。"

exit: "iss-00027〜iss-00030 と iss-00035〜iss-00037 が完了し、R-14 と R-20 の記録が report.md にある。"
