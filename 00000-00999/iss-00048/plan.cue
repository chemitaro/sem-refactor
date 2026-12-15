package spec
steps: {
 "S-01": {title: "安全に注釈付き参照元を移動する", realizes: ["R-01","R-02","F-01"], status: "done", session: "impl", text: "T-01〜03 を順に Red→Green。uv run pytest tests/test_python_move_file.py で全条件を満たし、全検査合格で完了。途中審査なし。"}
}
tests: {
 "T-01": {title: "Rope で3例と複合例の既定値・後続文の位置、復元を確認", verifies: ["R-01"]}
 "T-02": {title: "実 CLI の preview と apply で合成プロジェクトの全ファイルとバイトを比較", verifies: ["R-02"]}
 "T-03": {title: "不一致と版違いで診断、無変更、計画なしを確認", verifies: ["F-01"]}
}
execution: sessions: {
 spec: {task: "仕様", provider: "codex", model: "gpt-6.3-astra", effort: "high", rationale: "統括が指定"}
 impl: {task: "実装と検証", provider: "codex", model: "gpt-6.3-astra", effort: "high", rationale: "依頼により同じ担当が単独で実施"}
}
gates: {
 checkpoints: "なし"
 scope: "開始コミット ce5989dd99473a2b50b118a39bc739c97f556440 からの全差分。版の制限、位置、診断、対象の非汚染を重点確認"
 reviewers: "review-run で仕様 anthropic claude-opus-5-5 high、最終 anthropic claude-opus-5-5 medium。各回とも別に google gemini-web neon 推論指定なしを並行実行"
 second_opinion: "none"
 merge: "owner"
 record_paths: []
 test_commands: ["SEM_REFACTOR_E2E=1 uv run --locked pytest -q", "cd backends/typescript && npm exec --yes --package=pnpm@10.34.5 -- pnpm run check", "uv run ruff check", "uv run ruff format --check", "uv run pyright", "git diff --check ce5989d HEAD"]
}
