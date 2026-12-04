package spec

// 計画（Issue）。作業しながら、手順の status をここで更新する。

goal: "統合核の残りの弱い点（置き換え直前の照合の退行テスト、肥大化した退避、作成直後の失敗、TMPDIR の残り）と `--version` を、失敗を再現するテストを先に書いて直し、`BACKUP_CORRUPT` を文書に足して、最終品質ゲートと PR の CI に合格する。"

// 各手順は TDD（tdd スキル）で、先にテストを書いて失敗を見てから実装する（S-04 はテストだけの手順なので、design D-03 の変異で失敗を見る）。各手順の終わりに test_commands を通してコミットする。
// 開始のコミットは main の 0c2e6b1（ブランチ chemitaro/iss-00037）。Node.js 20 以上を PATH の先頭に置いて実行する（機械のパスはコミットしない）。
// CLI を子プロセスで起動する新しいテストは、iss-00015 の e2e と同じく、許可した環境変数だけを渡し、出力に環境変数の値を出さない。対象と状態ディレクトリ（SEM_REFACTOR_STATE_DIR）は一時ディレクトリの中に作る。
// 既存のテストを消したり緩めたりしない（F-01）。design D-04 が名指しする2件の既存のテストの更新だけは許す。ほかの書き換えが要ると判断したら、止まってタスク担当に問う。
steps: {
	"S-01": {title: "`--version`（D-01）: cli.py と docs/reference.md の Commands の文。確かめ: T-01。完了: test_commands が通る。区切りのレビューなし", realizes: ["R-01"], status: "done", session: "impl"}
	"S-02": {title: "大きさで打ち切る退避の読み込み（D-04）: apply.py の BackupFile・_backup・manifest・_read_backup と docs/reference.md の manifest の説明。確かめ: T-03。完了: test_commands が通る。区切りのレビューなし", realizes: ["R-04", "F-02", "F-01"], status: "done", after: ["S-01"], session: "impl"}
	"S-03": {title: "作成と控えを1つにする部品（D-05）: state.make_owned_state_directory と、save_plan・_backup・backend の作業ディレクトリでの使用。確かめ: T-04。完了: test_commands が通る。区切りのレビューなし", realizes: ["R-05", "F-01"], status: "done", after: ["S-02"], session: "impl"}
	"S-04": {title: "置き換え直前の照合の退行テスト（D-03）: tests/test_apply.py の4件と、4つの変異の確かめの記録。確かめ: T-02。完了: 変異のない今のコードで4件が通り、各変異で少なくとも1件が失敗したことを report.md に書き、test_commands が通る。区切りのレビューなし", realizes: ["R-03", "F-01"], status: "doing", after: ["S-03"], session: "impl"}
	"S-05": {title: "バックエンドの TMPDIR（D-06）: backend.py の子の環境、tests/fake_backend.py の mode、TS の時間切れと CLI の SIGKILL のテスト、docs/reference.md の状態ディレクトリの文。確かめ: T-05、T-06。完了: test_commands が通る。区切りのレビューなし", realizes: ["R-06", "F-01"], status: "todo", after: ["S-04"], session: "impl"}
	"S-06": {title: "`BACKUP_CORRUPT` の文書（D-02）: README の Troubleshooting の表、skills/semantic-refactoring/SKILL.md の Reading errors の表、tests/test_docs.py のテスト。確かめ: T-07。完了: test_commands が通る。区切りのレビューなし", realizes: ["R-02", "F-02"], status: "todo", after: ["S-05"], session: "spec"}
}

tests: {
	"T-01": {title: "`sem-refactor --version`（tests/test_cli.py）: 終了コード 0、標準出力が `sem-refactor ` ＋ importlib.metadata.version(\"sem-refactor\") ＋改行、標準エラーが空。PackageNotFoundError のとき __version__ を返す（_package_version の単体）。test_reference_matches_cli_help_and_errors と既存の test_help が通る", verifies: ["R-01"]}
	"T-02": {title: "置き換え直前の照合（tests/test_apply.py）: edit と restore_replaced × 同じ大きさで mtime の違う書き換え・mtime を戻した大きさの違う書き換えの4件で、書き換えた一時ファイルが対象に置かれず、誤りが今の仕様どおり（changed_during_apply）で、一時ファイルが残らない。4つの変異のそれぞれで少なくとも1件が失敗する（report.md の記録）", verifies: ["R-03", "F-01"]}
	"T-03": {title: "退避の大きさ（tests/test_apply.py）: 記録より大きい退避で戻しが BACKUP_CORRUPT（終了コード 6）、details に backup_dir・corrupt・unrestored、対象は戻されず退避の中身もほかの内容も書かれない、退避の fd への os.read の要求の合計が記録＋1 以下。小さくなった退避も BACKUP_CORRUPT。manifest の各項目に size があり、成功の apply と既存の戻しのテストが通る", verifies: ["R-04", "F-02", "F-01"]}
	"T-04": {title: "作成直後の控えの失敗（tests/test_state.py、tests/test_apply.py、tests/test_backend.py）: 計画・退避の試み・作業ディレクトリの3か所で、作ったばかりのディレクトリへの state_directory_identity だけを失敗させると STATE_DIR_UNWRITABLE（終了コード 4）、親に新しいディレクトリが残らず、対象が変わらない。既存の SIGINT と片付けのテスト（iss-00027 の T-13）が通る", verifies: ["R-05", "F-01"]}
	"T-05": {title: "子の TMPDIR（tests/test_backend.py）: 偽のバックエンドが、TMPDIR が cwd の実パスと等しいかの真偽だけを返し、真になる（値は出力しない）。状態ディレクトリの tmp/ に前もって置いた別の名前のディレクトリが、実行の後も残る", verifies: ["R-06", "F-01"]}
	"T-06": {title: "TypeScript の一時領域（tests/test_typescript_timeout.py、CI=1 で飛ばさない）: 応答しない偽の tsserver で、統合核から小さい --timeout の実行が BACKEND_TIMEOUT になり、テストの TMPDIR にも状態ディレクトリの tmp/ にも何も残らない。CLI の pid だけを、状態ディレクトリの tmp/*/sem-refactor-ts-* ができた後に SIGKILL しても、テストの TMPDIR に sem-refactor-ts-* がない（後でバックエンドの群れを止めて片付ける）", verifies: ["R-06"]}
	"T-07": {title: "文書（tests/test_docs.py）: README の Troubleshooting の節と SKILL.md の Reading errors の節に BACKUP_CORRUPT、backup_dir、unrestored がある。README の e2e のテスト（test_docs、test_readme_e2e_support）と test_docs_have_no_machine_specific_paths が通る", verifies: ["R-02", "F-02"]}
}

verification: """
	各手順で test_commands を通してからコミットする。区切りのレビューは置かない（6手順が互いに独立した小さな補強で、後の手順が依る境界を先の手順が決めないため。最終品質ゲートが全体を見る）。
	最後に final-quality-gate を開始のコミット 0c2e6b1 から1回行い、PR の CI（Linux・macOS × Python 3.11・3.14 の checks と Linux・macOS の e2e の6つ）の合格を確かめる。
	"""

rollback: "PR のマージのコミットを revert すれば元に戻る（--version、退避の大きさ、作成の部品、子の TMPDIR、テスト、文書の文がなくなる）。"

exit: "PR の CI が合格し、最終品質ゲートの closure.md が合格のコミットを指し、統括に報告した（マージは統括）。"

execution: {
	sessions: {
		spec: {task: "仕様化、S-06（Skill と README の文書）、最終品質ゲート・PR（タスク担当）", model: "opus", effort: "medium", rationale: "統括（Opus 5.5、run_ba7f3dbc9ec4）が起動。方針 §2 のタスク担当 × standard。S-06 は Skill の文書を書く手順なので、方針 §2 の注のとおりタスク担当が書く"}
		impl: {task: "S-01〜S-05 の実装（implement に従う。Orca の worker、provider codex）", model: "gpt-6.2-sol", effort: "medium", rationale: "方針 §2 の実装担当（テストで確かめられる実装）× standard。本人の言葉（2026-12-04、統括の依頼書）:『コーディングについては基本的にGPT-6.2ソルを活用するようにしてください。』。手順が5つでタスク担当と別の提供元なので、別のセッションにする"}
	}
	reviews: {
		spec: {role: "仕様のレビュー（spec-reviewer）", after: "S-01", model: "opus", effort: "medium"}
		gate: {role: "最終品質ゲート（quality-gate-reviewer）", after: "S-06", model: "opus", effort: "medium"}
	}
}

// 仕様のレビューは実装の前に行う。CUE の reviews.after は手順を指す必要があるので S-01 と書くが、実際の時機は S-01 の前。

gates: {
	checkpoints: {}
	final_quality_gate: {
		scope:        "開始のコミット 0c2e6b1 から S-06 の終わりまでの全変更"
		perspectives: ["requirements-closure", "test-adequacy（D-03 の変異の記録を含む）", "data-safety（apply の戻し、退避の読み込み、F-01 の既存の検査が弱まっていないこと）", "process-safety（作業ディレクトリと子の TMPDIR、SIGKILL の後の片付け、ほかの実行を消さない）", "target-non-pollution（init-00001 R-01）", "public-oss-boundary（環境変数の値を出力しない、機械固有のパスを入れない）", "ci-portability（macOS と Linux）"]
		test_commands: [
			"uv sync --locked",
			"cd backends/typescript && pnpm install --frozen-lockfile && pnpm run check",
			"cd backends/typescript && pnpm run build && cd ../.. && git diff --exit-code -- src/sem_refactor/backends/typescript/backend.mjs",
			"uv run ruff check",
			"uv run ruff format --check",
			"uv run pyright",
			"CI=1 uv run pytest",
			"SEM_REFACTOR_E2E=1 uv run pytest tests/e2e -v",
			"git diff --check 0c2e6b1",
		]
		record_paths:   []
		second_opinion: "none"
		reviewer:       "quality-gate-reviewer opus / medium"
	}
	merge:            "agent"
	merge_permission: "本人の言葉『このMVPの作成についてはプルリクエストのマージ許可を統括あなた自身に付与します。ユーザーはプルリクエストを確認しないし、マージ可否の判断もしません。あなた自身で自己診断して進めてください。』（2026-12-04、統括セッションの会話。統括の依頼書）。マージは統括が行う"
}

// record_paths が空なのは、報告（report.md）と仕様が SpecDock のカタログ（自動の保存）にあり、PR のブランチに記録だけのコミットが要らないため。
// test_commands は Node.js 20 以上が PATH の先頭にある端末で実行する（CI=1 で TypeScript のテストを飛ばさない）。
// main が先に進んだら、PR の前に `git merge origin/main` で取り込み、test_commands を通し直す（force push と rebase の公開はしない）。
