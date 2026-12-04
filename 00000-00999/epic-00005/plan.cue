package spec

// 計画（Epic）。

goal: "導入の経路（CLI、Skill、文書）を、外部インストールの状態で確かめて揃える。"

slices: {
	"iss-00014": {
		covers: ["R-01", "R-02", "F-01", "F-02", "F-03"]
		text:   "Skill の本文とラッパー、同梱、`install-skill`。統合核の CLI（iss-00007）の後に、バックエンドと並行して進められる。"
	}
	"iss-00015": {
		covers: ["R-03", "R-04"]
		text:   "README と参照の文書、外部インストールからの端から端の確認（CI のジョブ）。両言語の Epic の完了後に行い、Initiative の完了の判断の材料になる。"
		after: ["iss-00014"]
	}
}

verification: "iss-00015 の CI のジョブが main で通ることを、Initiative の完了の条件とする。"

rollback: "各 Issue の PR を revert する。導入済みの Skill は、利用者が `semantic-refactoring/` を消せば戻る。"

exit: "iss-00014 と iss-00015 が完了している。"
