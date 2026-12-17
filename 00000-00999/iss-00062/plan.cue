package spec
steps: {
	"S-01": {title: "テスト先行で案内を足し、回避策を確かめ、文書を更新する", realizes: ["R-01", "R-02", "R-03", "R-04", "F-01"], status: "todo", session: "impl"}
}
tests: {
	"T-01": {title: "source_not_in_package と destination_not_in_package の hint", verifies: ["R-01", "R-02", "F-01"]}
	"T-02": {title: "--source-root を足すと移動と基本名の import の書き換えが成功する", verifies: ["R-03"]}
	"T-03": {title: "文書の記載", verifies: ["R-04"]}
}
execution: {
	sessions: {
		spec: {task: "仕様化", provider: "claude", model: "claude-opus-5-5", effort: "medium", rationale: "統括の起動の値"}
		impl: {task: "実装と検証", provider: "claude", model: "claude-opus-5-5", effort: "medium", rationale: "worker は補助を起動しない指示のため単独で実施"}
	}
}
gates: {
	checkpoints: "なし"
	scope: "6741712 から全差分（iss-00061 と同じ PR）"
	reviewers: "iss-00061 の最終品質ゲートに含める"
	second_opinion: "gemini"
	merge: "owner"
	record_paths: []
	test_commands: ["uv run --locked pytest -q", "uv run ruff check", "uv run ruff format --check", "uv run pyright", "git diff --check 6741712 HEAD"]
}
