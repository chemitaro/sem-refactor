package spec

// 計画（Issue）。作業しながら、手順の status をここで更新する。

goal: "`install-skill --force` の別名の入れ子の拒否、README の既存の Claude Code の Skill の案内、揺れたテストの安定化を、安全の検査を弱めずに入れ、最終品質ゲートと PR の CI（6つのジョブ）に合格する。"

// 各手順は TDD（tdd スキル）で、先に失敗を再現するテスト（S-03 は揺れの再現の記録）を見てから直す。各手順の終わりに test_commands を通してコミットする。
// 開始のコミットは 20faa5c（main、iss-00015 のマージ）。
steps: {
	"S-01": {title: "入れ子の判定（D-01）。先に D-04 の R-01 のテスト（別名の下・別名の祖先・初めての導入・--dry-run、判定の単体のテストの両方の向き、区別する FS での成功）を書いて失敗を見てから `_paths_overlap` を入れる。確かめ: T-01、T-02、T-05。完了: test_commands が通る。区切りのレビューなし", realizes: ["R-01", "F-01", "F-02"], status: "done", session: "impl"}
	"S-02": {title: "README の Agent Skill の節（D-02）。先に tests/test_docs.py の検査（D-04）を書いて失敗を見てから README を直す。確かめ: T-03。完了: test_commands と README の e2e が通る。区切りのレビューなし", realizes: ["R-02"], status: "done", after: ["S-01"], session: "impl"}
	"S-03": {title: "揺れるテスト（D-03）。先に Linux のコンテナと負荷で揺れを再現して記録し、テストの側の待ち方を直し、macOS と Linux のコンテナで 30 回ずつ繰り返して記録する。確かめ: T-04、T-05。完了: test_commands が通り、繰り返しの記録がある。区切りのレビューなし", realizes: ["R-03", "F-01"], status: "done", after: ["S-02"], session: "impl"}
}

tests: {
	"T-01": {title: "大文字小文字を区別しない一時ディレクトリ（区別するなら skip）で、SEM_REFACTOR_STATE_DIR を <target> の別名・導入先の別名の下に向けると、--force の衝突あり・再導入・--dry-run・導入先のない初めての導入のどれも STATE_DIR_INSIDE_TARGET（3）で、<target> と状態ディレクトリの中身（作られないことを含む）が変わらない", verifies: ["R-01", "F-02"]}
	"T-02": {title: "`_paths_overlap` の単体のテスト: is_case_insensitive を偽・真に差し替え、大文字小文字だけ違うパス（存在しない成分を含む）が、偽で重ならず、真で重なる。NFC と NFD だけ違う成分（存在しない成分を含む）も、真で重なり偽で重ならない。同じパス・中のパス・外のパス・接頭辞の文字列だけ同じ兄弟（`state` と `state2`）を確かめる。is_case_insensitive が PermissionError を上げると STATE_DIR_INSIDE_TARGET で止まり何も書かない。区別するファイルシステム（区別しないなら skip）で大文字小文字だけ違う別の場所の状態ディレクトリの --force が成功する", verifies: ["R-01", "F-02"]}
	"T-03": {title: "README: Agent Skill の節に `ls -ld ~/.claude/skills/semantic-refactoring`、`mv `、`ln -sfn` がある。extract_blocks の名前の列と skill の囲み（install-skill、mkdir -p、ln -sfn の3行）が変わらない。機械固有の絶対パスがない。README の e2e（SEM_REFACTOR_E2E=1）が通る", verifies: ["R-02"]}
	"T-04": {title: "揺れの確認: 直す前に Linux のコンテナ（負荷つき）で失敗を観測した記録（再現しなければ R-03 の受け入れのとおり CI の記録と原因の測定）。偽の子の寿命が待ちの上限と時間制限の合計より十分長いこと。直した後、test_backend_pipe_and_child_lifetime の全ケース、test_rename_race_checks_ctime_even_when_mtime_was_restored、test_move_detects_changed_ctime_even_when_mtime_was_restored の全ケース（と寄せた test_move_symbol_checks_ctime_after_planning）が macOS と Linux のコンテナでそれぞれ 30 回すべて通る記録（コマンド、環境、回数、結果）", verifies: ["R-03"]}
	"T-05": {title: "退行なし: 既存の全テスト（uv run pytest）が通り、差分で、本体（src/ の skill_installer.py 以外、backends/）が変わらず、既存のテストの主張が消えたり緩んだりしていない", verifies: ["F-01"]}
}

verification: """
	各手順で test_commands を通してからコミットする。S-02 以降は README の e2e（`SEM_REFACTOR_E2E=1 uv run pytest tests/e2e -v`、ネットワークが要る）も手元で通す。S-03 は繰り返しの記録を `.workbench` に残し、要約を report.md に写す。
	区切りのレビューは置かず、最後に final-quality-gate を開始のコミット 20faa5c から1回行い、PR の CI（checks の4ジョブと e2e の2ジョブ。x86_64 の ubuntu を含む）の合格を確かめる。
	"""

rollback: "1つの PR なので、マージのコミットを revert すれば元に戻る。"

exit: "PR の CI の6つのジョブが合格し、最終品質ゲートの closure.md が合格のコミットを指し、繰り返しの記録が report.md にあり、統括に報告した（マージは統括）。"

gates: {
	checkpoints: {}
	checkpoints_reason: "standard で手順が3つと小さく、公開の契約を変えないため、区切りのレビューを置かず、最終品質ゲートで全体を見る"
	final_quality_gate: {
		scope:          "開始のコミット 20faa5c から S-03 の終わりまでの全変更"
		perspectives:   ["requirements-closure（epic-00026 R-11〜R-13 と F-03）", "safety-regression（入れ子の判定の誤りで --force が入れ替えに進まないか、既存の安全の検査とテストの主張が弱まっていないか）", "test-adequacy（揺れの原因に効いているか。大文字小文字の判定の両方の向き）", "docs-accuracy（README の手順が実際の ln・ls の動きと合うか）", "public-oss-boundary"]
		test_commands:  ["uv sync --locked", "uv run ruff check", "uv run ruff format --check", "uv run pyright", "uv run pytest", "SEM_REFACTOR_E2E=1 uv run pytest tests/e2e -v", "git diff --check 20faa5c"]
		record_paths:   []
		second_opinion: "none"
		reviewer:       "quality-gate-reviewer opus / medium"
	}
	merge:            "agent"
	merge_permission: "本人の言葉『このMVPの作成についてはプルリクエストのマージ許可を統括あなた自身に付与します。ユーザーはプルリクエストを確認しないし、マージ可否の判断もしません。あなた自身で自己診断して進めてください。』（2026-12-04、統括セッションの会話。統括の依頼書）。マージは統括が行う"
}

// record_paths が空なのは、報告（report.md）と仕様が SpecDock のカタログ（別のブランチ、自動の保存）にあり、PR のブランチに記録だけのコミットが要らないため。

execution: {
	sessions: {
		spec: {task: "仕様化と、最終品質ゲート・PR（タスク担当）", model: "opus", effort: "medium", rationale: "統括（Opus 5.5 / medium、run_ba7f3dbc9ec4）が起動。方針 §2 のタスク担当 × standard"}
		impl: {task: "S-01〜S-03 の実装（implement に従う。Orca の worker、provider codex）", model: "gpt-6.2-sol", effort: "medium", rationale: "方針 §2 の実装担当（テストで確かめられる実装）× standard。本人の言葉（2026-12-04、統括の依頼書）:『コーディングについては基本的にGPT-6.2ソルを活用するようにしてください。』。README の追記は利用者向けの文書でエージェントへの指示ではなく、テストで確かめるので同じ実装担当が書く。手順は3つだが provider が違うので別のセッションにする"}
	}
	reviews: {
		spec: {role: "仕様のレビュー（spec-reviewer）", after: "S-01", model: "opus", effort: "medium"}
		gate: {role: "最終品質ゲート（quality-gate-reviewer）", after: "S-03", model: "opus", effort: "medium"}
	}
}

// 仕様のレビューは S-01 の前に行う。CUE の reviews.after は手順を指す必要があるので S-01 と書くが、実際の時機は S-01 の前。
