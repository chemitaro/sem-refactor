package spec

// 計画（Issue）。作業しながら、手順の status をここで更新する。

goal: "パッケージの構成で止まるときの理由ごとのヒントとメッセージを、テストを先に書いて入れ、Skill と文書に対処を書いて、最終品質ゲートと PR の CI に合格し、マージする。"

// 各手順は TDD（tdd スキル）で、先にテストを書いて失敗を見てから実装する。各手順の終わりに test_commands を通してコミットする。
// 開始のコミットは main の fedbc86 から作る作業ブランチ chemitaro/iss-00043 の HEAD。Node.js 20 以上を PATH の先頭に置き、pnpm の install は CI=1 を付けて実行する（機械のパスはコミットしない）。
// 既存のテストを消したり緩めたりしない（F-01）。既存のテストの書き換えが要ると判断したら、止まってタスク担当に問う。
steps: {
	"S-01": {title: "理由ごとのヒントとメッセージ（D-01、D-02）: backend.py の REASON_HINTS と _decode_response、movefile.py のメッセージ（movesymbol.py は変えない）、tests/test_backend.py と tests/test_python_move_file.py のテスト。確かめ: T-01、T-02、T-03。完了: test_commands が通る。区切りのレビューなし", realizes: ["R-01", "R-02", "R-03", "F-01"], status: "done", session: "impl"}
	"S-02": {title: "文書（D-03）: SKILL.md の Reading errors と Package layout refusals、README の Troubleshooting と Known limitations、docs/reference.md の Error hints by reason、tests/test_docs.py。確かめ: T-04。完了: test_commands が通る。区切りのレビューなし", realizes: ["R-04"], status: "done", after: ["S-01"], session: "spec"}
}

tests: {
	"T-01": {title: "理由ごとのヒント（tests/test_backend.py）: 表の各理由で hint が表の文、code・message・details は応答のまま。表に無い理由、reason の無い誤り、文字列でない reason、move-symbol と rename-symbol の操作の誤りでは HINTS[code]", verifies: ["R-01", "F-01"]}
	"T-02": {title: "3つの場合（tests/test_python_move_file.py）: namespace パッケージ、__init__.py の無い既存のフォルダー、自分の配下への移動が、今と同じ code と reason と path で止まり、メッセージが足りないものを名指し、hint が表の文で、対象と plans/ が変わらない", verifies: ["R-02", "F-01"]}
	"T-03": {title: "2段の移動（tests/test_python_move_file.py）: pkg/a → pkg/b → pkg/a/b の2回の preview と apply で pkg/a/__init__.py が空、pkg/a/b/x.py があり、参照が pkg.a.b.x", verifies: ["R-03"]}
	"T-04": {title: "文書（tests/test_docs.py）: reference の表の理由が REASON_HINTS のキーと一致、SKILL.md の Reading errors の節に4つの理由と error.hint と details.reason、UNSUPPORTED_TARGET と DESTINATION_EXISTS の行に error.hint。README の e2e、機械固有のパス、test_skill_documents_the_verified_workflow が通る", verifies: ["R-04"]}
}

verification: """
	各手順で test_commands を通してからコミットする。区切りのレビューは置かない（2手順で、S-02 は S-01 の表を文書にするだけ。最終品質ゲートが全体を見る）。
	最後に final-quality-gate を開始のコミットから1回行い、PR の CI の合格を確かめてマージする。マージの後、この開発環境へ導入し（uv tool install と install-skill）、3つの場合のエラーの案内と2段の移動を手で確かめる（利用者の指示 2026-12-04、2026-12-07）。
	"""

rollback: "PR のマージのコミットを revert すれば元に戻る。"

exit: "PR の CI が合格し、最終品質ゲートの closure.md が合格のコミットを指し、マージして、この環境への導入と手の確かめを report.md に記録した。"

execution: {
	sessions: {
		spec: {task: "仕様化、S-02（Skill と README の文書）、最終品質ゲート・PR・マージ（タスク担当）", model: "opus", effort: "high", rationale: "利用者との会話のセッション（Claude Opus 5.5、推論 high）がそのままタスク担当になった（事実の記録）。S-02 は Skill の文書を書く手順なので、方針 §2 の注のとおりタスク担当が書く"}
		impl: {task: "S-01 の実装（implement に従う。Orca の worker、provider codex）", model: "gpt-6.2-sol", effort: "medium", rationale: "方針 §2 の実装担当（テストで確かめられる実装）× standard。本人の言葉（2026-12-04）:『コーディングについては基本的にGPT-6.2ソルを活用するようにしてください。』"}
	}
	reviews: {
		spec: {role: "仕様のレビュー（spec-reviewer）", after: "S-01", model: "opus", effort: "medium"}
		gate: {role: "最終品質ゲート（quality-gate-reviewer）", after: "S-02", model: "opus", effort: "medium"}
	}
}

// 仕様のレビューは実装の前に行う。CUE の reviews.after は手順を指す必要があるので S-01 と書くが、実際の時機は S-01 の前。

gates: {
	checkpoints: {}
	final_quality_gate: {
		scope:        "開始のコミットから S-02 の終わりまでの全変更"
		perspectives: ["requirements-closure", "test-adequacy", "compatibility-regression（誤りのコード、終了コード、details、止まる範囲が変わらないこと）", "docs-accuracy（ヒントと Skill の手順が実際の動きと一致）", "public-oss-boundary"]
		test_commands: [
			"uv sync --locked",
			"cd backends/typescript && CI=1 pnpm install --frozen-lockfile && pnpm run check",
			"cd backends/typescript && pnpm run build && cd ../.. && git diff --exit-code -- src/sem_refactor/backends/typescript/backend.mjs",
			"uv run ruff check",
			"uv run ruff format --check",
			"uv run pyright",
			"CI=1 uv run pytest",
			"SEM_REFACTOR_E2E=1 uv run pytest tests/e2e -v",
			"git diff --check <開始のコミット>",
		]
		record_paths:   []
		second_opinion: "none"
		reviewer:       "quality-gate-reviewer opus / medium"
	}
	merge:            "agent"
	merge_permission: "本人の言葉『これはサブのツールであるため、ユーザーの承認は不要で、あなた自身がマージを進めてください。』（2026-12-07、利用者との会話）と『このMVPの作成についてはプルリクエストのマージ許可を統括あなた自身に付与します。…』（2026-12-04）。マージはタスク担当が行う"
}

// record_paths が空なのは、報告（report.md）と仕様が SpecDock のカタログ（自動の保存）にあり、PR のブランチに記録だけのコミットが要らないため。
