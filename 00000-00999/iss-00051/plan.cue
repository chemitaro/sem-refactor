package spec
steps: {
 "S-01": {title: "親の定義後に移動し不要な逆向き依存を防ぐ", realizes: ["R-01","R-02","F-01"], status: "doing", session: "impl", text: "合成入力で CLI の Red を確認し、定義順と依存を順に修正。実際の import と全試験で確認する。"}
}
tests: {
 "T-01": {title: "親子の移動を preview・apply し参照元から読み込む", verifies: ["R-01"]}
 "T-02": {title: "移動元だけが依存する場合と他の公開名のある場合", verifies: ["R-02"]}
 "T-03": {title: "実依存による新規循環と公開中の移動対象は拒否", verifies: ["F-01"]}
}
execution: sessions: {
 spec: {task: "仕様", provider: "codex", model: "gpt-6.3-astra", effort: "high", rationale: "統括指定"}
 impl: {task: "実装と検証", provider: "codex", model: "gpt-6.3-astra", effort: "high", rationale: "統括指定の単独実施"}
}
gates: {
 checkpoints: "なし"
 scope: "e57c261 から全差分。移動後の依存、定義順、実行時の動作と安全検査を確認"
 reviewers: "最終 review-run anthropic claude-opus-5-5 medium と google gemini-web neon 推論指定なしを並行実行"
 second_opinion: "none"
 merge: "owner"
 record_paths: []
 test_commands: ["SEM_REFACTOR_E2E=1 uv run --locked pytest -q", "cd backends/typescript && npm exec --yes --package=pnpm@10.34.5 -- pnpm run check", "uv run ruff check", "uv run ruff format --check", "uv run pyright", "git diff --check e57c261 HEAD"]
}
