package spec

// 計画（Issue）。作業しながら、手順の status をここで更新する。

goal: "ChangePlan を直接作って保存・適用するテストで、R-01〜R-04 と F-01〜F-04、F-06、F-07 が、macOS と Linux の CI で確かめられた統合核の土台を main に入れる。"

// 各手順は TDD（tdd スキル）で、先にテストを書いて失敗を見てから実装する。各手順の終わりに、その時点の全テストと静的解析（gates.final_quality_gate.test_commands）を通してコミットする。
steps: {
	"S-01": {title: "骨格・品質ゲート・CI・誤りの表と封筒（D-01、D-02）。確かめ: T-01〜T-03 と test_commands。完了: `uv sync --locked` の後に test_commands が通り、`.github/workflows/ci.yml` がある。区切りのレビューなし", realizes: ["R-01", "R-02"], status: "todo", session: "impl"}
	"S-02": {title: "ChangePlan の形と条件、ファイルシステムの規則、境界（D-03、D-04。保存から呼べる関数として）。確かめ: T-04 の形の部分、T-05、T-06 を関数の単体で。完了: test_commands が通る。区切りのレビューなし", realizes: ["R-04", "F-02", "F-03"], status: "todo", after: ["S-01"], session: "impl"}
	"S-03": {title: "状態ディレクトリと save_plan（D-05）。確かめ: T-04、T-05・T-06 の保存の経路、T-07。完了: test_commands が通る。区切りのレビュー CP-1（契約の固定）", realizes: ["R-04", "F-02", "F-03", "F-06"], status: "todo", after: ["S-02"], session: "impl"}
	"S-04": {title: "apply の正常の経路と CLI の apply（D-06 の前検証・退避・書き込み・記録、D-01 の apply）。確かめ: T-08、T-09。完了: test_commands が通る。区切りのレビューなし", realizes: ["R-01", "R-03"], status: "todo", after: ["S-03"], session: "impl"}
	"S-05": {title: "apply の拒否・戻し・排他（D-06 の照合、戻し、ロック、FileOps の差し替え）。確かめ: T-10〜T-13 と T-02 の INTERNAL_ERROR。完了: test_commands が通り、全受け入れの条件にテストがある", realizes: ["R-01", "F-01", "F-02", "F-03", "F-04", "F-06", "F-07"], status: "todo", after: ["S-04"], session: "impl"}
}

tests: {
	"T-01": {title: "単体: 誤りの表が epic D-09 の全 code（INTERNAL_ERROR、NAME_CONFLICT を含む）と終了コードを持ち、表にない code の SemRefactorError は ValueError", verifies: ["R-01"]}
	"T-02": {title: "CLI（`main(argv)` と、子プロセスの `sem-refactor`）: 引数なし、知らないサブコマンド、`apply` の必須の引数の欠け、知らない引数が INVALID_ARGUMENT・終了コード2の封筒1つだけ。`--help` は終了コード0。予期しない例外（apply_plan を差し替えて投げる）は INTERNAL_ERROR・終了コード1の封筒で、traceback は標準エラーだけ", verifies: ["R-01"]}
	"T-03": {title: "開発基盤: `uv run sem-refactor --help` が0。pyproject の dependencies が空、dev の group に ruff・pyright・pytest。ci.yml に両 OS と 3.11・3.14 と5つのコマンドがある（テキストの検査）。README に開発の節。CI そのものは PR の checks で確かめる", verifies: ["R-02"]}
	"T-04": {title: "保存: 正しいプランの plan.json の項目と plan_id の形、保存の前後で対象の木（隠しファイルを含む内容と一覧）が同じ。形の誤り・条件1（同じリストの同じ文字列の重複、編集して削除・移動して削除、別名で同じファイルを指す2つの前パス）・base_hashes のキーの不一致・知らない language／operation・request の形の誤り（operation と args がない、move-file の args.from／args.to が文字列でない）が BACKEND_PROTOCOL_ERROR、ハッシュの違い（なし、ディレクトリを含む）が BACKEND_RACE で、plans/ に何も増えない", verifies: ["R-04"]}
	"T-05": {title: "境界（保存の時点）: absolute、parent_reference、not_normalized（`./a`、`a//b`、`a/`、`a\\\\b`）、git_directory（`.git/x`、`sub/.GIT/x`）、前パスがシンボリックリンク（PATH_IS_SYMLINK）、途中のディレクトリのリンクが --root の外（outside_root）、move-file の request.args.to が `../x`（parent_reference）、対象の中の `.git` を指すシンボリックリンクを経由した `alias/config`（git_directory）。どれも保存しない", verifies: ["F-02"]}
	"T-06": {title: "衝突（保存の時点）: 先が存在する、後パスの重複（区別しないファイルシステムでは大文字・小文字違いも）、ファイルとディレクトリの衝突、conflicts が空でない、入れ替えと連鎖、途中の位置にファイル、move-file の request.args.to（ディレクトリ）がすでにある、区別しないファイルシステムでディレクトリの名前の大文字・小文字だけの変更（reason case_only_directory_rename）。どれも PLAN_CONFLICT と details.conflicts（[{path, reason}]。バックエンドの conflicts は reason backend_conflict と backend に元の要素）で保存しない。ファイルの大文字・小文字だけの改名（moves と move-file の args）と、既存の `pkg/` を `PKG/b.py` で指す移動は衝突しない。対象の中のシンボリックリンクの別名（`alias` → `actual`）で同じ先を2回作る（`actual/new.py` と `alias/new.py`）は duplicate_destination", verifies: ["F-03"]}
	"T-07": {title: "状態ディレクトリ: SEM_REFACTOR_STATE_DIR → XDG_STATE_HOME → HOME の順。--root の中、--root を含む Git worktree の中、リンク経由で中を指すとき、Git のコマンドが使えない（PATH から外す）ときの worktree の中（--root が worktree の下のディレクトリ）、--root が `<state>/plans`、状態ディレクトリの `plans` が対象の中へのリンクのときは STATE_DIR_INSIDE_TARGET で状態ディレクトリが作られない（保存と apply の両方）。作れないときは STATE_DIR_UNWRITABLE", verifies: ["F-06"]}
	"T-08": {title: "apply の正常（CLI の子プロセスで）: 編集・移動（編集あり・なし）・作成・削除の結果のバイト列と一覧、result の一覧、親ディレクトリの作成と空になったディレクトリの削除、実行ビット（umask 077 の下での移動を含む）・CRLF・UTF-8 の保持、Git の index の不変、対象に余計なファイルが残らない、2回目は PLAN_ALREADY_APPLIED、PLAN_NOT_FOUND、形の誤った plan_id と root の不一致は INVALID_ARGUMENT", verifies: ["R-01", "R-03"]}
	"T-09": {title: "大文字・小文字だけの改名（編集あり・なし）が反映され、一覧に新しい名前だけが現れる。区別するファイルシステムでは skip", verifies: ["R-03"]}
	"T-10": {title: "apply の前検証の拒否: 保存の後の編集・削除で PLAN_STALE（違うファイルの全部が details.paths）、保存の後に先（moves.to、creates.path、move-file の request.args.to のディレクトリ）が現れて PLAN_CONFLICT、保存の後にリンクへ置き換え・plan.json の書き換えで PATH_IS_SYMLINK・PATH_OUTSIDE_ROOT、状態ディレクトリが中で STATE_DIR_INSIDE_TARGET。どれも対象の木が変わらず、status は ready のまま", verifies: ["F-01", "F-02", "F-03", "F-06"]}
	"T-11": {title: "書き込みの途中の照合: FileOps の差し替えで、最初の書き込みの後に別の前パスを書き換えると PLAN_STALE（終了コード3）で、テストが書き換えたファイルはその内容のまま、ほかのファイルと一覧は適用前と同じ。排他的に作る直前に先を作ると PLAN_CONFLICT で戻る。移動の先を書いた後、元を消す前に元を書き換えると PLAN_STALE で戻り、書き換えた元の内容が残り、先は消える。最初の書き込みの後、次に触るパス（編集だけ、移動の先、作成の先の各場合）の途中のディレクトリを --root の外を指すシンボリックリンクに置き換えると PATH_OUTSIDE_ROOT（終了コード3）で戻り、外のディレクトリに一時ファイルもディレクトリも作られない", verifies: ["F-01", "F-02", "F-03"]}
	"T-12": {title: "戻し: 書き込みの各操作の位置（大文字・小文字だけの改名の後の操作を含む）で OSError と KeyboardInterrupt を起こすと APPLY_FAILED_ROLLED_BACK（終了コード5）で対象の木が適用前と同じ（作ったディレクトリも消える）。戻しの操作も失敗させると APPLY_FAILED_PARTIAL（終了コード6）と details.unrestored・details.backup_dir、退避に元の内容がある。書いた後に外から書き換えたファイルは、戻しで上書き・削除されずに unrestored（modified_after_write）に入る。書いたファイルの途中のディレクトリを外へのリンクに置き換えてから失敗させると、外のファイルに触らずに unrestored に入る", verifies: ["F-04"]}
	"T-13": {title: "排他: テストが --root のディレクトリの記述子に flock を持つ間の apply は APPLY_LOCKED（終了コード3）で対象に何も書かず、ロックを外した後の apply は成功する。別の状態ディレクトリ（SEM_REFACTOR_STATE_DIR が違う）に保存した同じ --root のプランでも APPLY_LOCKED になる。対象の中にロックのファイルができない", verifies: ["F-07"]}
}

verification: """
	各手順で test_commands を通してからコミットする。CP-1（S-03 の後）で code-reviewer が契約の固定を確かめる。
	最後に final-quality-gate を開始のコミット 03e2675 から1回行い、PR の CI（ubuntu-latest と macos-latest、Python 3.11 と 3.14）の合格を確かめる。
	大文字・小文字だけの改名のテスト（T-09）は、macOS の CI（大文字・小文字を区別しないファイルシステム）で走ったことを、CI のログの pytest の結果（skip でない）で確かめる。
	"""

rollback: "新しいコードだけを足す PR なので、マージのコミットを revert すれば元に戻る。利用者はまだいない。"

exit: "PR の CI が合格し、最終品質ゲートの closure.md が合格のコミットを指し、統括がマージした。"

gates: {
	checkpoints: {
		"CP-1": {
			last_step: "S-03"
			range:     "開始のコミット 03e2675 から S-03 の終わりのコミットまで"
			reviewers: ["code-reviewer（Claude）opus / medium"]
			reason:    "plan.json の形、save_plan の引数、境界と衝突の規則が、S-04・S-05 と iss-00007・言語のバックエンドが依存する契約として固まる境界（strict の『公開の API とデータの意味を固める手順の後』）"
		}
	}
	final_quality_gate: {
		scope:          "開始のコミット 03e2675 から S-05 の終わりまでの全変更"
		perspectives:   ["requirements-closure", "test-adequacy", "fail-closed-and-rollback-safety", "public-oss-boundary", "ci-portability（macOS と Linux）"]
		test_commands:  ["uv sync --locked", "uv run ruff check", "uv run ruff format --check", "uv run pyright", "uv run pytest", "git diff --check 03e2675"]
		record_paths:   []
		second_opinion: "chatgpt"
		reviewer:       "quality-gate-reviewer opus / high"
	}
	merge:            "agent"
	merge_permission: "本人の言葉『このMVPの作成についてはプルリクエストのマージ許可を統括あなた自身に付与します。ユーザーはプルリクエストを確認しないし、マージ可否の判断もしません。あなた自身で自己診断して進めてください。』（2026-12-04、統括セッションの会話。init-00001 の decisions と統括の依頼書）。strict の既定は owner だが、本人がこの MVP について明示して与えた許可に従い、マージは統括が行う"
}

// record_paths が空なのは、報告（report.md）と仕様が SpecDock のカタログ（別のブランチ、自動の保存）にあり、PR のブランチに記録だけのコミットが要らないため。

execution: {
	sessions: {
		spec: {task: "仕様化と、区切りのレビュー・最終品質ゲート・PR（タスク担当）", model: "opus", effort: "high", rationale: "統括（Opus 5.5 / medium、run_ba7f3dbc9ec4）が起動。方針 §2 のタスク担当 × strict"}
		impl: {task: "S-01〜S-05 の実装（implement に従う。Orca の worker、provider codex）", model: "gpt-6.2-sol", effort: "medium", rationale: "方針 §2 の実装担当（テストで確かめられる実装。バックエンドなど）× strict。タスク担当と別の提供元で、手順が5つあるので別のセッションにする"}
	}
	reviews: {
		spec:      {role: "仕様のレビュー（spec-reviewer）", after: "S-01", model: "opus", effort: "high"}
		spec_2nd:  {role: "仕様のレビューの2人目（chatgpt-spec-review-strict）", after: "S-01", model: "ChatGPT Latest", effort: "Extra High"}
		code:      {role: "区切りのレビュー CP-1（code-reviewer）", after: "S-03", model: "opus", effort: "medium"}
		gate:      {role: "最終品質ゲート（quality-gate-reviewer）", after: "S-05", model: "opus", effort: "high"}
		gate_2nd:  {role: "最終品質ゲートの2人目（chatgpt。取れないとき GPT-6.2 Astra / high）", after: "S-05", model: "ChatGPT Latest", effort: "Extra High"}
	}
}

// 仕様のレビューは実装の前に行う。CUE の reviews.after は手順を指す必要があるので S-01 と書くが、実際の時機は S-01 の前。
