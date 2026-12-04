package spec

// 計画（Issue）。作業しながら、手順の status をここで更新する。

goal: "Python の move-symbol の後の空行（R-01）と、移動先の docstring・from __future__ の位置（R-02）を、失敗するテストを先に書いて直し、最終品質ゲートと PR の CI（6つのジョブ）に合格させる。"

// 各手順は TDD（tdd スキル）で、先にテストを書いて失敗を見てから実装する。各手順の終わりに test_commands（e2e を除く）を通してコミットする。
// 開始のコミットは 0c2e6b1（main、PR #34 のマージ）。ブランチは chemitaro/iss-00035。
steps: {
	"S-01": {title: "整形の純粋な関数 layout.tidy_module の空行の規則（D-01）。振る舞い: 継ぎ目の空行・先頭・末尾が R-01 の形になり、変更していない間と文の中は変わらない。確かめ: T-01〜T-03（uv run pytest tests/test_python_layout.py）。完了: test_commands（e2e を除く）が通りコミット。区切りのレビューなし", realizes: ["R-01", "F-01"], status: "done", session: "impl"}
	"S-02": {title: "移動先の見出しの並べ替え（D-02）。振る舞い: docstring・from __future__ より前に入ったまとまりが後ろへ移る。確かめ: T-04（uv run pytest tests/test_python_layout.py）。完了: test_commands（e2e を除く）が通りコミット。区切りのレビューなし", realizes: ["R-02", "F-01"], status: "done", after: ["S-01"], session: "impl"}
	"S-03": {title: "move_symbol への接続、R-14 の fixture、既存の期待の空行の直し（D-03、D-04）。振る舞い: バックエンドと CLI の move-symbol の結果が R-01・R-02 の形になる。確かめ: T-05〜T-08（uv run pytest tests/test_python_move_symbol_layout.py tests/test_python_integration.py tests/test_python_move_symbol.py tests/test_python_source_encoding.py）。完了: test_commands が全部通りコミット。区切りのレビューなし（最終品質ゲートで見る）", realizes: ["R-01", "R-02", "F-02"], status: "done", after: ["S-02"], session: "impl"}
}

tests: {
	"T-01": {title: "tidy_module の継ぎ目（単体、original あり）: (a) docstring・def A・def B から def A を消した final（docstring と def B の間0行）→ 2行。(b) def A・def B・def C から B を消し、A と C の間が4行の final → 2行。(c) 代入 A・B・C から B を消した final（A と C の間0行）→ 0行のまま。代入どうしの間が3行の継ぎ目 → 2行。(d) Rope が足した `from b import first` と def の間0行 → 2行。(e) 既存の移動先の def keep の前に def second が0行で入った final → 2行、import と def の間の既存の2行はそのまま。(f) 継ぎ目の間にコメントがあるとき、P の直後の空行だけが変わり、コメントとその後ろは変わらない。(g) docstring・def A・def B・def C から def C を消し、Rope が docstring と def A の間を0行にした final → docstring と def A の間が original の2行に戻り、def B の後は改行1つ。変更していない組の間でコメントが違うときは final の間のまま", verifies: ["R-01"]}
	"T-02": {title: "tidy_module の先頭と末尾（単体）: (a) 最後の def を消して末尾が `\\n\\n\\n` の final → 改行1つ。(b) 最後の文が変わらないとき、元からある末尾の空行は変わらない。(c) original が None で先頭に空行がある final → 先頭の空行が落ち、末尾は改行1つ。(d) まとまりがなく空行だけの final → 空文字列。(e) 最初の文が変わらないとき、先頭のコメント・空行は変わらない", verifies: ["R-01"]}
	"T-03": {title: "tidy_module が文の中を変えない（単体、F-01）: 関数の本体の空行、複数行の文字列の中の空行（3行以上の連続を含む）、`a = 1; b = 2` の行、変更していない代入と def の0行の並び（original と final の両方で `X = 1` の直後に `def f` が0行で続く形）が変わらない。final が構文として読めないとき、final をそのまま返す。空でない行の並びが整形の前後で同じ", verifies: ["R-01", "F-01"]}
	"T-04": {title: "tidy_module の見出しの並べ替え（単体、keep_header=True）: (a) original `\"\"\"Dest.\"\"\"\\n`、final が def second の後に docstring → docstring が先頭、2行の空行、def second、改行1つで終わり、`ast.get_docstring` が `Dest.`。(b) original が docstring と `from __future__ import annotations` と X = 1、final で def が docstring の前と、docstring と future の間に入ったもの → 先頭が docstring と future の import のまま、def は元の並びで後ろに移り、compile() が通る。(c) original が `from __future__ import annotations` だけ、final で def がその前 → future が先頭。(d) 見出しの後ろに入った（今の Rope の結果の）final では順が変わらない。(e) keep_header=False（元のファイル）では並べ替えない", verifies: ["R-02", "F-01"]}
	"T-05": {title: "バックエンドの move-symbol（R-14 の再現、tests/test_python_move_symbol_layout.py）: docstring だけで import のない a.py（def first・def second・def third、間は2行）から、(a) first を新しい b.py へ → a.py が `\"\"\"Utilities.\"\"\"\\n\\n\\ndef second():` で始まり、b.py の作成の内容が `def first():\\n    return 1\\n`。(b) third → a.py が def second の本体の後の改行1つで終わる。(c) second → a.py の first と third の間が2行で、ほかの行は元と同じ。(d) ほかの定義に依存しない first を、a.py に残る second が呼ぶ形で移し、Rope が a.py に足した `from b import first` と次の def の間が2行", verifies: ["R-01"]}
	"T-06": {title: "バックエンドの move-symbol の既存の移動先: (a) 定義だけの b.py → 移した def と def keep の間が2行。(b) `import os\\n\\nY = os\\n` の b.py へ class を移す → class と Y の間が2行、import と class の間が2行。(c) docstring だけの b.py → b.py が docstring で始まり、2行、移した def（R-02）。(d) 代入 B を代入だけの b.py へ移す → 0行の並びが今と同じ（増やさない）。(e) docstring `Dest.` の後に2行の空行と def keep が続く（import のない）b.py へ def を移す → b.py が docstring で始まり（`ast.get_docstring` が `Dest.`）、docstring・移した def・def keep のそれぞれの間が2行（R-01 と R-02 が同時に起きる形）。どれも ChangePlan の check_sources・check_destinations が通る", verifies: ["R-01", "R-02"]}
	"T-07": {title: "改行と符号化: `\\r\\n` の a.py（docstring と def 2つ）から最後の def を移すと、a.py の編集の内容が `\\r\\n` のまま docstring の後2行・末尾は `\\r\\n` 1つ。符号化の宣言（latin-1）のある a.py の編集が同じ符号化のバイト列で整う。既存の tests/test_python_source_encoding.py がそのまま通る", verifies: ["R-01", "F-02"]}
	"T-08": {title: "CLI と apply（tests/test_python_integration.py）: 新しい fixture tests/fixtures/python/move_symbol_layout で、util.py の最初・途中・最後の定義を新しいファイルへ、1つを docstring だけの notes.py へ移すプレビューと apply の後の木が期待と一致し、移した後の対象が compileall で通る。既存の move_symbol の5つの場合は、空行だけを直した期待と一致する（直す前の期待と `diff -B` で差がない）。既存のテストは消さず、条件を緩めない", verifies: ["R-01", "R-02", "F-02"]}
}

verification: """
	各手順で、先に書いたテストの失敗を確かめてから実装し、test_commands（e2e を除く）を通してコミットする。S-03 の後に e2e も通す。
	区切りのレビューはなく、最後に final-quality-gate を開始のコミット 0c2e6b1 から1回行い、PR の CI（checks の4ジョブと e2e の2ジョブ）の合格を確かめる。
	"""

rollback: "バックエンドの整形の PR なので、マージのコミットを revert すれば元の出力に戻る（状態や計画の形は変えない）。"

exit: "PR の CI（6つのジョブ）が合格し、最終品質ゲートの closure.md が合格のコミットを指し、統括に報告した（マージは統括が行う）。"

gates: {
	checkpoints: {}
	final_quality_gate: {
		scope:          "開始のコミット 0c2e6b1 から S-03 の終わりまでの全変更"
		perspectives:   ["requirements-closure（epic-00026 の R-15、統括が足した R-02、F-03）", "safety-regression（check_result と既存の検査を弱めていないか、既存のテストと fixture の書き換えが空行だけか）", "test-adequacy（修正の前に失敗するか）", "public-oss-boundary"]
		test_commands:  ["uv sync --locked", "uv run ruff check", "uv run ruff format --check", "uv run pyright", "uv run pytest", "SEM_REFACTOR_E2E=1 uv run pytest tests/e2e -v", "git diff --check 0c2e6b1"]
		record_paths:   []
		second_opinion: "none"
		reviewer:       "quality-gate-reviewer opus / medium"
	}
	merge:            "agent"
	merge_permission: "本人の言葉『このMVPの作成についてはプルリクエストのマージ許可を統括あなた自身に付与します。ユーザーはプルリクエストを確認しないし、マージ可否の判断もしません。あなた自身で自己診断して進めてください。』（2026-12-04、統括セッションの会話。統括の依頼書）。マージは統括が行う"
}

// checkpoints が空なのは、手順が3つで、S-01・S-02 が純粋な関数の単体で閉じ、S-03 の接続を最終品質ゲートで見れば足りるため（standard）。
// record_paths が空なのは、報告（report.md）と仕様が SpecDock のカタログ（別のブランチ、自動の保存）にあり、PR のブランチに記録だけのコミットが要らないため。

execution: {
	sessions: {
		spec: {task: "仕様化、最終品質ゲート、PR（タスク担当）", model: "opus", effort: "medium", rationale: "統括（Opus 5.5、run_ba7f3dbc9ec4）が起動。方針 §2 のタスク担当 × standard"}
		impl: {task: "S-01〜S-03 の実装（implement に従う。Orca の worker、provider codex）", model: "gpt-6.2-sol", effort: "medium", rationale: "方針 §2 の実装担当（テストで確かめられる実装）× standard。本人の言葉（2026-12-04、統括の依頼書）:『コーディングについては基本的にGPT-6.2ソルを活用するようにしてください。あなた自身がオーケストレーションし、タスクの担当はオーパス5.5に割り振った上で、コーディングはGPT-6.2ソルにコーディングを依頼するようにしてほしいです。』"}
	}
	reviews: {
		spec: {role: "仕様のレビュー（spec-reviewer。standard なので2人目なし）", after: "S-01", model: "opus", effort: "medium"}
		gate: {role: "最終品質ゲート（quality-gate-reviewer。standard なので2人目なし）", after: "S-03", model: "opus", effort: "medium"}
	}
}

// 仕様のレビューは S-01 の前に行う。CUE の reviews.after は手順を指す必要があるので S-01 と書くが、実際の時機は S-01 の前。
// 実装担当は1つのセッション（impl）で S-01〜S-03 を順に行い、S-03 の後に止まって HEAD を報告する。
