package spec
steps: {
 "S-01": {title: "変更ファイルの先頭を保護", realizes: ["R-01"], status: "done", session: "impl", text: "合成入力で preview と apply を試し、各ファイルの先頭順とコンパイル成功を確認。"}
 "S-02": {title: "構文違反の計画を拒否", realizes: ["R-02","F-01"], status: "done", session: "impl", text: "書換え結果に構文違反を与え、計画失敗と診断を確認する。変更なしの対照と全試験も確認。"}
 "S-03": {title: "型依存をガード内に保つ", realizes: ["R-03"], status: "done", session: "impl", text: "合成コードで移動後の import 元、ガードと読み込みを確かめる。"}
 "S-04": {title: "追加した import の検証", realizes: ["R-04"], status: "done", session: "impl", text: "結果検査で欠落と型専用を拒否し、正しい再公開を許すことを確認。全試験を実施。"}
 "S-05": {title: "偽の循環と衝突の回帰防止", realizes: ["R-05"], status: "done", session: "impl", text: "CLI の合成入力で移動元から移動先への依存を残して移動。型専用名と実行時名の両方向、異なる定義、件数の表示を確認し、全試験と変更全域のゲートを再実施。"}
 "S-06": {title: "定義順の補正と静的検査", realizes: ["R-06"], status: "doing", session: "impl", text: "合成入力で複数依存を持つクラスを移動して読み込む。変更した各ファイルで順序違反を拒否し遅延参照を許可する。全範囲の最終ゲートを通す。"}
}
tests: {
 "T-01": {title: "移動先・移動元・参照元のヘッダーと import の順序", verifies: ["R-01"]}
 "T-02": {title: "変更した結果だけを検査し、文法違反や future の位置違反で計画が返らない", verifies: ["R-02","F-01"]}
 "T-03": {title: "型専用名を注釈に使うクラスを future 文のない既存・新規の移動先へ移し、future annotations の配置と実行時の読み込みを確認。別名、既存ガード、衝突の拒否も確認", verifies: ["R-03"]}
 "T-04": {title: "追加した名前の欠落、型専用、定義、再公開、動的生成の区別", verifies: ["R-04"]}
 "T-05": {title: "date を型専用で移し偽循環を防ぐ。実行時に必要な同一定義の昇格と再利用、移動先自身が定義する型の再利用、別の定義での拒否、1件と複数件の表示", verifies: ["R-05"]}
 "T-06": {title: "複数の依存型とクラス本体・既定値・基底、参照元の順序違反、前方の利用と循環、遅延評価の対照、既存の確定違反とモジュール属性・動的束縛の対照", verifies: ["R-06"]}
}
execution: sessions: {
 spec: {task: "仕様", provider: "codex", model: "gpt-6.3-astra", effort: "high", rationale: "統括指定"}
 impl: {task: "実装と検証", provider: "codex", model: "gpt-6.3-astra", effort: "high", rationale: "単独実施の派遣指示"}
}
gates: {
 checkpoints: "なし"
 scope: "7a40be6 から全差分。ヘッダー、構文エラー時の停止、無変更ファイルへの影響を確認"
 reviewers: "review-run anthropic claude-opus-5-5 仕様 high、最終 medium。各回 google gemini-web neon 推論指定なしを並行実行"
 second_opinion: "none"
 merge: "owner"
 record_paths: []
 test_commands: ["SEM_REFACTOR_E2E=1 uv run --locked pytest -q", "cd backends/typescript && npm exec --yes --package=pnpm@10.34.5 -- pnpm run check", "uv run ruff check", "uv run ruff format --check", "uv run pyright", "git diff --check 7a40be6 HEAD"]
}
