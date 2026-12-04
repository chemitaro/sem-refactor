package spec

// 設計（Epic）。ここの D-02（ChangePlan）と D-03（バックエンド呼び出し）は、epic-00003 と epic-00004 が従う横断契約の正本。

goals: [
	"安全の判断を1か所（統合核）に集める",
	"バックエンドを、標準入出力の JSON 1往復だけで試せる独立した部品にする",
]

design: {
	"D-01": {
		title: "パッケージの構成と CLI"
		text: """
			- `src/sem_refactor/cli.py`: argparse。サブコマンド `doctor`、`move-file`、`move-symbol`、`rename-symbol`、`apply`（`install-skill` は epic-00005 が足す）。
			- 共通の引数: `--root <dir>`（必須）、`--language {python,typescript}`、`--timeout <秒>`、`--json`。
			- 操作の引数: `move-file --from <path> --to <path>`、`move-symbol --from <file> --symbol <name> --to <file>`、`rename-symbol --file <file> --symbol <name> --to <new-name>`。
			  パスは `--root` からの相対、または `--root` の中を指す絶対パス（内部では相対に正規化する）。
			- 言語固有の引数は、そのまま要求の `options` に入れて渡す（Python: `--source-root`（複数可）、`--python-venv`。TypeScript: `--tsconfig`）。統合核は意味を解釈しない。
			- 出力は R-01 の封筒。開発の品質ゲート: `uv run ruff check`、`uv run ruff format --check`、`uv run pyright`、`uv run pytest`。
			"""
		satisfies: ["R-01"]
	}
	"D-02": {
		title: "ChangePlan（`sem-refactor.changeplan/v1`）"
		text: """
			バックエンドが返す `plan` と、統合核が保存する `plan.json` の形。パスはすべて `--root` からの相対の POSIX 表記。

			```json
			{
			  "edits":   [{"path": "pkg/a.py", "new_content": "<書き換え後の全文>"}],
			  "moves":   [{"from": "pkg/old.py", "to": "pkg/sub/new.py"}],
			  "creates": [{"path": "pkg/sub/__init__.py", "content": ""}],
			  "deletes": [{"path": "pkg/empty_mod.py"}],
			  "base_hashes": {"pkg/a.py": "sha256:<hex>", "pkg/old.py": "sha256:<hex>"},
			  "warnings":  [{"code": "...", "message": "...", "path": "...", "line": 1}],
			  "conflicts": [{"code": "...", "message": "...", "path": "..."}],
			  "engine": {"name": "rope", "version": "1.15.0"}
			}
			```

			意味:
			- `edits[].path` と `moves[].from` と `deletes[].path` は、適用前のパスを指す。適用は「編集を元のパスの内容に当ててから、移動する」の順で、移動するファイルの編集は移動先に運ばれる。
			- `creates[].path` は適用後のパスで、適用前に存在してはならず、移動先とも重ならない。
			- `base_hashes` は、`edits`、`moves`、`deletes` が触る適用前のファイルすべての SHA-256（バイト列）。バックエンドが読んだ時点の値で、統合核は受け取った直後に再計算し、違えば `BACKEND_RACE` で止まる。
			- ディレクトリの移動は、ファイルごとの `moves` に展開して渡す。
			- 統合核が保存する `plan.json` は、上に `schema`、`plan_id`、`created_at`、`root`（実パス）、`language`、`operation`、`request`、`status`（`ready`、`blocked`、`applied`）、`summary` を足す。
			"""
		satisfies: ["R-02", "R-03"]
	}
	"D-03": {
		title: "バックエンド呼び出しの契約（`sem-refactor.backend/v1`）"
		text: """
			- 起動: Python は `[sys.executable, "-m", "sem_refactor.backends.python"]`、TypeScript は `["node", <同梱の backend.mjs>]`。作業ディレクトリは `--root`。環境変数は引き継ぐ。
			- 要求（標準入力に JSON 1つ）: `{"protocol": "sem-refactor.backend/v1", "operation": "move-file" | "move-symbol" | "rename-symbol" | "doctor", "root": "<実パス>", "args": {...}, "options": {...}}`。
			  `args` は操作ごと: move-file `{from, to}`、move-symbol `{from, symbol, to}`、rename-symbol `{file, symbol, new_name}`、doctor `{}`。
			- 応答（標準出力に JSON 1つ）: 成功 `{"protocol": ..., "ok": true, "plan": <D-02>}`（doctor は `"checks": [...]`）、失敗 `{"protocol": ..., "ok": false, "error": {"code", "message", "details"}}`。
			  バックエンドの誤りの code は `SYMBOL_AMBIGUOUS`、`SYMBOL_NOT_FOUND`、`DESTINATION_EXISTS`、`UNSUPPORTED_ENGINE`、`UNSUPPORTED_SYNTAX`、`INVALID_REQUEST`、`ENGINE_ERROR` を基本にし、統合核は終了コード3（前の4つと `INVALID_REQUEST`）か4（ほか）に写す。
			- バックエンドは対象のファイルに書かず、対象の中にファイルを作らない。統合核の保存や適用の部品を import しない（契約の型の定義だけは共有してよい）。
			- 統合核の検証: 応答の形（D-02）、パスの境界（D-04）、`base_hashes` の再計算、`creates` の先が存在しないこと。
			"""
		satisfies: ["R-04", "F-05"]
	}
	"D-04": {
		title: "パスの境界の検証"
		text: """
			`--root` の実パスを基準に、プランのすべてのパス（適用前・適用後）について、正規化した相対パスであること、`..` と絶対パスを含まないこと、
			親ディレクトリのシンボリックリンクを解決した実パスが `--root` の中にあること、`.git` の下でないことを確かめる。
			`--root` が Git の worktree の中なら、`git rev-parse --show-toplevel` の外を指さないことも確かめる。プランの保存の時点と `apply` の時点の両方で行う。
			"""
		satisfies: ["F-02"]
	}
	"D-05": {
		title: "プランの保存と要約"
		text: """
			- 状態ディレクトリ: `$SEM_REFACTOR_STATE_DIR` → `$XDG_STATE_HOME/sem-refactor` → `~/.local/state/sem-refactor`。`--root` の中なら止まる（F-06）。
			- `plan_id`: `YYYYMMDDTHHMMSSZ-<8桁の16進の乱数>`。`plans/<plan_id>/plan.json` と `diff.patch`（unified diff、移動は `rename from/to` の Git 形式）。
			- 要約（R-02）の `files_*` は件数、`warnings` と `conflicts` は上限 20 件まで本文を入れ、超えた数を `*_truncated` で示す。
			- `applyable` は、`conflicts` が空で、移動・作成の先が存在しないときだけ true。false なら `status: blocked` で保存し、終了コード3を返す。
			"""
		satisfies: ["R-02", "F-03", "F-06"]
	}
	"D-06": {
		title: "適用（apply）"
		text: """
			1. `plan.json` を読み、`status` が `ready` で、`root` の実パスが `--root` と一致することを確かめる。
			2. D-04 の境界と、`base_hashes` を今のファイルで再計算して一致することを確かめる（F-01）。移動・作成の先が存在しないことを確かめる（F-03）。
			3. 触るファイルの元の内容を `plans/<plan_id>/backup/` に退避する。
			4. 編集を一時ファイル（同じディレクトリ）に書いて `os.replace` し、移動を行う（大文字・小文字だけの改名は一時名を経る）。作成、削除、空になった元のディレクトリの削除を行う。
			5. 途中で失敗したら、退避から逆順に戻す（F-04）。成功したら `status: applied` を記録する。
			Git の index は変えない。ファイルのモード（実行ビット）は保つ。
			"""
		satisfies: ["R-03", "F-01", "F-03", "F-04"]
	}
	"D-07": {
		title: "doctor の枠組み"
		text:  "共通の項目を統合核が調べ、各言語のバックエンドに `doctor` の要求を送って項目を集める。起動の失敗はその言語の error 1件にし、ほかは続ける。"
		satisfies: ["R-05"]
	}
	"D-08": {
		title: "旧パス・旧名の残りの検出"
		text: """
			バックエンドの応答に `leftover_patterns`（探す文字列の一覧。例: Python の `pkg.old_mod`、`pkg/old_mod`、TypeScript の `./old/path`、旧シンボル名）を任意で含められる。
			統合核は、Git の worktree なら `git ls-files` の、そうでなければ既知の除外（`.git`、`.venv`、`node_modules` など）を除いたテキストファイルを、適用後の内容で探し、
			プランで書き換え済みの箇所を除いた一致を `LEFTOVER_REFERENCE` の警告にする。
			"""
		satisfies: ["R-06"]
	}
}

compatibility: "`sem-refactor.cli/v1`、`sem-refactor.changeplan/v1`、`sem-refactor.backend/v1` の3つの版を付ける。形を壊す変更は版を上げる。"

risks: [
	"全文の `new_content` は大きなファイルでプランが大きくなる（外部に保存するので出力の量には影響しない）",
	"大文字・小文字を区別しないファイルシステムでの存在確認は、実際の名前を `os.listdir` で比べる必要がある",
]
