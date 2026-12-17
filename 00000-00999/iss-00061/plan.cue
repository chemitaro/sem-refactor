package spec
steps: {
	"S-01": {title: "テスト先行で文全体のコメントを分割後のすべての文に写す", realizes: ["R-01", "R-02", "R-03", "R-05", "F-01"], status: "done", session: "impl"}
	"S-02": {title: "テスト先行でコメントの消失の警告を足す", realizes: ["R-04"], status: "done", after: ["S-01"], session: "impl"}
	"S-03": {title: "README と reference を更新する", realizes: ["R-06"], status: "done", after: ["S-02"], session: "impl"}
}
tests: {
	"T-01": {title: "開き括弧、1行の末尾、閉じ括弧の後のコメントが分割後のすべての文に付く（利用者の再現の形を含む）", verifies: ["R-01"]}
	"T-02": {title: "名前ごとのコメントと拒否の既存のテスト、およびコメントを含む TYPE_CHECKING の import の統合が import_not_rewritable で拒否される新しいテスト", verifies: ["R-02", "R-03", "F-01"]}
	"T-03": {title: "COMMENT_REMOVED の出る場合と出ない場合（単体と move-file・move-symbol の結合）", verifies: ["R-04"]}
	"T-04": {title: "import の形を列挙し、コメントの保存または拒否を確かめる不変条件のテスト", verifies: ["R-05"]}
	"T-05": {title: "文書の記載", verifies: ["R-06"]}
}
execution: {
	sessions: {
		spec: {task: "仕様化", provider: "claude", model: "claude-opus-5-5", effort: "medium", rationale: "統括の起動の値"}
		impl: {task: "実装と検証", provider: "claude", model: "claude-opus-5-5", effort: "medium", rationale: "worker は補助を起動しない指示のため単独で実施"}
	}
}
gates: {
	checkpoints: "なし"
	scope: "6741712 から全差分（iss-00061 と iss-00062 を1つの PR で）"
	reviewers: "standard: 独立したレビュアー（quality-gate-reviewer）と Gemini の追加レビュー、全テスト・静的解析"
	second_opinion: "gemini"
	merge: "owner"
	record_paths: []
	test_commands: ["uv run --locked pytest -q", "uv run ruff check", "uv run ruff format --check", "uv run pyright", "git diff --check 6741712 HEAD"]
}
