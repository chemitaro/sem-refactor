package spec

// 計画（Issue）。作業しながら、手順の status をここで更新する。

goal: "move-file の import の位置と空ファイルの保持、エスケープしたドットの残りの参照の検出を、失敗を再現するテストを先に書いて直し、文書を足して、最終品質ゲートと PR の CI に合格する。"

// 各手順は TDD（tdd スキル）で、先にテストを書いて失敗を見てから実装する。各手順の終わりに test_commands を通してコミットする。
// 開始のコミットは main の 98587ea から作る作業ブランチ chemitaro/iss-00042 の HEAD（タスク担当が state に記録する）。Node.js 20 以上を PATH の先頭に置いて実行する（機械のパスはコミットしない）。
// 既存のテストを消したり緩めたりしない（F-01）。design D-01 が名指しする1件の期待の更新だけを許す。ほかの書き換えが要ると判断したら、止まってタスク担当に問う。
steps: {
	"S-01": {title: "move-file の間だけ import をその場で書き換える（D-01）: engine.py の context manager と3つの呼び出し、tests/test_python_move_file.py の (a)〜(f)、relative.py の期待の更新、変異の確かめの記録。確かめ: T-01、T-02、T-03。完了: test_commands が通る。区切りのレビューなし", realizes: ["R-01", "R-02", "R-03", "F-01"], status: "todo", session: "impl"}
	"S-02": {title: "エスケープしたドットの照合（D-02）: leftover.py の _matcher、tests/test_leftover.py の2つの場合、docs/reference.md の説明。確かめ: T-04。完了: test_commands が通る。区切りのレビューなし", realizes: ["R-04", "F-01"], status: "todo", after: ["S-01"], session: "impl"}
	"S-03": {title: "文書（D-03）: SKILL.md の誤りの表と手順4・5、README の Known limitations、tests/test_docs.py のテスト。確かめ: T-05。完了: test_commands が通る。区切りのレビューなし", realizes: ["R-05"], status: "todo", after: ["S-02"], session: "spec"}
}

tests: {
	"T-01": {title: "import の位置（tests/test_python_move_file.py）: sys.path の操作の後に、移すモジュールを名指す import（行末のコメント、括弧の折り返しを含む）を持つ env.py で、モジュールの移動・パッケージの移動・同じ親の中の改名の3つの経路のそれぞれで、新しい内容が元の内容のパスの置き換えだけとバイトで一致する。`from pkg.old import rec` の形は、文が sys.path の操作の後に残り、import 以外の行が変わらない（D-01 (f)）。D-01 の変異で (a)・(b) が落ちる", verifies: ["R-01", "F-01"]}
	"T-02": {title: "改行だけの __init__.py（tests/test_python_move_file.py）: パッケージの移動で、移した `__init__.py` の中身が `\\n` のまま（edit が無いか新しい内容が `\\n`）。D-01 の変異で落ちる", verifies: ["R-02"]}
	"T-03": {title: "move-symbol の不変と設定の復帰: 既存の move-symbol と rename-symbol のテストが書き換えずに通り、move_module の成功と例外の後に prefs.pull_imports_to_top が True に戻る。integration の relative.py の期待だけを更新して全体が通る", verifies: ["R-03", "F-01"]}
	"T-04": {title: "残りの参照（tests/test_leftover.py）: `pkg[.]old`・`pkg\\.old`・`pkg\\\\.old`・`pkg[.]old[.]sub` の4行に pkg.old の警告、`pkg[.]older`・`mypkg[.]old`・`pkg_old` には出ない。既存の場合の結果は変わらない", verifies: ["R-04", "F-01"]}
	"T-05": {title: "文書（tests/test_docs.py）: SKILL.md の Reading errors の節に STATE_DIR_UNWRITABLE と SEM_REFACTOR_STATE_DIR、手順の節に `[.]`・`\\.`・タプル・`Path`・`--select I`・走査するテストの件数、README の Known limitations の Python の節に pull_imports_to_top・改行だけのファイル・`from pkg.old import rec` の作り直し、General の節に `[.]`・`Path`（design D-03）。README の e2e のテストと test_docs_have_no_machine_specific_paths が通る", verifies: ["R-05"]}
}

verification: """
	各手順で test_commands を通してからコミットする。区切りのレビューは置かない（3手順が互いに独立した小さな修正で、後の手順が依る境界を先の手順が決めないため。最終品質ゲートが全体を見る）。
	最後に final-quality-gate を開始のコミットから1回行い、PR の CI の合格を確かめる。マージの後、この開発環境へ導入して、再現の fixture（sys.path の後の import と改行だけの __init__.py）で preview を手で確かめる（利用者の指示 2026-12-04）。
	"""

rollback: "PR のマージのコミットを revert すれば元に戻る。"

exit: "PR の CI が合格し、最終品質ゲートの closure.md が合格のコミットを指し、マージして、手の確かめを report.md に記録した。"

execution: {
	sessions: {
		spec: {task: "仕様化、S-03（Skill と README の文書）、最終品質ゲート・PR・マージ（タスク担当）", model: "opus", effort: "high", rationale: "利用者との会話のセッション（Claude Opus 5.5、推論 high）がそのままタスク担当になった（事実の記録）。方針 §2 のタスク担当 × standard は medium で、それ以上。S-03 は Skill の文書を書く手順なので、方針 §2 の注のとおりタスク担当が書く"}
		impl: {task: "S-01・S-02 の実装（implement に従う。Orca の worker、provider codex）", model: "gpt-6.2-sol", effort: "medium", rationale: "方針 §2 の実装担当（テストで確かめられる実装）× standard。本人の言葉（2026-12-04）:『コーディングについては基本的にGPT-6.2ソルを活用するようにしてください。』。タスク担当と別の提供元なので、別のセッションにする"}
	}
	reviews: {
		spec: {role: "仕様のレビュー（spec-reviewer）", after: "S-01", model: "opus", effort: "medium"}
		gate: {role: "最終品質ゲート（quality-gate-reviewer）", after: "S-03", model: "opus", effort: "medium"}
	}
}

// 仕様のレビューは実装の前に行う。CUE の reviews.after は手順を指す必要があるので S-01 と書くが、実際の時機は S-01 の前。

gates: {
	checkpoints: {}
	final_quality_gate: {
		scope:        "開始のコミットから S-03 の終わりまでの全変更"
		perspectives: ["requirements-closure", "test-adequacy（D-01 の変異の記録を含む）", "behavior-preservation（move-symbol・rename-symbol と既存の move-file の結果が変わらないこと、Rope の設定の復帰）", "target-non-pollution（init-00001 R-01）", "public-oss-boundary（機械固有のパス、非公開のプロジェクトの名前を入れない）", "docs-accuracy（README・SKILL.md の記述が実際の動きと一致）"]
		test_commands: [
			"uv sync --locked",
			"cd backends/typescript && pnpm install --frozen-lockfile && pnpm run check",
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
	merge_permission: "本人の言葉『このMVPの作成についてはプルリクエストのマージ許可を統括あなた自身に付与します。ユーザーはプルリクエストを確認しないし、マージ可否の判断もしません。あなた自身で自己診断して進めてください。』（2026-12-04、統括セッションの会話。init-00001 の下の作業）。epic-00041 は init-00001 の下なので同じ許可による。マージはタスク担当が行う"
}

// record_paths が空なのは、報告（report.md）と仕様が SpecDock のカタログ（自動の保存）にあり、PR のブランチに記録だけのコミットが要らないため。
// main が先に進んだら、PR の前に `git merge origin/main` で取り込み、test_commands を通し直す（force push と rebase の公開はしない）。
