package spec

// 計画（Issue）。作業しながら、手順の status をここで更新する。

goal: "README と docs/reference.md を利用者向けに整え、README の印の付いた囲みを外部インストールの上で実行する端から端のテストを、CI の macOS と Linux で合格させて main に入れる。"

// 各手順は TDD（tdd スキル）で、先にテストを書いて失敗を見てから文書・実装を書く。各手順の終わりに、その時点の test_commands を通してコミットする。
// 開始のコミットは 105b1d7（main、iss-00013 のマージ）。
steps: {
	"S-01": {title: "README の囲みの取り出しの共通の部品（tests/readme_blocks.py）と、文書の静的な検査 tests/test_docs.py（D-04）を先に書き、README を D-01・D-02 のとおりに書き直す（10個の印の付いた囲み、対応範囲と制限、トラブルシュート、開発の節の整理）。SKILL.md は README と食い違うときだけ直す。確かめ: T-01、T-02、T-04。完了: test_commands が通る。区切りのレビューなし", realizes: ["R-01", "R-02", "F-01"], status: "done", session: "impl"}
	"S-02": {title: "docs/reference.md（D-03）と、その検査を tests/test_docs.py に足す。確かめ: T-03。完了: test_commands が通る。区切りのレビューなし", realizes: ["R-02"], status: "done", after: ["S-01"], session: "impl"}
	"S-03": {title: "端から端のテスト tests/e2e/test_readme.py（D-05）と期待の結果の fixture tests/fixtures/e2e/{python,typescript}/。README の囲みが手元で通らなければ README を直す（CLI は変えない）。確かめ: T-05〜T-07 を SEM_REFACTOR_E2E=1 で手元で実行して合格。完了: test_commands と e2e のコマンドが通る。区切りのレビューなし", realizes: ["R-01", "R-03", "F-01", "F-02", "F-03"], status: "done", after: ["S-02"], session: "impl"}
	"S-04": {title: "CI のジョブ e2e（D-06）と tests/test_development.py の検査の追加。確かめ: T-08。完了: test_commands が通る（CI の合格は PR で確かめる）", realizes: ["R-04"], status: "done", after: ["S-03"], session: "impl"}
}

tests: {
	"T-01": {title: "README の印: 名前の列が install、skill、python-setup、python-doctor、python-refactor、python-verify、typescript-setup、typescript-doctor、typescript-refactor、typescript-verify とちょうど同じ順で、各印の次の行が ```sh の囲み。git+https://github.com/chemitaro/sem-refactor が README 全体にちょうど1回で install の囲みの中。取り出しの部品が、印の欠け・重複・順の入れ替え・sh でない囲み・URL の0回と2回を、それぞれ誤りにする（README を書き換えた文字列で確かめる）", verifies: ["R-01", "F-01"]}
	"T-02": {title: "README の内容: 前提（Python 3.11、uv、Git、jq、Node.js 20、npm）、install-skill、~/.claude/skills/semantic-refactoring、doctor、両言語の rename-symbol・move-file・move-symbol と apply、compileall、tsc --noEmit、plan_id、diff_path、warnings がある。対応範囲の節に R-02 の受け入れの条件の語の一覧がある。`## 開発` の見出しが残る", verifies: ["R-01", "R-02"]}
	"T-03": {title: "docs/reference.md: errors.ERROR_EXIT_CODES の全 code が終了コードと同じ表の行にある。6つのサブコマンドの ### の節があり、各サブコマンドの --help に出る全部の引数（-h/--help を除く）がその節の中にある。preview の要約の鍵（plan_id、operation、language）と封筒の鍵（schema、command、ok、result、error）がある", verifies: ["R-02"]}
	"T-04": {title: "公開 OSS の境界: README、docs/reference.md、skills/semantic-refactoring/ の全ファイル、tests/fixtures/e2e/ の全ファイルに /Users/、/Volumes/、/home/ がない", verifies: ["R-02"]}
	"T-05": {title: "e2e の有効と無効: SEM_REFACTOR_E2E がないと tests/e2e は skipped になる（既定の pytest の結果で確かめる）。有効で道具がないと失敗する部分は、道具の確かめの関数を PATH を空にして呼ぶ単体のテスト（既定の pytest で動く）で確かめる", verifies: ["R-04"]}
	"T-06": {title: "e2e の本体（SEM_REFACTOR_E2E=1）: R-03 の受け入れの条件の全部（install の後の which と配布物の backend.mjs・SKILL.md、skill の後の SKILL.md とリンク、doctor の封筒、refactor の後の Git が無視しないファイルと sha256 の一覧が fixture と完全に一致、!! の行が変わらない、state/ の下のプラン、verify の終了コード 0）を、Python と TypeScript で確かめる", verifies: ["R-03"]}
	"T-07": {title: "e2e の失敗の形と隔離: 囲みの実行の関数が、0 以外の終了コードで囲みの名前・終了コード・標準出力・標準エラーを含む誤りを出す（`exit 3` の囲みで、既定の pytest で確かめる）。e2e の実行の前後で、本物の HOME の ~/.agents/skills/semantic-refactoring、~/.claude/skills/semantic-refactoring、~/sem-refactor-demo の有無と中身（~/.claude 全体は比べない）と、リポジトリの作業ツリー（git status --porcelain）が変わらない（e2e の中で確かめる）。環境を組み立てる関数が、HOME・UV_TOOL_DIR・UV_TOOL_BIN_DIR・SEM_REFACTOR_STATE_DIR・TMPDIR を一時の場所にし、PATH の先頭を uv-bin にし、許可リストにない呼び出し元の変数（秘密に見立てた変数、VIRTUAL_ENV、XDG_STATE_HOME）を渡さない。囲みの失敗の誤りの文に、秘密に見立てた変数の値が含まれない（既定の pytest で確かめる）", verifies: ["F-02", "F-03"]}
	"T-08": {title: "CI: tests/test_development.py が ci.yml に e2e のジョブの語（SEM_REFACTOR_E2E、tests/e2e、ubuntu-latest、macos-latest）を確かめる。PR の CI の e2e のジョブが ubuntu-latest と macos-latest で合格する", verifies: ["R-04"]}
}

verification: """
	各手順で test_commands を通してからコミットする。S-03 以降は `SEM_REFACTOR_E2E=1 uv run pytest tests/e2e -v` も手元で通す（ネットワークが要る）。
	区切りのレビューは置かず、最後に final-quality-gate を開始のコミット 105b1d7 から1回行い、PR の CI（checks の4ジョブと e2e の2ジョブ）の合格を確かめる。
	"""

rollback: "文書とテストと CI のジョブを足す PR なので、マージのコミットを revert すれば元に戻る。"

exit: "PR の CI（e2e を含む）が合格し、最終品質ゲートの closure.md が合格のコミットを指し、統括がマージした。"

gates: {
	checkpoints: {}
	checkpoints_reason: "standard で手順が4つと小さく、CLI の動作と公開の契約を変えないため、区切りのレビューを置かず、最終品質ゲートで全体を見る"
	final_quality_gate: {
		scope:          "開始のコミット 105b1d7 から S-04 の終わりまでの全変更"
		perspectives:   ["requirements-closure（epic-00005 R-03・R-04 と init-00001 R-01）", "docs-accuracy（README・docs/reference.md・SKILL.md がソースの動作と一致するか。制限の記述の漏れと誤り）", "test-adequacy（期待の結果の fixture の意味の正しさを含む）", "public-oss-boundary", "ci-portability（macOS と Linux、一時ディレクトリの隔離）"]
		test_commands:  ["uv sync --locked", "uv run ruff check", "uv run ruff format --check", "uv run pyright", "uv run pytest", "SEM_REFACTOR_E2E=1 uv run pytest tests/e2e -v", "git diff --check 105b1d7"]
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
		impl: {task: "S-01〜S-04 の実装（implement に従う。Orca の worker、provider codex）", model: "gpt-6.2-sol", effort: "medium", rationale: "方針 §2 の実装担当（テストで確かめられる実装）× standard。本人の言葉（2026-12-04、統括の依頼書）:『コーディングについては基本的にGPT-6.2ソルを活用するようにしてください。』。README は利用者向けの文書でエージェントへの指示ではなく、端から端のテストの台本と一体なので、同じ実装担当が書く"}
	}
	reviews: {
		spec: {role: "仕様のレビュー（spec-reviewer）", after: "S-01", model: "opus", effort: "medium"}
		gate: {role: "最終品質ゲート（quality-gate-reviewer）", after: "S-04", model: "opus", effort: "medium"}
	}
}

// 仕様のレビューは S-01 の前に行う。CUE の reviews.after は手順を指す必要があるので S-01 と書くが、実際の時機は S-01 の前。
