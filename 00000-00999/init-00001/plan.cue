package spec

// 計画（Initiative）。Epic を進める順序と全体の検証だけを書く。

goal: "Phase 1（MVP）の5つのコマンドと Skill を、Python と TypeScript の fixture で確かめた状態で公開リポジトリに揃える。"

slices: {
	"epic-00002": {
		covers: ["R-01", "R-04", "R-05", "F-01", "F-02", "F-03", "F-04", "F-06"]
		text:   "統合 CLI、ChangePlan 契約、プラン保存、apply の検証と書き込み、バックエンド呼び出し、`doctor` の枠組み、旧パスの残りの検出。ほかの Epic はこれに依存する。"
	}
	"epic-00003": {
		covers: ["R-01", "R-02", "R-05", "F-03", "F-05", "F-06"]
		text:   "Rope による Python の3操作と、Python の `doctor` の項目。"
		after: ["epic-00002"]
	}
	"epic-00004": {
		covers: ["R-01", "R-03", "R-05", "F-03", "F-05", "F-06"]
		text:   "対象の tsserver による TypeScript の3操作と、TypeScript の `doctor` の項目。epic-00003 と並行して進める。"
		after: ["epic-00002"]
	}
	"epic-00005": {
		covers: ["R-01", "R-06", "R-07"]
		text:   "同梱の Skill と `install-skill`、導入文書、外部インストールからの端から端の確認。R-01 の端から端の確認の責任を持つ。"
		after: ["epic-00002"]
	}
}

verification: """
	各 Issue は、自分の fixture テスト、`ruff`、`pyright`、`pytest`（TypeScript では `tsc`、`biome`、`vitest`、ビルドの一致）、`git diff --check` を通して統合する。
	Initiative の完了は、iss-00015 の端から端の確認（外部インストール、Skill の導入、両言語のプレビューと適用、非汚染の確認）で判断する。
	"""

rollback: "各 Issue は1つの PR で入る。誤りは PR の revert で戻す。利用者の対象リポジトリへの影響は、プレビューと `apply` の検証で止める。"

exit: "epic-00002 から epic-00005 がすべて完了し、iss-00015 の確認が main の同じコミットで通っている。"

execution: sessions: coord: {
	task:      "統括（Initiative と Epic の仕様化、Issue の割り当て、検証、報告）"
	model:     "opus"
	effort:    "medium"
	rationale: "本人の指示（開発統括を Opus 5.5 で、model/effort: opus/medium）"
}
