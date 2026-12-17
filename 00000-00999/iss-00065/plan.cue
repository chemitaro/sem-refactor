package spec
steps: {
	"S-01": {title: "テスト先行で rename と move-symbol に注釈付きの引数のパッチを当てる", realizes: ["R-01"], status: "done", session: "impl"}
	"S-02": {title: "テスト先行で解析できないファイルをすべて集めて拒否する", realizes: ["R-02", "F-01"], status: "done", after: ["S-01"], session: "impl"}
	"S-03": {title: "案内と文書", realizes: ["R-03"], status: "done", after: ["S-02"], session: "impl"}
}
tests: {
	"T-01": {title: "利用者の形の最小の再現で rename-symbol と move-symbol が成功する", verifies: ["R-01"]}
	"T-02": {title: "解析できないファイル（.py 2つと .pyi 1つ）が元の位置で files に挙がる（rename-symbol、move-symbol、move-file）。move-symbol では同じファイルの `from pkg.models import VerifiedPrincipal, Other` が分割されても元の行で挙がる。hint", verifies: ["R-02"]}
	"T-03": {title: "収集が0件のときは ENGINE_ERROR のまま（収集を空にして確かめる単体テスト）。非 NFKC の名前は engine_cannot_parse になる", verifies: ["F-01", "R-02"]}
	"T-04": {title: "文書の記載（README、reference、test_docs の理由の表の検査）", verifies: ["R-03"]}
}
execution: {
	sessions: {
		spec: {task: "仕様化", provider: "claude", model: "claude-opus-5-5", effort: "medium", rationale: "統括の起動の値"}
		impl: {task: "実装と検証", provider: "claude", model: "claude-opus-5-5", effort: "medium", rationale: "worker は補助を起動しない指示のため単独で実施"}
	}
}
gates: {
	checkpoints: "なし"
	scope: "main から全差分"
	reviewers: "standard: review-run の合否（GPT-6.3 Astra / medium）と Gemini の追加、全テスト・静的解析"
	second_opinion: "none"
	merge: "owner"
	record_paths: []
	test_commands: ["uv run --locked pytest -q", "uv run ruff check", "uv run ruff format --check", "uv run pyright", "git diff --check origin/main HEAD"]
}
