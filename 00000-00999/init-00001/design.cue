package spec

// 設計（Initiative）。Epic をまたぐ構造と責務の境界だけを書く。詳しい契約は各 Epic の design.cue にある。

goals: [
	"安全の判断（ハッシュ、境界、衝突、適用）を1か所に集め、言語ごとに重複させない",
	"言語別のバックエンドを互いに独立させ、副作用なしで単体に試せるようにする",
	"エージェントへの出力を短い JSON にして、トークンの消費を抑える",
]

current: "リポジトリには、方針の文書（`docs/initial-design-handoff.md`）と SpecDock の設置だけがあり、コードはない。"

target: """
	```text
	skills/semantic-refactoring/   同梱の Agent Skill（SKILL.md と薄いラッパー）
	src/sem_refactor/              統合 CLI と安全核（Python）
	src/sem_refactor/backends/python/      Rope のバックエンド（子プロセスで起動）
	src/sem_refactor/backends/typescript/  ビルド済みの TS バックエンド（backend.mjs、同梱）
	backends/typescript/           TS バックエンドのソース（TypeScript、このリポジトリの開発用の依存だけを持つ）
	tests/                         pytest と、Python・TypeScript の fixture
	```
	"""

design: {
	"D-01": {
		title: "統合 CLI と安全核"
		text: """
			引数の解釈、言語の振り分け（`.py` → python、`.ts` `.tsx` `.js` `.jsx` `.mts` `.cts` → typescript）、バックエンドの起動、
			ChangePlan の検証と外部への保存、要約と diff の出力、`apply` の検証と安全な書き込み、`doctor`、`install-skill` を持つ。
			対象のファイルに書くのは `apply` だけ。詳しくは epic-00002。
			"""
		satisfies: ["R-01", "R-04", "R-05", "F-01", "F-02", "F-04"]
	}
	"D-02": {
		title: "ChangePlan とバックエンド呼び出しの契約"
		text: """
			統合核はバックエンドを子プロセスとして起動し、標準入力に要求の JSON を1つ渡し、標準出力から応答の JSON を1つ受け取る。
			応答は ChangePlan（`edits`、`moves`、`creates`、`deletes`、`warnings`、`conflicts`、`base_hashes`）か、誤り（`code`、`message`、`details`）。
			バックエンドは統合核の保存や適用の部品を import しない。契約の正本は epic-00002 の design.cue。
			"""
		satisfies: ["R-02", "R-03", "F-03", "F-05"]
	}
	"D-03": {
		title: "Python バックエンド（Rope）"
		text:  "CLI と同じ Python の環境で、`ropefolder=None` で対象を開き、対象の `.venv` の site-packages を `python_path` に読ませる。対象のコードを実行しない。詳しくは epic-00003。"
		satisfies: ["R-02", "F-03", "F-05", "F-06"]
	}
	"D-04": {
		title: "TypeScript バックエンド（対象の tsserver）"
		text:  "Node.js で動く単一の `backend.mjs`。対象のプロジェクトから `typescript/lib/tsserver.js` を解決して起動し、公式の protocol の型で話す。詳しくは epic-00004。"
		satisfies: ["R-03", "F-03", "F-05", "F-06"]
	}
	"D-05": {
		title: "配布と Agent Skill"
		text:  "Git からの `uv tool install` で CLI を入れ、`install-skill` で Skill を `.agents/skills/` に置く。Skill のラッパーは PATH 上の `sem-refactor` に委ねる。詳しくは epic-00005。"
		satisfies: ["R-01", "R-06", "R-07"]
	}
}

compatibility: "新規のリポジトリなので既存の利用者はいない。ChangePlan と CLI の JSON 出力には版（`schema`）を付け、Phase 2 の変更で互換性を判断できるようにする。"

risks: [
	"Rope の実行環境より新しい Python の構文を対象が使うと、Rope が読めない（`doctor` で版を比べて示す）",
	"TypeScript 7 では tsserver がなく、`Move to file` の対応も未完了（TS 7 は未対応として止まり、Phase 2 で別のアダプターを検討する）",
	"tsserver の `Move to file` と Rope の `MoveGlobal` は、エンジンの版によって結果が変わる（fixture の回帰テストで固定する）",
]
