package spec

// 要件（Issue）。epic-00002 の plan.cue の slices."iss-00007" から、epic の R-02、R-04、R-05、R-06、F-03、F-05 を任された。
// 番号の対応: この Issue の R-01 = epic R-04（バックエンド呼び出しと言語の振り分け）、R-02 = epic R-02（プレビュー）、R-03 = epic R-06（旧パスの残り）、
// R-04 = epic R-05（doctor）、R-05 = 統括の依頼書の強化の候補（iss-00006 の最終品質ゲートの E1、E4）、R-06 = epic R-01 のうち新しいサブコマンドの封筒。
// F-01 = epic F-05、F-02 = epic F-03（プレビューの経路）、F-03 = epic F-02・F-06（プレビューと doctor の経路）。

schema: "specdock/v1"

assurance: {
	level:  "strict"
	reason: "全言語のバックエンドが依存する呼び出し契約と、利用者が適用を判断するプレビューの出力を定め、後から変えると互換性を壊す"
}

purpose: """
	言語のバックエンドを、標準入出力の JSON 1往復の子プロセスとして呼び、その応答を検証して保存し、短い要約と diff を返す経路（プレビュー）と、
	`doctor` の枠組み、旧パス・旧名の残りの警告を作る。言語のバックエンド（epic-00003、epic-00004）は、epic-00002 の design.cue の D-02、D-03、D-09 と、
	この Issue の design.cue の D-02（要求の `options` の鍵と応答の細部）だけを見て作れる。
	"""

background: """
	iss-00006（PR #16）で、統合核の土台（封筒と誤りの表、ChangePlan の検証、境界、状態ディレクトリと `save_plan`、`apply`）が main に入った。
	CLI のサブコマンドは `apply` だけで、`save_plan` は `plan.json` だけを書き、`summary` は4つの件数だけを持つ。言語のバックエンドはまだない。
	この Issue は、テスト用の偽のバックエンド（決めた応答を返す小さな Python のスクリプト）を登録して、子プロセスの呼び出しから保存・要約・diff・残りの警告までを確かめる。
	iss-00006 の最終品質ゲートで出た強化の候補のうち、保存の経路に関わる2つ（E1: 保存と前検証のハッシュを境界を確かめた親の記述子から読む、E4: plan.json を非ブロック・通常ファイルとして開く）も、この Issue に含める（統括の依頼書）。
	"""

includes: [
	"バックエンドの子プロセス呼び出し（epic D-03）: 起動の登録、要求の JSON、時間切れ（`--timeout`、既定 120 秒）、応答の検証、誤りの写し（epic D-09）",
	"言語の振り分け（`--language`、ファイルの拡張子、ディレクトリの中の追跡対象のファイル）と `LANGUAGE_AMBIGUOUS`",
	"CLI のサブコマンド `move-file`、`move-symbol`、`rename-symbol`、`doctor`（epic D-01 の引数。言語固有の引数を要求の `options` に入れて渡す）",
	"プレビュー: `save_plan` による保存、`diff.patch` の生成、要約（`files_*`、`warnings` の上限 20 件と `warnings_truncated`、`diff_path`）",
	"旧パス・旧名の残りの検出（epic D-08、2026-12-04 の版）と `LEFTOVER_REFERENCE` の警告",
	"`doctor` の枠組み（epic D-07）: 共通の項目と、各言語のバックエンドの項目の集約",
	"強化 E1（保存と前検証のハッシュを、境界を確かめた親の記述子から読む）と E4（`plan.json` を非ブロック・通常ファイルとして開く）",
	"テスト用の偽のバックエンド（tests の下。パッケージには入れない）",
]

excludes: [
	"Rope と tsserver による実際のプランの計算と、言語ごとの `doctor` の項目（epic-00003、epic-00004。この Issue の起動の登録は、まだない言語のバックエンドを `BACKEND_START_FAILED` として扱う）",
	"`install-skill`（epic-00005）",
	"`apply` の書き込みと戻しの変更（iss-00006。この Issue は前検証のハッシュの読み方（E1）と plan.json の開き方（E4）だけを変える）",
	"iss-00006 の強化の候補のうち、E1・E4 以外（退避の内容を使う時点のハッシュの確認、一時ファイルの内容の置き換え直前の確認、2回目の SIGINT、O_NOFOLLOW の歩みの退行テスト、状態ディレクトリの大文字・小文字の衝突）",
	"`batch` などの Phase 2 のコマンド、PyPI への公開",
]

requirements: {
	"R-01": {
		title: "統合核が、言語のバックエンドを共通の契約（`sem-refactor.backend/v1`）で子プロセスとして呼び、言語を決めて振り分ける"
		text: """
			バックエンドは、言語ごとに登録した起動のしかた（コマンドの配列）で、状態ディレクトリの下の作業ディレクトリを作業ディレクトリとして起動する。
			要求は標準入力に JSON 1つ（epic D-03 の形）、応答は標準出力に JSON 1つ。言語は `--language`、なければ対象のファイルの拡張子、ディレクトリなら中の追跡対象のファイルの拡張子で決める（design D-03）。
			"""
		acceptance: [
			"偽のバックエンドを登録したテストで、バックエンドが受け取った要求の JSON が `{protocol: \"sem-refactor.backend/v1\", operation, root: <--root の実パス>, args, options, started_at_ns}` のキーだけを持ち、`args` が操作ごとの形（move-file `{from, to}`、move-symbol `{from, symbol, to}`、rename-symbol `{file, symbol, new_name}`、doctor `{}`）で、パスが `--root` からの相対の正規化した POSIX 表記になり、`started_at_ns` が起動の直前の時刻（テストの前後の `time.time_ns()` の間）である",
			"言語固有の引数（`--source-root`（複数可）、`--python-venv`、`--tsconfig`（複数可））が、指定したものだけ要求の `options` に design D-02 の鍵で入り、指定がなければ `options` は `{}` になる。言語に合わない引数（python に `--tsconfig` など）は `INVALID_ARGUMENT`（終了コード2）で、バックエンドを起動しない",
			"バックエンドの作業ディレクトリが状態ディレクトリの `tmp/` の下にあり（対象の外）、呼び出しの後に消える（消せないときは状態ディレクトリの中に残るだけで、結果を変えない）",
			"言語: `--language` があればそれ。なければ `.py` は python、`.ts` `.tsx` `.js` `.jsx` `.mts` `.cts` は typescript。ディレクトリ（move-file の `--from`。対象の中のリンクの別名で指してもよい）は、中の追跡対象のファイル（Git の worktree なら `git ls-files --cached --others --exclude-standard`、そうでなければ既知の除外を除いたもの）のうち上の拡張子を持つものが1つの言語だけを示すとき、その言語になる",
			"拡張子が上のどれでもない、ディレクトリの中に上の拡張子のファイルがない、2つの言語が混ざる、Git の worktree なのに Git でファイルの一覧が取れないときは、バックエンドを起動せずに `LANGUAGE_AMBIGUOUS`（終了コード2）で止まり、`error.details` に判定に使ったパスと見つけた言語を示す",
		]
	}
	"R-02": {
		title: "`move-file`、`move-symbol`、`rename-symbol` が、プランを外部に保存して短い要約を返し、対象を変えない（プレビュー）"
		acceptance: [
			"偽のバックエンドを登録したテストで、3つのコマンドの成功時の封筒の `result` が `plan_id`、`operation`、`language`、`files_changed`、`files_moved`、`files_created`、`files_deleted`、`warnings`、`warnings_truncated`、`diff_path` だけを持ち、件数がプランの `edits`、`moves`、`creates`、`deletes` の数と一致する",
			"コマンドの前後で、対象の `--root` の下のファイルの内容と一覧（隠しファイルを含む）が変わらない",
			"プランは状態ディレクトリの `plans/<plan_id>/` に `plan.json` と `diff.patch` として置かれ、`diff_path` は `diff.patch` の絶対パスで、`plan.json` の `summary` が `result` の `files_*`、`warnings`、`warnings_truncated`、`diff_path` と同じ値を持つ",
			"`diff.patch` が、編集（`--- a/<path>` `+++ b/<path>` と `@@` の区切り）、移動（`rename from` `rename to` と、内容の変化があればその差分）、作成（`new file mode` と `--- /dev/null`）、削除（`deleted file mode` と `+++ /dev/null`）を Git 形式の unified diff で示し、末尾の改行のない行に `\\ No newline at end of file` が付く",
			"保存したプランを `apply` すると、iss-00006 の経路で対象がプランどおりになる（偽のバックエンドで move-file → apply の端から端）",
			"`warnings` はバックエンドの `warnings`、続けて旧パスの残りの警告（R-03）の順で、上限 20 件まで入り、超えた数が `warnings_truncated` に入る（超えなければ 0）",
		]
	}
	"R-03": {
		title: "旧パス・旧名の文字列の残りを、`LEFTOVER_REFERENCE` の警告で示す"
		text:  "静的解析が書き換えられない動的・文字列の参照（init-00001 F-06）を見逃さないため、統合核が、バックエンドの `leftover_patterns` を、プランの適用後のファイルの集合の、適用後の内容から探す（epic D-08、2026-12-04 の版）。"
		acceptance: [
			"プランの要約の `warnings` に、`{code: \"LEFTOVER_REFERENCE\", message, path, line, text, pattern}` が、パス・行・パターンの順に、上限件数まで入り、超えた数が `warnings_truncated` に示される。`path` は適用後のパス、`line` は1から数えた行の番号",
			"Git の worktree では、追跡中のファイルと、無視されていない未追跡のファイルの両方が探索の対象になり、無視されたファイルは対象にならない。Git の worktree でなければ、既知の除外（`.git`、`.venv`、`venv`、`node_modules`、`__pycache__`、`.tox`、`.nox`、`build`、`dist`）の下を除いたファイルが対象になる",
			"適用後の内容で探す: 編集のあるファイルは `new_content`、移動したファイルは移動先のパスで移動元の（編集を当てた）内容、作成したファイルは `content`。移動元と削除のパスは対象にならない（プランで旧パスを書き換えたファイルには、旧パスの警告が出ない）",
			"UTF-8 で読めないファイル、1 MiB を超えるファイル、シンボリックリンク、境界の外へ解決されるパスは探さない（警告も誤りも出さない）",
			"`leftover_patterns` が空、または空の文字列だけなら、探索をしない",
			"対象の中のシンボリックリンクの別名（`alias` → `actual`）や、大文字・小文字だけ違う表記でプランが指すファイルも、一覧のファイルと同じファイルとして、適用後の内容で探す（iss-00006 の正規の鍵で対応させる）",
			"Git の worktree なのに Git でファイルの一覧が取れないときは、探索をせず、警告 `LEFTOVER_SCAN_UNAVAILABLE` を1件入れる（既知の除外の歩みで代えない）",
		]
	}
	"R-04": {
		title: "`doctor --root <dir>` が、共通の項目と言語ごとの項目を集めて返す"
		acceptance: [
			"`result` が `checks: [{id, language, status, message, hint}]` だけを持ち、`status` は `ok`、`warning`、`error` のどれか、`language` は共通の項目で null、言語の項目で `python`・`typescript`、`hint` は文字列か null",
			"共通の項目: `root`（`--root` が存在するディレクトリか）、`state_dir`（状態ディレクトリが対象とその Git worktree の外にあり、書けるか）、`git_worktree`（Git の worktree か。でなければ warning）を、この順で返す",
			"`--language` がなければ登録したすべての言語（python、typescript の順）、あれば その言語だけに `doctor` の要求を送り、応答の各項目に `language` を付けて、共通の項目の後に並べる",
			"バックエンドが起動できない、時間切れ、契約に合わない応答、誤りの応答のときは、その言語の項目を `{id: \"backend\", status: \"error\"}` の1件にし（`message` に誤りの code、`hint` に直し方の文字列（null にしない））、ほかの言語の項目は返す",
			"`--root` が使えない、または状態ディレクトリが使えない（対象の中、書けない）ときは、バックエンドを起動せず、各言語の項目を `backend` の error 1件にする。`--root` が使えないときは、状態ディレクトリを作らず何も書かない（`state_dir` も error）。どの場合も封筒は `ok: true`、終了コード0（引数の誤りを除く）",
		]
	}
	"R-05": {
		title: "保存と前検証が、ハッシュを境界を確かめた親の記述子から読み、`plan.json` を非ブロック・通常ファイルとしてだけ開く（iss-00006 の強化 E1、E4）"
		acceptance: [
			"E1: `save_plan` と `apply` の前検証で、境界を確かめた後、ハッシュを読む前に、前パスの途中のディレクトリを `--root` の外の、同じ内容のファイルを持つディレクトリへのシンボリックリンクに置き換えると、外のファイルの内容でハッシュを一致させずに `PATH_OUTSIDE_ROOT`（`details.reason` が `outside_root` か `changed_during_apply`）で止まり、保存しない・対象に何も書かない（iss-00006 の読み方では、外のファイルの内容が同じなのでハッシュが一致して通ってしまう）",
			"E4: `plan.json` が FIFO のとき、`apply` は待たずに（テストの時間切れの前に）`BACKEND_PROTOCOL_ERROR` で止まる。`plan.json` が、対象の外にある正しい内容のプランを指すシンボリックリンクのときも `BACKEND_PROTOCOL_ERROR` で止まり（対象の中を指すなら、iss-00006 の検査が先に `STATE_DIR_INSIDE_TARGET`）、どちらも対象に何も書かない",
			"前パスの途中のディレクトリが（リンクでない）通常のファイルに置き換わっているときは、iss-00006 と同じく、保存では `BACKEND_RACE`、apply の前検証では `PLAN_STALE` になる（境界の違反にしない）",
			"iss-00006 の既存のテスト（保存、境界、衝突、状態ディレクトリ、apply）が、要約の項目の追加に合わせた変更のほかは、そのまま通る",
		]
	}
	"R-06": {
		title: "新しいサブコマンドも、共通の JSON の封筒と終了コード（epic D-09）で結果を返す"
		acceptance: [
			"`move-file`、`move-symbol`、`rename-symbol`、`doctor` の成功と、そこから到達できる各 code（R-01、F-01〜F-03 のテスト）で、標準出力が封筒の JSON 1つだけになり、`command` がサブコマンド名で、終了コードが epic D-09 の表と一致する",
			"必須の引数の欠け、知らない引数、`--timeout` が正の有限の数でない、`--language` が `python`・`typescript` でないときは `INVALID_ARGUMENT`（終了コード2）で、バックエンドを起動しない",
			"`sem-refactor --help` と各サブコマンドの `--help` は人向けの説明を出して終了コード0で終わる（封筒の対象外）",
		]
	}
}

failures: {
	"F-01": {
		title:    "バックエンドの異常（起動できない、時間切れ、契約に合わない応答、読んだファイルが計算の途中で変わった）は、プランを保存せずに止まる。バックエンドの誤りの応答は、その code のまま epic D-09 の表で写す"
		impact:   "壊れたプランや不完全なプランが保存され、適用される。止まらないバックエンドがエージェントを待たせ続ける"
		recovery: """
			終了コード4: 起動できない（コマンドがない、登録したバックエンドのモジュール・ファイルがない、実行できない）は `BACKEND_START_FAILED`、`--timeout` を超えたら子プロセスのグループごと止めて `BACKEND_TIMEOUT`、
			標準出力が JSON 1つでない・`protocol` が違う・知らない鍵・表のバックエンドの行にない code・`ok: true` で終了の状態が0でない・子が終わった後も子孫が標準出力か標準エラーを持ち続ける・プランの形の誤りは `BACKEND_PROTOCOL_ERROR`、
			時間切れでは、別のセッションへ逃げた子孫が管を持っていても、統合核は待ち続けずに戻る。
			バックエンドの `BACKEND_RACE` の応答と、統合核の再計算したハッシュの違いは `BACKEND_RACE`。どれも `error.details.backend` に言語と標準エラーの末尾（最大 4000 文字）を示す。
			バックエンドの誤りの応答（`SYMBOL_NOT_FOUND`、`DESTINATION_EXISTS`、`UNSUPPORTED_ENGINE` など）は、同じ code と表の終了コード（3 または 4）で返す。どれも `plans/` に何も増えない。利用者は環境を直すか、`--timeout` を延ばすか、入力を直す
			"""
	}
	"F-02": {
		title:    "移動・作成の先がすでにある、操作どうしが同じパスで衝突する、`conflicts` が空でない応答は、プランを保存せずに止まる（プレビューの経路）"
		impact:   "適用できない、または既存のファイルを上書きするプランが保存され、要約が利用者を誤らせる"
		recovery: "終了コード3、`PLAN_CONFLICT` と `error.details.conflicts`（iss-00006 の `save_plan` の検査）。`plans/` に何も増えず、`diff.patch` も作らない"
	}
	"F-03": {
		title:    "プレビューと doctor の経路でも、引数のパスとプランのパスの境界（`PATH_OUTSIDE_ROOT`、`PATH_IS_SYMLINK`）と状態ディレクトリの位置（`STATE_DIR_INSIDE_TARGET`）を確かめ、違反なら止まる。引数と状態ディレクトリの違反はバックエンドを起動する前に、プランのパスの違反はバックエンドの応答の後、保存の前に止まる"
		impact:   "対象の外のファイルをバックエンドに読ませる、対象の中にバックエンドの作業ディレクトリやプランを作る"
		recovery: "終了コード3。引数の `--from`・`--to`・`--file` が `--root` の外（絶対パスやリンクの解決後）、`..` を含む（絶対パスの中の `..` も）、`.git` の下を指すときは `PATH_OUTSIDE_ROOT`、葉そのものがシンボリックリンク（move-symbol の `--to` など、どの引数も）なら `PATH_IS_SYMLINK`（`--root` 自身を指すときは、相対・絶対とも `INVALID_ARGUMENT`、終了コード2）。状態ディレクトリが対象の中なら `STATE_DIR_INSIDE_TARGET` で、作業ディレクトリもプランも作らない（doctor は R-04 のとおり項目の error にする）"
	}
}

constraints: [
	"Python 3.11 以上。統合核は標準ライブラリだけで書き、実行時の依存を持たない",
	"サポートする OS は macOS と Linux（`start_new_session` と `os.killpg` で子プロセスのグループを止める）",
	"統合核は、バックエンドの作業ディレクトリを状態ディレクトリの下に置き、対象の中にファイルを作らせる手段を渡さない。バックエンドが契約に反して対象に書くことは、統合核では止められない（言語のバックエンドの Epic のテストで確かめる）",
	"テストは一時ディレクトリの中だけで対象と状態ディレクトリを作り、`SEM_REFACTOR_STATE_DIR` を一時ディレクトリに向け、`XDG_STATE_HOME` と利用者のホームの下に書かない。偽のバックエンドの起動・時間切れのテストも一時ディレクトリの中で行う",
	"公開 OSS。秘密情報と機械固有の絶対パスをコード、テスト、文書に入れない",
	"epic-00002 の design.cue の契約（D-02〜D-09）を変えない。契約の解釈が必要なところは、この Issue の design.cue に、意味を変えない解釈として書く",
]

decisions: [
	"iss-00006 の強化の候補のうち、E1 と E4 をこの Issue に含める（統括の依頼書、2026-12-04）",
	"偽のバックエンドの登録は、テストが Python の中で起動の登録（design D-01 の `LAUNCHERS`）を差し替える形で行い、環境変数などの外から起動のコマンドを変える入口は作らない。CLI の端から端のテストは `main(argv)` を同じプロセスで呼び、バックエンドは本物の子プロセスとして起動する（外からの入口は、任意のコマンドを実行させる経路になるため。2026-12-04、タスク担当の判断）",
	"言語固有の引数の要求の `options` の鍵は、`source_roots`（文字列のリスト）、`python_venv`（文字列）、`tsconfigs`（文字列のリスト）とし、指定されたものだけを入れる。統合核は値の意味を解釈しない（epic D-01・D-03 の「そのまま options に入れて渡す」の具体化。2026-12-04、タスク担当の判断）",
	"`diff_path` は `diff.patch` の絶対パス（状態ディレクトリは対象の外なので、`--root` からの相対では表せないため）",
	"MVP の PR のマージは統括（agent）が行う。本人の言葉:『このMVPの作成についてはプルリクエストのマージ許可を統括あなた自身に付与します。ユーザーはプルリクエストを確認しないし、マージ可否の判断もしません。あなた自身で自己診断して進めてください。』（2026-12-04、統括セッションの会話）",
]
