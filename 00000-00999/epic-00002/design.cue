package spec

// 設計（Epic）。ここの D-02（ChangePlan）、D-03（バックエンド呼び出し）、D-09（誤りの code と終了コード）は、
// epic-00003、epic-00004、epic-00005 が従う横断契約の正本。

goals: [
	"安全の判断を1か所（統合核）に集める",
	"バックエンドを、標準入出力の JSON 1往復だけで試せる独立した部品にする",
]

design: {
	"D-01": {
		title: "パッケージの構成と CLI"
		text: """
			- `src/sem_refactor/cli.py`: argparse。サブコマンド `doctor`、`move-file`、`move-symbol`、`rename-symbol`、`apply`（`install-skill` は epic-00005 が足す）。
			- 共通の引数: `--root <dir>`（必須）、`--language {python,typescript}`、`--timeout <秒>`、`--json`（受け付けるが、出力は常に JSON なので意味を変えない。handoff の例との互換のため）。
			- 操作の引数: `move-file --from <path> --to <path>`、`move-symbol --from <file> --symbol <name> --to <file>`、`rename-symbol --file <file> --symbol <name> --to <new-name>`。
			  パスは `--root` からの相対、または `--root` の中を指す絶対パス（内部では相対に正規化する）。
			- 言語固有の引数は、そのまま要求の `options` に入れて渡す（Python: `--source-root`（複数可）、`--python-venv`。TypeScript: `--tsconfig`（複数可））。統合核は意味を解釈しない。
			- 言語の決め方は R-04 のとおり。
			- 出力は R-01 の封筒。開発の品質ゲート: `uv run ruff check`、`uv run ruff format --check`、`uv run pyright`、`uv run pytest`。
			"""
		satisfies: ["R-01", "R-04"]
	}
	"D-02": {
		title: "ChangePlan（`sem-refactor.changeplan/v1`）"
		text: """
			バックエンドが返す `plan` と、統合核が保存する `plan.json` の形。パスはすべて `--root` からの相対の POSIX 表記で、ファイルだけを指す（ディレクトリは指さない）。

			```json
			{
			  "edits":   [{"path": "pkg/a.py", "new_content": "<書き換え後の全文>"}],
			  "moves":   [{"from": "pkg/old.py", "to": "pkg/sub/new.py"}],
			  "creates": [{"path": "pkg/sub/__init__.py", "content": ""}],
			  "deletes": [{"path": "pkg/empty_mod.py"}],
			  "base_hashes": {"pkg/a.py": "sha256:<hex>", "pkg/old.py": "sha256:<hex>", "pkg/empty_mod.py": "sha256:<hex>"},
			  "warnings":  [{"code": "...", "message": "...", "path": "...", "line": 1}],
			  "conflicts": [],
			  "leftover_patterns": ["pkg.old", "pkg/old"],
			  "engine": {"name": "rope", "version": "1.15.0"}
			}
			```

			意味:
			- 適用前のパス（前パス）: `edits[].path`、`moves[].from`、`deletes[].path`。適用後のパス（後パス）: `moves[].to`、`creates[].path`、移動も削除もされない前パス。
			- 適用は「編集を前パスの内容に当ててから、移動する」。移動するファイルの編集は移動先に運ばれる。
			- `base_hashes` は、すべての前パスの SHA-256（バイト列）を持つ。
			- ディレクトリの移動は、ファイルごとの `moves` に展開して渡し、移動の要求のディレクトリ自体（`request.to`）は統合核が D-06 で確かめる。

			プランが正しい条件（統合核が保存の前に確かめ、`apply` でも確かめ直す。形の誤りと条件1の違反はバックエンドの契約違反 `BACKEND_PROTOCOL_ERROR`、条件2〜4の違反は F-03 の衝突 `PLAN_CONFLICT`）:
			1. 各リストの中で同じパスは1回だけ。前パスは `edits` と、`moves.from` または `deletes` の高々1つずつに現れてよい（編集してから移動は可、編集して削除・移動して削除は不可）。
			2. 後パスはすべて互いに異なる（大文字・小文字を区別しないファイルシステムでは、畳んだ名前で異なる。ただし同じファイルの大文字・小文字だけの改名は除く）。
			3. 新しく生じる後パス（`moves[].to` と `creates[].path`）が、移動も削除もされない既存のファイルと一致せず、ファイルシステム上にも存在しない（下の「存在」の規則）。
			4. `conflicts` が空。空でなければ `PLAN_CONFLICT`。

			「移動先・作成先が存在する」の共通の規則（バックエンドも同じ規則で `DESTINATION_EXISTS` を返す）:
			先のパスそのものに、ファイルシステム上で同じ名前（大文字・小文字を区別しないファイルシステムでは畳んだ名前）のもの（種類を問わない）があれば存在する。
			先の途中の各階層は、ディレクトリ（またはまだないこと）なら問題なく、ディレクトリでないもの（ファイルなど）があれば存在する（その下に作れないため）。既存の親ディレクトリへの移動は妨げない。
			ただし、先のパスそのものが移動元と同じファイル（`os.path.samefile`）なら、大文字・小文字だけの改名として存在しないとみなす。
			"""
		satisfies: ["R-02", "R-03", "F-03"]
	}
	"D-03": {
		title: "バックエンド呼び出しの契約（`sem-refactor.backend/v1`）"
		text: """
			- 起動: Python は `[sys.executable, "-I", "-B", "-m", "sem_refactor.backends.python"]`（`-I` で作業ディレクトリと `PYTHON*` の環境変数を探索パスに入れない）、
			  TypeScript は `["node", <同梱の backend.mjs>]`。作業ディレクトリは対象の外（状態ディレクトリの `tmp/`）。対象の場所は要求の `root` で渡す。
			- 要求（標準入力に JSON 1つ）: `{"protocol": "sem-refactor.backend/v1", "operation": "move-file" | "move-symbol" | "rename-symbol" | "doctor", "root": "<実パス>", "args": {...}, "options": {...}, "started_at_ns": <整数>}`。
			  `args` は操作ごと: move-file `{from, to}`、move-symbol `{from, symbol, to}`、rename-symbol `{file, symbol, new_name}`、doctor `{}`。
			  `options` の鍵（指定されたものだけ。値は CLI に渡された文字列のまま）: Python は `source_roots: [str]`（`--source-root`、指定の順）と `python_venv: str`（`--python-venv`）、TypeScript は `tsconfigs: [str]`（`--tsconfig`）。
			- 応答（標準出力に JSON 1つ）: 成功 `{"protocol": ..., "ok": true, "plan": <D-02>}`（doctor は `"checks": [...]`）、失敗 `{"protocol": ..., "ok": false, "error": {"code", "message", "details"}}`。
			  バックエンドが返してよい code は D-09 の「バックエンド」の行だけ。応答の鍵はちょうど上のもの（`error` は `{code, message, details}`、doctor の `checks` の各要素は `{id, status: ok|warning|error, message, hint?}`）。
			  成功の応答の後は終了の状態0で終わり、応答の前に自分が起動した子孫（tsserver など）を止めて、標準出力・標準エラーを持つ子孫を残さない。検証の細部（JSON の読み方、誤りの写し、`hint`）は iss-00007 の design.cue D-02。
			- 内容の一致: バックエンドは、計算に使った内容と `base_hashes` が同じバイト列から出たことを保証する。保証できない変化（計算の途中で、前パスのファイルの `st_mtime_ns` または `st_ctime_ns` が `started_at_ns` 以後になった）を見つけたら `BACKEND_RACE` を返す。
			  `st_ctime_ns` は内容の置き換えや改名で必ず更新され、利用者の操作（`touch` など）で戻せないので、mtime を保ったままの置き換えも検出できる。統合核も、受け取った直後に前パスのハッシュを再計算し、違えば `BACKEND_RACE` で止まる。
			- バックエンドは対象のファイルに書かず、対象の中にファイルを作らず、対象のコードを import・実行しない。統合核の保存や適用の部品を import しない（契約の型と D-02 の「存在」の規則の小さな部品だけは共有してよい）。
			- 統合核の検証: 応答の形と D-02 の条件、D-04 の境界、`base_hashes` の再計算。
			"""
		satisfies: ["R-04", "F-05"]
	}
	"D-04": {
		title: "パスの境界の検証"
		text: """
			`--root` の実パスを基準に、プランのすべての前パスと後パスについて確かめる:
			正規化した相対パスであること、`..` と絶対パスを含まないこと、`.git` の下でないこと、
			前パスと既存のファイルはそれ自体がシンボリックリンクでないこと（`PATH_IS_SYMLINK`）、
			途中のディレクトリのシンボリックリンクをすべて解決した実パスが `--root` の中にあること（`PATH_OUTSIDE_ROOT`）。
			`--root` が Git の worktree の中なら、`git rev-parse --show-toplevel` の外を指さないことも確かめる。プランの保存の時点と `apply` の時点の両方で行う。
			"""
		satisfies: ["F-02"]
	}
	"D-05": {
		title: "状態ディレクトリ、プランの保存と要約"
		text: """
			- 状態ディレクトリ: `$SEM_REFACTOR_STATE_DIR` → `$XDG_STATE_HOME/sem-refactor` → `~/.local/state/sem-refactor`。実パスが `--root` の中、または `--root` を含む Git worktree の最上位の中なら止まる（F-06）。
			- `plan_id`: `YYYYMMDDTHHMMSSZ-<8桁の16進の乱数>`。`plans/<plan_id>/plan.json` と `diff.patch`（unified diff、移動は `rename from/to` の Git 形式）。
			- `plan.json` は D-02 に `schema`、`plan_id`、`created_at`、`root`（実パス）、`language`、`operation`、`request`、`status`（`ready`、`applied`）、`summary` を足す。
			- 要約（R-02）の `files_*` は件数、`warnings` は上限 20 件まで本文を入れ、超えた数を `warnings_truncated` で示す。
			- D-02 の条件に反する応答（衝突を含む）は保存しない（F-03）。
			"""
		satisfies: ["R-02", "F-03", "F-06"]
	}
	"D-06": {
		title: "適用（apply）"
		text: """
			1. `--root` の実パスのディレクトリそのものを開いた記述子（`os.open(root, O_RDONLY | O_DIRECTORY)`）に `fcntl.flock(LOCK_EX | LOCK_NB)` を掛ける（取れなければ F-07）。状態ディレクトリの場所に依らず、同じ `--root` への sem-refactor の適用どうしが排他になり、対象の中にファイルを作らない。
			2. `plan.json` を読み、`status` が `ready` で、`root` の実パスが `--root` と一致することを確かめる。
			3. D-04 の境界、D-02 の条件、`base_hashes` と今のファイルの一致（F-01）、新しく生じる後パスと `request.to`（move-file）が存在しないこと（D-02 の規則、F-03）を確かめる。
			4. すべての前パスの今の内容を `plans/<plan_id>/backup/` に退避する。
			5. 書き込み: 各ファイルについて、置き換える直前に、もう一度ハッシュを照合し（F-01）、そのパスの D-04 の境界（親ディレクトリの実パスが `--root` の中にあり、先がシンボリックリンクでないこと）も確かめ直し（F-02）、
			   - 編集だけ: 同じディレクトリの一時ファイルに書いて `os.replace`。
			   - 移動（編集ありも含む）: 先の親ディレクトリを作り（作ったものを記録）、先を排他的に作って（`O_CREAT | O_EXCL`）内容とモードを書き、元を消す。大文字・小文字だけの改名は一時名を経る。
			   - 作成: 親ディレクトリを作り、排他的に作る。先がすでにあれば `PLAN_CONFLICT` で戻す。
			   - 削除: 照合してから消す。
			   最後に、プランの移動と削除だけで空になった元のディレクトリを消す。
			6. 途中で失敗したら、書いたものを逆順に戻し（退避から内容を戻し、作ったファイルとディレクトリを消す）、F-01、F-03、F-04 の終了コードで止まる。成功したら `status: applied` を記録してロックを外す。
			Git の index は変えない。ファイルのモード（実行ビット）は保つ。
			"""
		satisfies: ["R-03", "F-01", "F-03", "F-04", "F-07"]
	}
	"D-07": {
		title: "doctor の枠組み"
		text:  "共通の項目を統合核が調べ、各言語のバックエンドに `doctor` の要求を送って項目を集める。起動の失敗はその言語の error 1件にし、ほかは続ける。"
		satisfies: ["R-05"]
	}
	"D-08": {
		title: "旧パス・旧名の残りの検出"
		text: """
			バックエンドの応答の `leftover_patterns`（探す文字列。例: Python の `pkg.old_mod`、`pkg/old_mod`、TypeScript の `./old/path`、旧シンボル名）を、適用後のファイルの集合の UTF-8 のテキストファイルについて、適用後の内容で探し、一致を `LEFTOVER_REFERENCE` の警告にする。
			適用後のファイルの集合 = 今のファイル（Git の worktree なら `git ls-files --cached --others --exclude-standard`、そうでなければ既知の除外（`.git`、`.venv`、`node_modules` など）を除いたもの）から `moves[].from` と `deletes` を除き、`moves[].to` と `creates[].path` を足したもの。
			内容は、編集のあるファイルは `new_content`、移動したファイルは移動元の（編集を当てた）内容、作成したファイルは `content`。警告の `path` は適用後のパス。
			"""
		satisfies: ["R-06"]
	}
	"D-09": {
		title: "誤りの code と終了コードの表"
		text: """
			| 終了コード | 出す側 | code |
			|---|---|---|
			| 1 | 統合核 | `INTERNAL_ERROR`（予期しない例外。CLI が捕まえて封筒の JSON を出し、traceback は標準エラーへ） |
			| 2 | 統合核 | `INVALID_ARGUMENT`、`LANGUAGE_AMBIGUOUS`、`PLAN_NOT_FOUND` |
			| 3 | バックエンド | `SYMBOL_NOT_FOUND`、`SYMBOL_AMBIGUOUS`、`DESTINATION_EXISTS`、`NAME_CONFLICT`（改名・移動の新しい名前が、宣言の場所ですでに使われている）、`UNSUPPORTED_SYNTAX`、`UNSUPPORTED_TARGET`（操作できない種類のシンボル・ファイル）、`INVALID_REQUEST` |
			| 3 | 統合核 | `PLAN_STALE`、`PLAN_CONFLICT`、`PLAN_ALREADY_APPLIED`、`PATH_OUTSIDE_ROOT`、`PATH_IS_SYMLINK`、`STATE_DIR_INSIDE_TARGET`、`APPLY_LOCKED`、`SKILL_CONFLICT`、`SKILL_TARGET_UNSAFE`（epic-00005） |
			| 4 | バックエンド | `UNSUPPORTED_ENGINE`（エンジンの版や実行環境が対応外）、`ENGINE_ERROR`（エンジンの例外）、`BACKEND_RACE` |
			| 4 | 統合核 | `BACKEND_START_FAILED`、`BACKEND_TIMEOUT`、`BACKEND_PROTOCOL_ERROR`、`BACKEND_RACE`、`STATE_DIR_UNWRITABLE` |
			| 5 | 統合核 | `APPLY_FAILED_ROLLED_BACK` |
			| 6 | 統合核 | `APPLY_FAILED_PARTIAL` |

			バックエンドが表にない code を返したら `BACKEND_PROTOCOL_ERROR` にする。`PLAN_STALE` と `PLAN_CONFLICT` を書き込みの途中で検出して戻した場合も、その code と終了コード3を返す（戻せないファイルがあれば 6）。
			"""
		satisfies: ["R-01", "F-05"]
	}
}

compatibility: "`sem-refactor.cli/v1`、`sem-refactor.changeplan/v1`、`sem-refactor.backend/v1` の3つの版を付ける。形を壊す変更は版を上げる。"

risks: [
	"全文の `new_content` は大きなファイルでプランが大きくなる（外部に保存するので出力の量には影響しない）",
	"置き換え直前の照合（内容と境界）と書き込みの間の極めて短い競合は防げない（constraints に明記し、README に書く）",
	"`flock` は助言的なロックなので、sem-refactor 以外のプロセスの書き込みは止めない（その競合は F-01 の照合と constraints で扱う）",
	"改名の新しい名前の衝突の検査（`NAME_CONFLICT`）は宣言の場所のスコープだけを見る。内側のスコープで新しい名前が外側の別の名前を隠す変化は、各言語の検証（型検査とテスト、Skill の手順）で見つける",
]
