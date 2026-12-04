package spec

// 計画（Issue）。作業しながら、手順の status をここで更新する。

goal: "偽のバックエンドを登録したテストで、R-01〜R-06 と F-01〜F-03 が、macOS と Linux の CI で確かめられたプレビュー・doctor・残りの検出と、保存の経路の強化（E1、E4）を main に入れる。"

// 各手順は TDD（tdd スキル）で、先にテストを書いて失敗を見てから実装する。各手順の終わりに、その時点の test_commands を通してコミットする。
// 開始のコミットは 370dad9（main、iss-00006 のマージ）。
steps: {
	"S-01": {title: "保存と前検証の読み取りの強化（D-09 の E1・E4）。確かめ: T-01、T-02 と iss-00006 の既存のテスト。完了: test_commands が通る。区切りのレビューなし", realizes: ["R-05", "F-03"], status: "todo", session: "impl"}
	"S-02": {title: "バックエンドの起動の登録・子プロセスの実行・応答の検証・誤りの写し（D-01、D-02）と、tests/fake_backend.py。確かめ: T-03〜T-06 を run_backend の単位で。完了: test_commands が通る。区切りのレビューなし", realizes: ["R-01", "F-01"], status: "todo", after: ["S-01"], session: "impl"}
	"S-03": {title: "引数のパスの正規化・言語の振り分け・ファイルの一覧（D-03）、プレビューの流れと save_plan の要約（D-04）、diff.patch（D-05）、CLI の move-file・move-symbol・rename-symbol（D-08）。確かめ: T-07〜T-11、T-15。完了: test_commands が通る。区切りのレビュー CP-1（契約の固定）", realizes: ["R-01", "R-02", "R-06", "F-01", "F-02", "F-03"], status: "todo", after: ["S-02"], session: "impl"}
	"S-04": {title: "旧パス・旧名の残りの検出（D-06）と要約への組み込み。確かめ: T-12。完了: test_commands が通る。区切りのレビューなし", realizes: ["R-03"], status: "todo", after: ["S-03"], session: "impl"}
	"S-05": {title: "doctor の枠組みと CLI の doctor（D-07、D-08）、README の開発の節の追記。確かめ: T-13、T-14、T-15 の doctor の部分。完了: test_commands が通り、全受け入れの条件にテストがある", realizes: ["R-04", "R-06", "F-01", "F-03"], status: "todo", after: ["S-04"], session: "impl"}
}

tests: {
	"T-01": {title: "E1: 境界の検査の後・ハッシュの読み取りの前に、前パスの途中のディレクトリを、同じ内容のファイルを持つ --root の外のディレクトリへのリンクに置き換える（テストは検証の部品を包んで差し替える）と PATH_OUTSIDE_ROOT（reason は outside_root か changed_during_apply）。save_plan では plans/ が増えない。apply の前検証は validate_plan を stale_code=PLAN_STALE で直接呼んで確かめ（iss-00006 の読み方では通ってしまうので、強化の前に失敗するテストになる）、apply_plan でも対象の木が変わらず status が ready のまま。置き換えなしでは通る。途中のディレクトリが通常のファイルに置き換わっていると、保存は BACKEND_RACE、apply は PLAN_STALE", verifies: ["R-05", "F-03"]}
	"T-02": {title: "E4: plan.json を FIFO に置き換えると apply が待たずに BACKEND_PROTOCOL_ERROR（テストは別スレッドか時間切れで、止まらないことを確かめる）。plan.json を、正しい内容の外のファイルへのシンボリックリンクに置き換えると BACKEND_PROTOCOL_ERROR。どちらも対象の木が変わらない。iss-00006 の形の summary（4つの件数だけ）の plan.json も読める", verifies: ["R-05"]}
	"T-03": {title: "要求: 偽のバックエンドが受け取った要求を一時ディレクトリのファイルに書き、テストが読む。鍵がちょうど6つ、protocol、operation、root が実パス、args の形（3操作と doctor）、started_at_ns がテストの前後の time_ns の間、options が指定どおり（source_roots の順、python_venv、tsconfigs、なしで {}）。作業ディレクトリ（偽のバックエンドが os.getcwd() を書く）が状態ディレクトリの tmp/ の下で、呼び出しの後に消える", verifies: ["R-01"]}
	"T-04": {title: "起動の失敗と時間切れ: 存在しないコマンド・実行できないファイルで BACKEND_START_FAILED、python の既定の登録（sem_refactor.backends.python がない）と typescript の既定の登録（backend.mjs がない、または node がない）で BACKEND_START_FAILED。眠り続ける偽のバックエンド（同じグループの孫も作る）が --timeout 1 程度で BACKEND_TIMEOUT になり、子と孫が止まっている（孫は 0.1 秒ごとに一時ディレクトリの鼓動のファイルに書き足し、テストは戻った後に少し待ってファイルの大きさが増えないことで確かめる。ゾンビの PID の残りに左右されない）。別のセッション（os.setsid）へ逃げて標準出力を持ったまま眠る孫を作る偽のバックエンドでも、時間切れから timeout + GRACE + 余裕（数秒）の内に BACKEND_TIMEOUT で戻る。応答を書いて終了の状態0で終わった子が、別のセッションの孫に標準出力を持たせたままにすると、GRACE の後に BACKEND_PROTOCOL_ERROR（reason pipe_not_closed）。同じグループの孫が管を持ったまま残るだけなら、子の終了の後すぐに止められて成功する。別のセッションの孫は、テストの後始末で pid を読んで止める。どれも details.backend に language と stderr_tail がある", verifies: ["F-01"]}
	"T-05": {title: "契約に合わない応答: 空、JSON でない、JSON の後に余分な文字、配列、UTF-8 でない、protocol が違う、ok がない、知らない鍵、ok: true で終了の状態が1、error の形の誤り、表のバックエンドの行にない code（例 PLAN_STALE、INTERNAL_ERROR、知らない code）が BACKEND_PROTOCOL_ERROR（終了コード4）。NaN・Infinity を含む応答、孤立したサロゲート（\\ud800 のエスケープ）を含む message も BACKEND_PROTOCOL_ERROR で、封筒は厳密な JSON。stderr の末尾が 4000 文字に切られる。入出力のループの途中で KeyboardInterrupt を起こす（テストが差し替える）と、子のグループが止められて回収され、INTERNAL_ERROR の封筒が出る", verifies: ["F-01"]}
	"T-06": {title: "誤りの応答の写し: バックエンドの行の各 code（SYMBOL_NOT_FOUND など10個）が同じ code と表の終了コード（3 か 4）になり、details にバックエンドの details と backend の鍵がある。ok: false で終了の状態が0以外でも同じ", verifies: ["F-01"]}
	"T-07": {title: "引数のパスと言語: 絶対パス（--root の中、外、リンクの解決後に外）、./a.py・a//b.py・末尾の / の正規化、..・\\\\・NUL・.git の下・--root 自身の拒否、前パスのシンボリックリンクと、move-symbol の --to・move-file の --to が --root の外を指すシンボリックリンク（どれも PATH_IS_SYMLINK）。絶対パスの中の ..（--root/pkg/../a.py）は PATH_OUTSIDE_ROOT（parent_reference）、--root 自身（相対の . と絶対パス）は INVALID_ARGUMENT。拡張子の表の各拡張子、--language の優先、知らない拡張子・空のディレクトリ・混在で LANGUAGE_AMBIGUOUS（details.path と languages）、Git の worktree で git ls-files が失敗する（例: PATH の git を失敗する偽物に替える）と LANGUAGE_AMBIGUOUS（reason listing_unavailable）、Git の worktree では無視されたファイルが判定に入らない、対象の中のリンクの別名（alias → actual）で指したディレクトリ alias/sub が actual/sub の中のファイルで判定される、Git でなければ既知の除外の下が入らない。どれも拒否のときはバックエンドが起動されない（偽のバックエンドが呼ばれた印のファイルがない）", verifies: ["R-01", "F-03"]}
	"T-08": {title: "プレビューの端から端（main(argv) を同じプロセスで、バックエンドは偽の子プロセス）: move-file・move-symbol・rename-symbol の封筒の result の鍵と件数、command の名前、対象の木（隠しファイルを含む内容と一覧）の不変、plans/<plan_id>/ の plan.json と diff.patch、diff_path が絶対パス、plan.json の summary と result の一致。move-file → apply で対象がプランどおりになる", verifies: ["R-02", "R-06"]}
	"T-09": {title: "diff.patch: 編集（CRLF の行を含む）、移動（編集なし・あり）、作成（空と中身あり）、削除、末尾の改行なし（両側）、\\x0c（ページ送り）や単独の \\r を含む行が分けられないこと、UTF-8 でない元の内容（Binary files 行）、削除の mode 行（実行ビットのあるファイルで 100755）の各区切りの文字列を、render_diff の単体と、プレビューの保存の結果の両方で確かめる", verifies: ["R-02"]}
	"T-10": {title: "要約の warnings: バックエンドの warnings が先、上限 20 件、warnings_truncated が超えた数（ちょうど 20 件で 0、21 件で 1）。save_plan を preview なしで呼んだときの summary の形（warnings はバックエンドのもの、diff_path は null）", verifies: ["R-02"]}
	"T-11": {title: "プレビューの拒否: 先が存在する・後パスの重複・conflicts が空でない応答で PLAN_CONFLICT（details.conflicts）、base_hashes が今のファイルと違う応答で BACKEND_RACE、プランのパスが外を指す応答で PATH_OUTSIDE_ROOT、状態ディレクトリが対象の中で STATE_DIR_INSIDE_TARGET（バックエンドを起動せず、作業ディレクトリも作らない）。どれも plans/ が増えず、diff.patch もなく、対象の木が変わらない", verifies: ["F-01", "F-02", "F-03"]}
	"T-12": {title: "残りの検出: Git の worktree（git init した一時ディレクトリ）で、追跡中と無視されていない未追跡のファイルの一致が出て、無視されたファイルは出ない。Git でないとき既知の除外の下は出ない。移動したファイルは移動先のパスで、編集のあるファイルは new_content で、作成は content で探し、移動元と削除のパスは出ない。UTF-8 でない・1 MiB を超える・シンボリックリンク・外へ解決されるパスは飛ばす。並び（パス・行・パターン）、text の 200 文字の切り詰め、空のパターンは探索しない。21 件以上で warnings_truncated。\\x0c を含むファイルで line が \\n で数えた番号になる。対象の中のリンクの別名（alias → actual）でプランが actual/a.py を alias/a.py として編集すると、一覧の actual/a.py は new_content で探される（旧内容の警告が出ず、new_content の残りは出る）。Git の worktree で git ls-files が失敗すると LEFTOVER_SCAN_UNAVAILABLE の警告1件で、ほかの残りの警告は出ない。index にある vendor/x.py の vendor を、後から --root の外のディレクトリへのリンクに置き換えても、プレビューは成功し、そのパスは飛ばされる（INTERNAL_ERROR にならない）", verifies: ["R-03"]}
	"T-13": {title: "doctor: 共通の項目の順と状態（root がない、状態ディレクトリが対象の中、書けない、Git でないとき warning）、--language なしで python・typescript の順に偽のバックエンドの checks に language が付く、--language で1つだけ、起動できない・時間切れ・契約に合わない checks・誤りの応答の言語が backend の error 1件になり、ほかの言語は返る。root か状態ディレクトリが使えないときバックエンドを起動しない。--root がないディレクトリで、SEM_REFACTOR_STATE_DIR がその下を指すとき、状態ディレクトリが作られない（state_dir は error）。backend の error の hint は常に null でない文字列。どれも ok: true、終了コード0", verifies: ["R-04", "F-01", "F-03"]}
	"T-14": {title: "doctor の既定の登録: 偽のバックエンドを登録しない状態で、python と typescript が backend の error 1件（message に BACKEND_START_FAILED）になり、終了コード0", verifies: ["R-04"]}
	"T-15": {title: "CLI の封筒（子プロセスの sem-refactor と main(argv)）: 4つのコマンドの必須の引数の欠け、知らない引数、--timeout が 0・負・nan・inf・数でない、--language が知らない値で INVALID_ARGUMENT（終了コード2、command がサブコマンド名）、言語に合わない引数で INVALID_ARGUMENT。どれもバックエンドが起動されない。sem-refactor --help と各サブコマンドの --help が終了コード0", verifies: ["R-06", "R-01"]}
}

verification: """
	各手順で test_commands を通してからコミットする。CP-1（S-03 の後）で code-reviewer が、要求・応答の契約、要約の形、プレビューの流れを確かめる。
	最後に final-quality-gate を開始のコミット 370dad9 から1回行い、PR の CI（ubuntu-latest と macos-latest、Python 3.11 と 3.14）の合格を確かめる。
	"""

rollback: "新しいコードを足し、保存の読み取りを強める PR なので、マージのコミットを revert すれば元に戻る。利用者はまだいない。"

exit: "PR の CI が合格し、最終品質ゲートの closure.md が合格のコミットを指し、統括がマージした。"

gates: {
	checkpoints: {
		"CP-1": {
			last_step: "S-03"
			range:     "開始のコミット 370dad9 から S-03 の終わりのコミットまで"
			reviewers: ["code-reviewer（Claude）opus / medium"]
			reason:    "バックエンドの要求・応答の契約（options の鍵、応答の細部）、プレビューの要約と plan.json の summary の形が、S-04・S-05 と epic-00003・epic-00004 のバックエンドが依存する契約として固まる境界（strict の『公開の API とデータの意味を固める手順の後』）"
		}
	}
	final_quality_gate: {
		scope:          "開始のコミット 370dad9 から S-05 の終わりまでの全変更"
		perspectives:   ["requirements-closure", "test-adequacy", "fail-closed-and-process-safety（子プロセスの時間切れ・止め方・作業ディレクトリ）", "public-oss-boundary", "ci-portability（macOS と Linux）"]
		test_commands:  ["uv sync --locked", "uv run ruff check", "uv run ruff format --check", "uv run pyright", "uv run pytest", "git diff --check 370dad9"]
		record_paths:   []
		second_opinion: "chatgpt"
		reviewer:       "quality-gate-reviewer opus / high"
	}
	merge:            "agent"
	merge_permission: "本人の言葉『このMVPの作成についてはプルリクエストのマージ許可を統括あなた自身に付与します。ユーザーはプルリクエストを確認しないし、マージ可否の判断もしません。あなた自身で自己診断して進めてください。』（2026-12-04、統括セッションの会話。統括の依頼書）。strict の既定は owner だが、本人がこの MVP について明示して与えた許可に従い、マージは統括が行う"
}

// record_paths が空なのは、報告（report.md）と仕様が SpecDock のカタログ（別のブランチ、自動の保存）にあり、PR のブランチに記録だけのコミットが要らないため。

execution: {
	sessions: {
		spec: {task: "仕様化と、区切りのレビュー・最終品質ゲート・PR（タスク担当）", model: "opus", effort: "high", rationale: "統括（Opus 5.5 / medium、run_ba7f3dbc9ec4）が起動。方針 §2 のタスク担当 × strict"}
		impl: {task: "S-01〜S-05 の実装（implement に従う。Orca の worker、provider codex）", model: "gpt-6.2-sol", effort: "medium", rationale: "方針 §2 の実装担当（テストで確かめられる実装）× strict。本人の言葉（2026-12-04、統括の依頼書）:『コーディングについては基本的にGPT-6.2ソルを活用するようにしてください。』。手順が5つでタスク担当と別の提供元なので、別のセッションにする"}
	}
	reviews: {
		spec:     {role: "仕様のレビュー（spec-reviewer）", after: "S-01", model: "opus", effort: "high"}
		spec_2nd: {role: "仕様のレビューの2人目（chatgpt-spec-review-strict）", after: "S-01", model: "ChatGPT Latest", effort: "Extra High"}
		code:     {role: "区切りのレビュー CP-1（code-reviewer）", after: "S-03", model: "opus", effort: "medium"}
		gate:     {role: "最終品質ゲート（quality-gate-reviewer）", after: "S-05", model: "opus", effort: "high"}
		gate_2nd: {role: "最終品質ゲートの2人目（chatgpt。取れないとき GPT-6.2 Astra / high）", after: "S-05", model: "ChatGPT Latest", effort: "Extra High"}
	}
}

// 仕様のレビューは実装の前に行う。CUE の reviews.after は手順を指す必要があるので S-01 と書くが、実際の時機は S-01 の前。
