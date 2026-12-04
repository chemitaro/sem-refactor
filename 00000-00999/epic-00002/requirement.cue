package spec

// 要件（Epic）。統合 CLI と安全核。init-00001 から R-01、R-04、R-05、F-01〜F-04、F-06 を任された。

schema: "specdock/v1"

assurance: {
	level:  "strict"
	reason: "対象ファイルへ書き込む唯一の経路で、ハッシュ・境界・衝突の検証に欠陥があれば利用者のコードを壊し、ChangePlan とバックエンド呼び出しの契約は全言語が依存する"
}

purpose: "どの言語のバックエンドが作ったプランも、同じ検証と同じ書き込みの経路を通して、安全に、短い出力で、エージェントに渡す。"

includes: [
	"Python パッケージの骨格（uv、hatchling、`sem-refactor` のエントリーポイント）、開発の品質ゲート（ruff、pyright、pytest）と GitHub Actions",
	"ChangePlan の JSON の形と検証、外部の状態ディレクトリへの保存、`apply` の検証と書き込みと戻し",
	"バックエンドの子プロセス呼び出し、言語の振り分け、プレビューの要約と diff、旧パスの残りの検出、`doctor` の枠組み",
	"テスト用の偽のバックエンド（ChangePlan をそのまま返す）",
]

excludes: [
	"Rope と tsserver による実際のプランの計算（epic-00003、epic-00004）",
	"`install-skill`（epic-00005）",
]

requirements: {
	"R-01": {
		title: "CLI の全コマンドが、共通の JSON の封筒と終了コードで結果を返す"
		text: """
			`--json`（既定で有効、MVP はエージェント向けに JSON だけを出す）の出力は1つの JSON:
			`{"schema": "sem-refactor.cli/v1", "command": ..., "ok": bool, "result": {...} | null, "error": {"code", "message", "hint", "details"} | null}`。
			終了コード: 0 成功、2 引数の誤り、3 安全のための拒否（fail-closed）、4 環境・エンジンの誤り、5 適用の失敗（戻した）、6 適用の失敗（戻せないファイルがある）。
			"""
		acceptance: [
			"各コマンドの成功と失敗で、標準出力が上の形の JSON 1つだけになり、終了コードが表と一致する",
		]
	}
	"R-02": {
		title: "変更するコマンドは、プランを外部に保存して短い要約を返し、対象を変えない"
		acceptance: [
			"`move-file`、`move-symbol`、`rename-symbol` の成功時の `result` が `plan_id`、`operation`、`language`、`files_changed`、`files_moved`、`files_created`、`files_deleted`、`warnings`、`conflicts`、`diff_path`、`applyable` を持つ",
			"コマンドの前後で、対象の `--root` の下のファイルの内容と一覧が変わらない",
			"プランは `$SEM_REFACTOR_STATE_DIR`、なければ `$XDG_STATE_HOME/sem-refactor`、なければ `~/.local/state/sem-refactor` の `plans/<plan_id>/` に `plan.json` と `diff.patch` として置かれる",
		]
	}
	"R-03": {
		title: "`apply --root <dir> --plan <plan_id>` が、検証に通ったプランだけを書き込む"
		acceptance: [
			"編集、移動、作成、削除を含むプランを適用すると、対象がプランどおりの状態になり、`result` に書いたファイルの一覧が出る",
			"適用したプランは `applied` と記録され、2回目の `apply` は拒否される",
			"macOS の大文字・小文字だけの改名（`foo.py` → `Foo.py`）が、一時名を経て正しく反映される",
			"移動で空になった元のディレクトリ（プランの移動だけで空になったもの）は消える",
		]
	}
	"R-04": {
		title: "言語ごとのバックエンドを、共通の契約で子プロセスとして呼び出す"
		acceptance: [
			"偽のバックエンドを登録したテストで、要求の JSON が契約どおりに渡り、応答の ChangePlan が検証・保存される",
			"バックエンドの言語は、`--language` の指定、なければ対象ファイルの拡張子で決まる",
		]
	}
	"R-05": {
		title: "`doctor --root <dir>` が、共通の項目と言語ごとの項目を集めて返す"
		acceptance: [
			"共通の項目（状態ディレクトリが対象の外にあり書けるか、`--root` が存在するか、Git の worktree か）と、各バックエンドの `doctor` の応答を、`checks: [{id, language, status: ok|warning|error, message, hint}]` で返す",
			"バックエンドが起動できないときも、その言語の項目を error として返し、ほかの言語の項目は返す",
		]
	}
	"R-06": {
		title: "旧パス・旧名の文字列の残りを、警告で示す"
		text:  "静的解析が書き換えられない動的・文字列の参照（init-00001 F-06）を見逃さないため、統合核が、プランの適用後にも残る旧モジュールパス、旧ファイルパス、旧シンボル名の文字列を、対象の追跡対象のファイルから探す。"
		acceptance: [
			"プランの要約の `warnings` に、`{code: \"LEFTOVER_REFERENCE\", path, line, text}` が上限件数まで入り、超えた数が示される",
		]
	}
}

failures: {
	"F-01": {
		title:    "プランの `base_hashes` と、対象の今のファイルの SHA-256 が1つでも違えば、`apply` は何も書かずに止まる"
		impact:   "古いプランが、後からの編集を上書きする"
		recovery: "終了コード3、`PLAN_STALE` と違うファイルの一覧。利用者はプランを作り直す"
	}
	"F-02": {
		title:    "プランのパスが絶対パス、`..` を含む、`--root` やその Git worktree の外を指す（シンボリックリンクの解決後を含む）、`.git` の下を指すときは拒否する"
		impact:   "対象外のファイルを書き換える"
		recovery: "終了コード3、`PATH_OUTSIDE_ROOT` などとパス。プランの保存の時点と、`apply` の時点の両方で拒否する"
	}
	"F-03": {
		title:    "移動・作成の先がすでにある、同じパスへの書き込みが重なる、`conflicts` が空でないプランは、適用できない"
		impact:   "既存のファイルを上書きする"
		recovery: "プランは `applyable: false` で保存し、要約と `apply` の拒否（終了コード3、`PLAN_CONFLICT`）で衝突を示す"
	}
	"F-04": {
		title:    "書き込みの途中で失敗したら、退避した元の内容から戻し、戻せなかったファイルを示す"
		impact:   "一部だけ書き換わった状態が残る"
		recovery: "元の内容を状態ディレクトリに退避してから書き、失敗時に戻す。戻せれば終了コード5、戻せないファイルがあれば終了コード6と、その一覧と退避先"
	}
	"F-05": {
		title:    "バックエンドの異常（起動できない、時間切れ、契約に合わない応答、誤りの応答）は、プランを保存せずに止まる"
		impact:   "壊れたプランや不完全なプランが保存され、適用される"
		recovery: "終了コード4、`BACKEND_*` の誤りと、バックエンドの標準エラーの末尾を示す"
	}
	"F-06": {
		title:    "状態ディレクトリが対象の `--root` の中にあるときは、何も書かずに止まる"
		impact:   "対象リポジトリにプランが入り込む（init-00001 R-01 の違反）"
		recovery: "終了コード3、`STATE_DIR_INSIDE_ROOT`。利用者は `SEM_REFACTOR_STATE_DIR` を外に向ける"
	}
}

constraints: [
	"Python 3.11 以上。実行時の依存は Rope（バックエンド用）だけを基本にし、統合核は標準ライブラリで書く",
	"対象のファイルの読み書きはバイト列で行い、改行コードと文字コード（UTF-8 を前提、読めなければ拒否）を変えない",
]

decisions: [
	"ChangePlan の `edits` は、置換の範囲ではなく、書き換え後のファイル全体の内容（`new_content`）で渡す。Rope は新しい内容を直接返し、tsserver の範囲（UTF-16 の位置）は TS 側で適用できるので、言語をまたぐ位置の換算の誤り（Unicode の位置）を契約から外せる",
	"バックエンドの子プロセスの既定の時間切れは 120 秒で、`--timeout` で変えられる",
]
