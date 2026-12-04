package spec

// 要件（Issue）。epic-00002 の plan.cue の slices."iss-00006" から、epic の R-01、R-03、F-01、F-02、F-03、F-04、F-06、F-07 を任された。
// 番号の対応: この Issue の R-01 = epic R-01（apply と引数の誤りの範囲）、R-03 = epic R-03、F-01〜F-04、F-06、F-07 = epic の同じ番号。
// R-02（開発基盤）と R-04（ChangePlan の検証と保存の部品）は、epic の includes と slices の本文（「パッケージの骨格と品質ゲート」「D-05 のうち保存」）を、観測できる要件にしたもの。

schema: "specdock/v1"

assurance: {
	level:  "strict"
	reason: "ChangePlan を対象へ書き込む唯一の経路で、検証の欠陥は利用者のコードを壊し、公開の JSON 契約を初めて定める"
}

purpose: """
	統合核の土台を作る。どの言語のバックエンドが作った ChangePlan も、同じ検証（形、操作どうしの衝突、境界、ハッシュ）を通して
	対象の外の状態ディレクトリに保存され、`apply` だけが、検証に通ったプランを、失敗したら元に戻せる形で対象に書き込む。
	iss-00007 と言語のバックエンド（epic-00003、epic-00004）は、この Issue の部品と epic-00002 の design.cue の契約（D-02、D-03、D-09）だけを見て作れる。
	"""

background: """
	リポジトリには方針の文書と SpecDock だけがあり、コードがない。epic-00002 の design.cue が、CLI の封筒（R-01）、ChangePlan（D-02）、
	境界（D-04）、状態ディレクトリと保存（D-05）、適用（D-06）、誤りの表（D-09）の契約を定めている。この Issue は、その契約を変えずに実装する。
	言語のバックエンドはまだないので、テストは ChangePlan を直接作り、保存の部品で保存してから `apply` する。
	"""

includes: [
	"Python パッケージの骨格（uv、hatchling、`src/sem_refactor/`、エントリーポイント `sem-refactor`）、`uv.lock`、ruff・pyright・pytest の設定、GitHub Actions（macOS と Linux）、README の開発の節",
	"誤りの code と終了コードの表（epic D-09 の全行）と、CLI の封筒（`sem-refactor.cli/v1`）",
	"CLI のサブコマンド `apply --root <dir> --plan <plan_id>`（`--json` は受け付けて意味を変えない）",
	"ChangePlan（`sem-refactor.changeplan/v1`）の形と条件（epic D-02）の検証、「存在」の規則の部品、境界の検証（epic D-04）",
	"状態ディレクトリの決定と F-06 の検査、`plan_id` の発行、`plans/<plan_id>/plan.json` の保存（Python の関数。CLI のコマンドではない）",
	"`apply`（epic D-06）: 排他ロック、再検証、退避、書き込み、置き換え直前の再照合、戻し、`applied` の記録",
]

excludes: [
	"バックエンドの子プロセス呼び出し、言語の振り分け、`move-file`・`move-symbol`・`rename-symbol`・`doctor` のサブコマンド（iss-00007）",
	"`diff.patch` の生成、プレビューの要約の `warnings` の切り詰めと `diff_path`、旧パスの残りの検出（iss-00007。この Issue の保存は `plan.json` だけを書く）",
	"Rope、tsserver による実際のプランの計算（epic-00003、epic-00004）と、`install-skill`（epic-00005）",
	"空のディレクトリの移動・作成（epic の excludes のとおり、プランはファイルだけを運ぶ）",
	"ディレクトリの名前の大文字・小文字だけの変更（`pkg/` → `Pkg/`）。プランに含まれれば `PLAN_CONFLICT` で止める（design D-04）",
	"PyPI への公開",
]

requirements: {
	"R-01": {
		title: "CLI が、共通の JSON の封筒と、誤りの code から一意に決まる終了コードで結果を返す"
		text: """
			標準出力に1つの JSON だけを出す: `{"schema": "sem-refactor.cli/v1", "command": <サブコマンド名か null>, "ok": bool, "result": {...} | null, "error": {"code", "message", "hint", "details"} | null}`。
			`ok: true` のとき `error` は null、`ok: false` のとき `result` は null。終了コードは epic D-09 の表で `error.code` から決まる（0 成功、1 予期しない内部の誤り `INTERNAL_ERROR`、2、3、4、5、6）。
			この Issue の CLI のコマンドは `apply` だけで、ほかのサブコマンドは iss-00007 が足す。引数の誤り（サブコマンドがない、知らないサブコマンドや引数、必須の引数がない）は `INVALID_ARGUMENT`（終了コード2）の封筒になる。
			`-h`／`--help` は人向けの説明を出して終了コード0で終わる（封筒の対象外。design D-01）。
			"""
		acceptance: [
			"表の部品が epic D-09 のすべての code を持ち、各 code の終了コードが表と一致し、表にない code は表の部品が受け付けない（単体のテスト）",
			"`sem-refactor`（引数なし）、知らないサブコマンド、`apply` の必須の引数の欠け、知らない引数で、標準出力が封筒の JSON 1つだけ、`error.code` が `INVALID_ARGUMENT`、終了コードが2になる",
			"`apply` の成功と、`apply` から到達できる各 code（R-03、F-01〜F-04、F-06、F-07 のテスト）で、標準出力が封筒の JSON 1つだけになり、終了コードが表と一致する",
			"予期しない例外でも、標準出力は `INTERNAL_ERROR`（終了コード1）の封筒の JSON 1つで、traceback は標準エラーにだけ出る",
		]
	}
	"R-02": {
		title: "開発者が、uv で入れたパッケージに対して、品質ゲートを手元と CI（macOS と Linux）で同じコマンドで回せる"
		acceptance: [
			"`uv sync --locked` の後、`uv run sem-refactor --help` が終了コード0で、`uv run ruff check`、`uv run ruff format --check`、`uv run pyright`、`uv run pytest` がすべて通る",
			"GitHub Actions のワークフローが、pull request と main への push で、`ubuntu-latest` と `macos-latest` の両方で、Python 3.11 と 3.14 について上の4つのコマンドと、変更の範囲の `git diff --check`（design D-02）を走らせる",
			"実行時の依存が空（`[project] dependencies` が空のリスト）で、開発の依存（ruff、pyright、pytest）は `[dependency-groups]` の `dev` にだけある",
			"README に「開発」の節があり、上のコマンドと、テストが状態ディレクトリを一時ディレクトリに向けることと、置き換え直前の照合（内容と境界）の後の競合が保証の対象外であることが書かれている",
		]
	}
	"R-03": {
		title: "`apply --root <dir> --plan <plan_id>` が、検証に通ったプランだけを対象に書き込む"
		acceptance: [
			"編集だけ、移動（編集あり・なし）、作成、削除を含むプランを適用すると、対象の各ファイルの内容（バイト列）と一覧がプランどおりになり、`result` に `plan_id` と、編集・移動・作成・削除したファイルと作った・消したディレクトリの一覧が出る",
			"適用の後、プランの `plan.json` の `status` が `applied` になり、同じプランの2回目の `apply` は何も書かずに `PLAN_ALREADY_APPLIED`（終了コード3）で止まる",
			"移動先・作成先の親ディレクトリがなければ作られ、プランの移動と削除だけで空になった元のディレクトリ（`--root` 自身を除く）は消える。移動と削除の後も中身が残るディレクトリは消えない",
			"大文字・小文字を区別しないファイルシステムで、同じファイルの大文字・小文字だけの改名（`foo.py` → `Foo.py`、編集ありを含む）が反映され、ディレクトリの一覧に新しい名前だけが現れる（区別するファイルシステムでは、このテストを飛ばす）",
			"編集と移動の後も、ファイルの実行ビットが保たれ、改行コード（CRLF を含む）と UTF-8 の内容がバイト列のまま変わらない",
			"Git の worktree の対象で、`apply` の前後で Git の index が変わらない（`git ls-files --stage` が同じ）。対象の中に、一時ファイル、退避、プランが残らず、ロックのためのファイルも作られない",
			"存在しない `plan_id` は `PLAN_NOT_FOUND`（終了コード2）、形の誤った `plan_id`（`../` を含むなど）と、プランの `root` が `--root` の実パスと違うときは `INVALID_ARGUMENT`（終了コード2）で、どちらも対象に何も書かない",
		]
	}
	"R-04": {
		title: "ChangePlan を検証して、対象の外の状態ディレクトリに保存できる（iss-00007 とテストが使う部品）"
		text: """
			Python の関数 `save_plan`（design D-05）が、バックエンドの応答の `plan`（epic D-02 の形）と、`language`、`operation`、`request` を受け取り、
			形と条件、境界、`base_hashes` の再計算を確かめてから、`plans/<plan_id>/plan.json` を書き、`plan_id` を返す。対象には何も書かない。
			"""
		acceptance: [
			"正しいプランの保存の後、`plans/<plan_id>/plan.json` が、epic D-02 の項目に `schema`（`sem-refactor.changeplan/v1`）、`plan_id`、`created_at`、`root`（実パス）、`language`、`operation`、`request`、`status: ready`、`summary` を足した JSON になり、`plan_id` が `YYYYMMDDTHHMMSSZ-<8桁の16進>` の形になる",
			"保存の前後で、対象の `--root` の下のファイルの内容と一覧（隠しファイルを含む）が変わらない",
			"形の誤り（必須の項目がない、型が違う、知らない項目、`sha256:` と64桁の小文字の16進でないハッシュ、知らない `language`・`operation`）と、epic D-02 の条件1（同じリストの重複、編集して削除、移動して削除）の違反、`base_hashes` のキーが前パスの集合と一致しないものは、`BACKEND_PROTOCOL_ERROR`（終了コード4）で保存しない",
			"`base_hashes` が今のファイルと違う（ファイルがない、普通のファイルでないを含む）ときは `BACKEND_RACE`（終了コード4）で保存しない",
			"`request` が `operation` と `args` を持たない、move-file の `args.from`・`args.to` が文字列でないときは `BACKEND_PROTOCOL_ERROR`（終了コード4）で保存しない",
		]
	}
}

failures: {
	"F-01": {
		title:    "プランの `base_hashes` と今のファイルの SHA-256 が1つでも違えば、`apply` は何も書かずに止まる。書き込みの途中で違いに気づいたら、それまでの書き込みを戻して止まる"
		impact:   "古いプランが、利用者やエージェントの後からの編集を上書きする"
		recovery: "終了コード3、`PLAN_STALE` と、違うファイルの一覧（`error.details.paths`）。各ファイルを置き換える直前にも照合する。戻せないファイルがあれば F-04 の終了コード6。利用者はプランを作り直す"
	}
	"F-02": {
		title:    "プランのパスが、正規化した相対の POSIX 表記でない、絶対パス、`..` を含む、`.git` の下を指す（対象の中のシンボリックリンクの解決後を含む）、前パスがシンボリックリンクそのもの、途中のシンボリックリンクの解決後に `--root` かその Git worktree の外を指すときは、保存でも適用でも拒否する。適用では、各ファイルを置き換える直前にも、そのパスの境界を確かめ直す"
		impact:   "対象外のファイルや別のリポジトリを読み書きする、リンクを普通のファイルに置き換える"
		recovery: "終了コード3、`PATH_OUTSIDE_ROOT`（`error.details.reason` に理由）か `PATH_IS_SYMLINK` と、そのパス。保存と前検証では何も書かず、書き込みの途中で見つけたら戻して止まる（戻せないファイルがあれば F-04 の終了コード6）。利用者は正しい `--root` でプランを作り直す"
	}
	"F-03": {
		title:    "移動・作成の先、または move-file の移動先（`request.args.to`。ディレクトリの移動を含む）がすでにある、操作どうしが同じパス（大文字・小文字を区別しないファイルシステムでは畳んだ名前）で衝突する、`conflicts` が空でないプランは保存しない。`apply` の時点で先が現れていても、何も書かずに、または戻して止まる"
		impact:   "既存のファイルや、検証の後に現れたファイルを上書きする"
		recovery: "終了コード3、`PLAN_CONFLICT`。`error.details.conflicts` に衝突（パスと理由）を示す。移動・作成は先を排他的に作る（`O_CREAT | O_EXCL`）ので、検証の後に現れた先も上書きしない"
	}
	"F-04": {
		title:    "書き込みの途中で失敗したら、退避した元の内容から逆順に戻し、作ったファイルとディレクトリを消し、戻せなかったファイルを示す。sem-refactor が書いた後に外から変えられたファイルは戻しで上書き・削除せず、戻しも対象の外へは書かない"
		impact:   "一部だけ書き換わり、import が壊れた状態が残る"
		recovery: "書く前に、すべての前パスの内容とモードを状態ディレクトリの `plans/<plan_id>/backup/` の下に退避する。戻せれば終了コード5 `APPLY_FAILED_ROLLED_BACK`（原因が F-01・F-02・F-03 ならその code と終了コード3）、戻せないファイルがあれば終了コード6 `APPLY_FAILED_PARTIAL` と、その一覧と退避先"
	}
	"F-06": {
		title:    "状態ディレクトリの実パスが、対象の `--root` の中、または `--root` を含む Git worktree の最上位の中にあるときは（Git のコマンドが使えないときも）、状態ディレクトリを作る前に、何も書かずに止まる"
		impact:   "対象リポジトリに、プランや退避した元のソース、ロックが入り込む（init-00001 R-01 の違反）"
		recovery: "終了コード3、`STATE_DIR_INSIDE_TARGET` と、状態ディレクトリと対象の実パス。利用者は `SEM_REFACTOR_STATE_DIR` を対象の外に向ける。状態ディレクトリを作れない・書けないときは終了コード4 `STATE_DIR_UNWRITABLE`"
	}
	"F-07": {
		title:    "同じ `--root` に対する `apply` が同時に2つ走ったら（状態ディレクトリが違っても）、後のほうは対象に何も書かずに止まる"
		impact:   "2つの適用が交互に書き、戻しも壊れる"
		recovery: "`--root` の実パスのディレクトリそのものを `os.open(root, O_RDONLY | O_DIRECTORY)` で開いた記述子への `fcntl.flock(LOCK_EX | LOCK_NB)`（epic D-06 手順1）で止める。対象の中にファイルを作らない。終了コード3、`APPLY_LOCKED`。先の適用が終われば、もう一度実行できる"
	}
}

constraints: [
	"Python 3.11 以上。統合核は標準ライブラリだけで書き、実行時の依存を持たない",
	"対象のファイルの読み書きはバイト列で行う。`new_content` と `content` は UTF-8 に符号化して書き、改行コードを変えない",
	"サポートする OS は macOS と Linux（`fcntl`、`O_NOFOLLOW` を使う）。Windows は対象外（init-00001 の excludes）",
	"sem-refactor 以外のプロセスが、置き換え直前の照合（内容と境界）の後の極めて短い間に、同じファイルを書く、またはその途中のディレクトリをシンボリックリンクなどに置き換える競合は、保証の対象外とし、README に明記する（epic の constraints）。`flock` は助言的なロックで、sem-refactor 以外の書き込みは止めない",
	"テストは一時ディレクトリの中だけで対象と状態ディレクトリを作り、`SEM_REFACTOR_STATE_DIR` を一時ディレクトリに向け、`XDG_STATE_HOME` と利用者のホームの下に書かない",
	"公開 OSS。秘密情報と機械固有の絶対パスをコード、テスト、文書に入れない",
	"epic-00002 の design.cue の契約（D-02〜D-06、D-09）を変えない。契約の解釈が必要なところは、この Issue の design.cue に、意味を変えない解釈として書く",
]

decisions: [
	"F-07（同時の apply の排他）を含める。統括の依頼書の一覧には無かったが、正本の epic-00002 の plan.cue の slices.\"iss-00006\".covers に含まれるため（2026-12-04、タスク担当の判断。統括に伝えた）",
	"予期しない例外は `INTERNAL_ERROR`（終了コード1）の封筒にし、traceback は標準エラーへ出す。D-02 の条件の形の誤りと条件1の違反は `BACKEND_PROTOCOL_ERROR`、条件2〜4の違反は `PLAN_CONFLICT`。どちらも統括が epic-00002 の design.cue（D-02 の前書き、D-09）に反映した（2026-12-04、統括の回答 msg_edd40d174558）",
	"保存の部品は `plan.json` だけを書き、`diff.patch` と要約の `diff_path` は iss-00007 が足す。epic の slices が「D-05 のうち保存」をこの Issue に、「プレビュー（要約、diff、D-05）」を iss-00007 に分けているため",
	"MVP の PR のマージは統括（agent）が行う。本人の言葉:『このMVPの作成についてはプルリクエストのマージ許可を統括あなた自身に付与します。ユーザーはプルリクエストを確認しないし、マージ可否の判断もしません。あなた自身で自己診断して進めてください。』（2026-12-04、統括セッションの会話。init-00001 の decisions にも記録）",
]
