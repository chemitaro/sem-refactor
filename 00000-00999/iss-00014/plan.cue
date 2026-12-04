package spec

// 計画（Issue）。作業しながら、手順の status をここで更新する。

goal: "同梱の Skill（SKILL.md とラッパー）と `install-skill` を、一時ディレクトリの HOME と状態ディレクトリの上のテストで R-01〜R-04 と F-01〜F-03 を確かめた状態で main に入れる。"

// S-02 以降は TDD（tdd スキル）で、先にテストを書いて失敗を見てから実装する。各手順の終わりに、その時点の test_commands を通してコミットする。
// 開始のコミットは 7ae5784（main、iss-00007 のマージ）。
steps: {
	"S-01": {title: "SKILL.md の本文を D-01 のとおりに書く（指示の文書なので、方針 §2 によりタスク担当が書く）。確かめ: 書いた後、S-02 の T-01 が通ること。完了: skills/semantic-refactoring/SKILL.md がコミットされ、test_commands が通る。区切りのレビューなし", realizes: ["R-01"], status: "done", session: "owner"}
	"S-02": {title: "ラッパー scripts/sem-refactor（D-01、Git のモード 100755）と、SKILL.md とラッパーのテスト（T-01、T-02）。完了: test_commands が通る。区切りのレビューなし", realizes: ["R-01", "R-02"], status: "done", after: ["S-01"], session: "impl"}
	"S-03": {title: "pyproject.toml の force-include と bundled_skill（D-02）、plan_install と install_skill（D-03、D-04）。確かめ: T-03〜T-07。完了: test_commands が通る。区切りのレビューなし", realizes: ["R-03", "F-01", "F-02", "F-03"], status: "doing", after: ["S-02"], session: "impl"}
	"S-04": {title: "CLI の install-skill（D-05）と README の開発の節（D-06）。確かめ: T-08。完了: test_commands が通り、全受け入れの条件にテストがある", realizes: ["R-03", "R-04"], status: "todo", after: ["S-03"], session: "impl"}
}

tests: {
	"T-01": {title: "SKILL.md: frontmatter（先頭の --- の間を読み、name が semantic-refactoring、description が空でない）、`## Workflow` の節の中で、`move-file` → `diff_path` → `apply --root` → `pyright` か `tsc --noEmit` → `rg -n` の初出の位置が昇順（部分の語に一致しないよう、この字句で探す）、本文の大文字の code（バッククォートの中の [A-Z][A-Z_]{3,} の語）がすべて errors.ERROR_EXIT_CODES か LEFTOVER_REFERENCE・LEFTOVER_SCAN_UNAVAILABLE にある、死角の語（import_module、mock.patch、import.meta.glob、vi.mock、exports、tsconfig）がある、150 行以内、skills/ の下の全ファイルに /Users/・/Volumes/・/home/ がない", verifies: ["R-01"]}
	"T-02": {title: "ラッパー: 一時ディレクトリの偽の sem-refactor（引数を1行ずつ書き、標準エラーにも書き、終了コード 7 で終わる）を PATH に置き、/bin/sh で直接と実行ビットでの実行の両方から、引数（空白を含むもの、空の文字列、--json）がそのまま渡り、標準出力・標準エラー・終了コード 7 が返る。PATH に偽物がない（PATH は /usr/bin:/bin だけ）と終了コード 127 で、標準エラーに uv tool install がある。ラッパーのディレクトリ（と、それへのシンボリックリンクのディレクトリ）を PATH の先頭に置いても、ラッパー自身を呼ばず、後ろの偽物が呼ばれる（偽物がなければ 127 で、時間内に終わる）。Git の index のモードが 100755", verifies: ["R-02"]}
	"T-03": {title: "同梱: bundled_skill() が SKILL.md と scripts/sem-refactor を返し、内容がリポジトリの skills/semantic-refactoring/ と同じで、ラッパーだけ executable。uv build --wheel を一時ディレクトリに出し、wheel の中の sem_refactor/_skill/semantic-refactoring/ のファイルの一覧と内容が同じ（uv がなければ失敗にする。CI には uv がある）", verifies: ["R-03"]}
	"T-04": {title: "導入と再導入: 一時の HOME で target なしの導入が HOME/.agents/skills/semantic-refactoring に置き、ラッパーが 0o755、記録の version と sha256 が正しい、changed true、files.created が2つ。もう一度の導入は changed false で、全ファイルの内容と mtime_ns と記録が変わらない。--target で別の一時ディレクトリに置ける。同梱の内容を差し替えた（bundled_skill を monkeypatch）更新で files.updated、記録外の利用者のファイル（notes.md と sub/x.txt）が preserved として残る。同梱から外れたファイルで記録と一致するものが deleted で消える。記録なしで同梱と同じ内容のファイルは unchanged", verifies: ["R-03"]}
	"T-05": {title: "衝突と --force と --dry-run: 記録と違うファイル、記録なしで同梱と違うファイル、同梱から外れたのに記録と違うファイル、同梱のパスがディレクトリ、のそれぞれで SKILL_CONFLICT（終了コード 3、details.conflicts）、導入先の全ファイルの内容と一覧が変わらない。--force で skill-backups/<時刻>/semantic-refactoring/ に衝突のファイルの元の内容が写り、backup_dir が結果にあり、新しい内容に入れ替わる。--dry-run は衝突があっても ok で requires_force true、分類の一覧を返し、導入先も <target> も状態ディレクトリも作らず変えない。壊れた記録（JSON でない、files の鍵が ../x・絶対パス・a//b）で SKILL_RECORD_INVALID の警告と、dest の外のファイルが読まれず、--force でも退避先の外に書かれない。形の衝突（SKILL.md がディレクトリ、scripts が通常のファイル）は conflicts に SKILL.md/ と scripts が出て、--force でそれぞれ木ごと・ファイルが退避され、新しい版が置かれる。SEM_REFACTOR_STATE_DIR が dest の下を指すと、--force で衝突があるとき・衝突のない再導入・--dry-run のどれも STATE_DIR_INSIDE_TARGET で、何も書かない。--force で状態ディレクトリが書けない（SEM_REFACTOR_STATE_DIR を通常のファイルの下に向ける）と STATE_DIR_UNWRITABLE で、導入先が変わらない", verifies: ["R-03", "F-01", "F-02"]}
	"T-06": {title: "安全でない導入先: dest がシンボリックリンク（一時ディレクトリの外のディレクトリを指す）、dest が通常のファイル、dest の中のシンボリックリンク、dest の中の FIFO、<target> が通常のファイル、書けない <target>（chmod 0o500。root で走るときは飛ばす）が、どれも SKILL_TARGET_UNSAFE（reason 付き）で、--force と --dry-run でも止まり、何も書かない（リンク先も変わらない）。<target> の途中のシンボリックリンク（target_link → real_dir）は許され、real_dir/semantic-refactoring に置かれる", verifies: ["F-02"]}
	"T-07": {title: "全か無か: 一時ディレクトリへの書き込みの途中（_write_tree で2つ目のファイルの後に OSError）、古いほうの改名の後・新しいほうの改名の前（2回目の os.rename で OSError）、KeyboardInterrupt、のそれぞれで、初めての導入では dest がなく、更新では dest の全ファイルの内容・一覧・記録が前の版のまま。<target> に .semantic-refactoring.tmp-* と .semantic-refactoring.old-* が残らない。OSError は SKILL_TARGET_UNSAFE（reason write_failed）。古いほうの削除（shutil.rmtree）の失敗は成功で、warnings に SKILL_OLD_COPY_LEFT と残った path", verifies: ["F-03"]}
	"T-08": {title: "CLI（子プロセスの sem-refactor と main(argv)）: install-skill の成功の封筒（command install-skill、ok、result の鍵）と終了コード 0、--dry-run・--force・--target の受け渡し、SKILL_CONFLICT と SKILL_TARGET_UNSAFE で 3、知らない引数と --root で INVALID_ARGUMENT の 2（command は install-skill）、install-skill --help と sem-refactor --help が 0 で install-skill を含む。既存のテスト（apply、doctor、プレビュー）が変わらず通る", verifies: ["R-04", "R-03"]}
}

verification: """
	各手順で test_commands を通してからコミットする。区切りのレビューは置かず、最後に final-quality-gate を開始のコミット 7ae5784 から1回行い、PR の CI（ubuntu-latest と macos-latest、Python 3.11 と 3.14）の合格を確かめる。
	"""

rollback: "新しいファイルとサブコマンドを足す PR なので、マージのコミットを revert すれば元に戻る。導入済みの Skill は、利用者が semantic-refactoring/ を消せば戻る。"

exit: "PR の CI が合格し、最終品質ゲートの closure.md が合格のコミットを指し、統括がマージした。"

gates: {
	checkpoints: {}
	checkpoints_reason: "standard で手順が4つと小さく、公開の契約（封筒と誤りの code）は epic-00002 で決まっていて変えないため、区切りのレビューを置かず、最終品質ゲートで全体を見る"
	final_quality_gate: {
		scope:          "開始のコミット 7ae5784 から S-04 の終わりまでの全変更"
		perspectives:   ["requirements-closure", "test-adequacy", "fail-closed（衝突・安全でない導入先・全か無かの戻し）", "public-oss-boundary", "ci-portability（macOS と Linux の sh とファイルシステム）"]
		test_commands:  ["uv sync --locked", "uv run ruff check", "uv run ruff format --check", "uv run pyright", "uv run pytest", "git diff --check 7ae5784"]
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
		spec:  {task: "仕様化と、最終品質ゲート・PR（タスク担当）", model: "opus", effort: "medium", rationale: "統括（Opus 5.5 / medium、run_ba7f3dbc9ec4）が起動。方針 §2 のタスク担当 × standard"}
		owner: {task: "S-01 の SKILL.md（同じセッション）", model: "opus", effort: "medium", rationale: "方針 §2『指示・skill・方針などの文書を書くステップは、実装担当に頼まず、タスク担当が自分で書く』。spec と同じセッション"}
		impl:  {task: "S-02〜S-04 の実装（implement に従う。Orca の worker、provider codex）", model: "gpt-6.2-sol", effort: "medium", rationale: "方針 §2 の実装担当（テストで確かめられる実装）× standard。本人の言葉（2026-12-04、統括の依頼書）:『コーディングについては基本的にGPT-6.2ソルを活用するようにしてください。』。手順が3つでタスク担当と別の提供元なので、別のセッションにする"}
	}
	reviews: {
		spec: {role: "仕様のレビュー（spec-reviewer）", after: "S-01", model: "opus", effort: "medium"}
		gate: {role: "最終品質ゲート（quality-gate-reviewer）", after: "S-04", model: "opus", effort: "medium"}
	}
}

// 仕様のレビューは S-01 の前に行う。CUE の reviews.after は手順を指す必要があるので S-01 と書くが、実際の時機は S-01 の前。
