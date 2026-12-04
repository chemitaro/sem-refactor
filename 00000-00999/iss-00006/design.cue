package spec

// 設計（Issue）。契約の正本は epic-00002 の design.cue（D-02 ChangePlan、D-04 境界、D-05 状態ディレクトリ、D-06 適用、D-09 誤りの表）。
// ここには、それを Python のモジュールに割り付けた構成と、契約が書いていない細部の決め（意味を変えない解釈）だけを書く。

goals: [
	"安全の判断（形、衝突、境界、ハッシュ、排他、戻し）を、統合核の小さなモジュールに1か所ずつ置く",
	"テストが ChangePlan を直接作り、`save_plan` で保存し、CLI の `apply` を子プロセスか `main(argv)` で呼んで、全経路を確かめられる",
	"iss-00007 がバックエンド呼び出しを足すとき、`save_plan` と誤りの部品をそのまま使える",
]

current: "コードはない。`.gitignore` と README、LICENSE、SpecDock の設置だけがある。"

target: """
	```text
	pyproject.toml               hatchling、requires-python >=3.11、dependencies = []、[project.scripts] sem-refactor、[dependency-groups] dev、ruff・pyright・pytest の設定
	uv.lock
	.github/workflows/ci.yml     ubuntu-latest・macos-latest × Python 3.11・3.14
	src/sem_refactor/
	  __init__.py                __version__
	  __main__.py                python -m sem_refactor
	  errors.py                  D-09 の表と SemRefactorError
	  cli.py                     argparse、封筒、main(argv) -> int
	  changeplan.py              ChangePlan の形の検証と型（dataclass）、前パス・後パス、条件1と2
	  fsrules.py                 大文字・小文字の区別の判定、名前の畳み、「存在」の規則、SHA-256
	  boundary.py                D-04 の境界の検証、Git の最上位の取得
	  state.py                   状態ディレクトリの決定と F-06、plan_id、plan.json の読み書き、save_plan
	  apply.py                   D-06 の適用、ロック、退避、書き込みの日誌と戻し
	tests/                       pytest（conftest.py が SEM_REFACTOR_STATE_DIR を tmp_path に向ける）
	```
	"""

design: {
	"D-01": {
		title: "誤りの表と CLI の封筒（errors.py、cli.py）"
		text: """
			- `errors.py`: `ERROR_EXIT_CODES: Mapping[str, int]` に epic D-09 の全行（`INTERNAL_ERROR`=1 を含む）を持つ。バックエンドと統合核の両方に出る `BACKEND_RACE` は1つのキー（4）。
			  `SemRefactorError(code, message, *, hint=None, details=None)` は表にない code を受け付けない（`ValueError`）。`exit_code` は表から引く。
			- `cli.py`: `main(argv: Sequence[str] | None = None) -> int`。argparse の `ArgumentParser` の `error()` を上書きして `INVALID_ARGUMENT` を投げる（argparse が標準エラーに使い方を書いて `SystemExit(2)` するのを止める）。
			  サブコマンドがないときも `INVALID_ARGUMENT`。`-h`／`--help` は argparse のまま人向けの説明を標準出力に出し、終了コード0（封筒の対象外。エージェントが JSON を読むのはコマンドの結果だけ）。
			- 封筒は `{"schema": "sem-refactor.cli/v1", "command", "ok", "result", "error"}` の5つのキーだけ。`error` は `{"code", "message", "hint", "details"}`（`hint` は文字列か null、`details` はオブジェクト。なければ `{}`）。
			  `json.dumps(..., ensure_ascii=False, sort_keys=False)` を1行で標準出力に書き、末尾に改行を1つ。`command` は解釈できたサブコマンド名、できなければ null。
			- `SemRefactorError` 以外の例外（`KeyboardInterrupt` を含む `BaseException` のうち `SystemExit` 以外）は `INTERNAL_ERROR`（終了コード1、`details.exception` に例外の型名）の封筒にし、traceback は標準エラーに書く。
			- `apply` の引数: `--root`（必須）、`--plan`（必須）、`--json`（受け付けるだけ）。ほかのサブコマンドは iss-00007 が足す。
			- エントリーポイント `sem-refactor = "sem_refactor.cli:entrypoint"`（`entrypoint()` は `sys.exit(main())`）。
			"""
		satisfies: ["R-01"]
	}
	"D-02": {
		title: "開発基盤と CI"
		text: """
			- ビルドは hatchling（`[tool.hatch.build.targets.wheel] packages = ["src/sem_refactor"]`）。`[project] dependencies = []`、`requires-python = ">=3.11"`。
			- `[dependency-groups] dev = ["ruff", "pyright", "pytest"]`（下限の版を付ける）。`uv.lock` をコミットする。
			- ruff: `target-version = "py311"`、`line-length = 100`、`select` に少なくとも `E`、`F`、`W`、`I`、`B`、`UP`、`SIM`。pyright: `typeCheckingMode = "strict"`、`pythonVersion = "3.11"`、`include = ["src", "tests"]`。pytest: `testpaths = ["tests"]`、`-ra`、`--strict-markers`。
			- `.github/workflows/ci.yml`: `pull_request` と `main` への `push`。`strategy.matrix`: `os: [ubuntu-latest, macos-latest]`、`python: ["3.11", "3.14"]`、`fail-fast: false`。
			  手順: checkout（`fetch-depth: 0`）、`astral-sh/setup-uv`（Python の版を渡す）、`uv sync --locked`、`uv run ruff check`、`uv run ruff format --check`、`uv run pyright`、`uv run pytest`、空白の検査。
			  空白の検査は変更の範囲だけを見る: pull request では `git diff --check origin/<base_ref>...HEAD`、main への push では `git diff --check <before> <after>`（`before` が全0のときは飛ばす）。
			  リポジトリ全体は見ない（SpecDock の配布物 `spec-dock/design-system/ds.js` に行末の空白があり、このリポジトリでは変えないため）。
			  アクションは、実際に存在するメジャーの版のタグで固定する（実装の時点で `gh api` などで確かめる）。`permissions: contents: read`。
			- README の「開発」の節: `uv sync`、上の5つのコマンド、テストは `SEM_REFACTOR_STATE_DIR` を一時ディレクトリに向けること、置き換え直前の照合（内容と境界）の後の極めて短い間の、同じファイルの書き込みと途中のディレクトリの置き換えの競合は保証の対象外であること、ロックは助言的であること。
			"""
		satisfies: ["R-02"]
	}
	"D-03": {
		title: "ChangePlan の形と条件（changeplan.py）"
		text: """
			`parse_change_plan(obj: object) -> ChangePlan` が epic D-02 の形を確かめ、凍結した dataclass にする。違反は `BACKEND_PROTOCOL_ERROR`（`details.field` に場所）。

			形:
			- 最上位のキーは `edits`、`moves`、`creates`、`deletes`、`base_hashes`、`warnings`、`conflicts`（必須）と `leftover_patterns`（文字列のリスト。なければ空）、`engine`（`{name: str, version: str}`。なければ null）だけ。知らないキーは誤り。
			- `edits[]` は `{path: str, new_content: str}`、`moves[]` は `{from: str, to: str}`、`creates[]` は `{path: str, content: str}`、`deletes[]` は `{path: str}`。各要素のキーはちょうどそれだけ。
			- `base_hashes` は `{str: "sha256:" + 64桁の小文字の16進}`。`warnings[]` は `{code: str, message: str}` に任意の `path: str`、`line: int`（1以上）。`conflicts` は オブジェクトのリスト。
			- 文字列の内容は UTF-8 に符号化できること（孤立したサロゲートは誤り）。

			前パス（`edits[].path`、`moves[].from`、`deletes[].path`）と後パス（`moves[].to`、`creates[].path`、移動も削除もされない前パス）は epic D-02 のとおり。

			条件（epic D-02。保存の前と `apply` で確かめる）:
			条件は1から順に確かめ、最初に違反した条件の code を返す。
			1. （`BACKEND_PROTOCOL_ERROR`）字句の重複と前パスの組み合わせ:
			   (a) 各リストの中で、同じパスの文字列は1回（例 `creates` に同じ `x.py` が2つ）。
			   (b) 同じ前パスの文字列は `edits` と、`moves.from` か `deletes` の高々1つずつに現れてよい（編集して削除、移動して削除は誤り）。
			   (c) 文字列の違う2つの前パスが、D-04 の「正規の鍵」で同じ（対象の中のシンボリックリンクを経由した別名 `alias/a.py` と `actual/a.py` で同じファイルを指す）のは誤り。
			   (d) `base_hashes` のキーの集合は、前パスの文字列の集合と等しい。
			2. （`PLAN_CONFLICT`、`duplicate_destination`）後パスは、正規の鍵で互いに異なる（文字列の違う別名 `actual/new.py` と `alias/new.py`、リストをまたいだ同じ先 `moves.to` と `creates.path` を含む。同じリストの中の同じ文字列は、先に (a) が拒否する）。さらに、ある後パスが、別の後パスの途中のディレクトリと（畳んだ名前で）一致しない（ファイルとディレクトリの衝突。epic の条件2の意味の具体化）。
			   例外: 同じファイルの大文字・小文字だけの改名（`moves[].from` と `to` が畳んだ名前で等しい）は、その移動元を後パスに数えないので衝突しない。
			3. （`PLAN_CONFLICT`）新しく生じる後パス（`moves[].to`、`creates[].path`）が、移動も削除もされない前パスと正規の鍵で一致せず、ファイルシステム上で「存在」しない（D-04 の規則）。
			4. （`PLAN_CONFLICT`）`conflicts` が空。
			`PLAN_CONFLICT` の `details.conflicts` は `[{path, reason}]` の形にそろえる（`path` は文字列か null、`reason` は `duplicate_destination`、`destination_is_directory_of_other`、`destination_exists`、`request_destination_exists`、`case_only_directory_rename`、`backend_conflict`）。
			条件4では、バックエンドの `conflicts` の各要素を `{path: <要素の path が文字列ならそれ、でなければ null>, reason: "backend_conflict", backend: <要素そのまま>}` にして入れる。
			条件3は、移動の入れ替え（`a→b` と `b→a`）や連鎖（`a→b` と `b→c`）も、先が存在するので拒否する（fail-closed。epic の規則の帰結）。
			"""
		satisfies: ["R-04", "F-03"]
	}
	"D-04": {
		title: "ファイルシステムの規則と境界（fsrules.py、boundary.py）"
		text: """
			大文字・小文字の区別（fsrules.py）:
			- `is_case_insensitive(directory)`: その実パスの成分を末尾から見て、大文字・小文字を持つ最初の成分について、大文字・小文字を入れ替えた道筋を `os.lstat` し、同じ inode（`os.path.samestat`）なら区別しない、存在しなければ区別する。判定できる成分がなければ、区別しないとみなす（衝突を多めに拒否する側に倒す）。対象には何も書かない。
			- 名前の畳み: 区別しないファイルシステムでは `unicodedata.normalize("NFC", s).casefold()`、区別するファイルシステムでは `s` のまま。
			- `sha256_of_file(root, rel) -> str | None`: `O_NOFOLLOW` で開き、普通のファイルでなければ（なし、ディレクトリ、リンク）None、あれば `sha256:<hex>`。

			「存在」の規則（epic D-02。`destination_exists(root, rel, *, move_source=None) -> bool`）:
			- 先のパスが `os.lstat` で何か（ファイル、ディレクトリ、リンク）を指せば存在する。ただし `move_source` があり、それと `os.path.samestat` で同じなら、大文字・小文字だけの改名として存在しない。
			- 途中のディレクトリの位置に、ディレクトリでないもの（ファイル、シンボリックリンクを解決してもディレクトリでないもの）があれば存在する。途中が普通にディレクトリであること、まだないことは、存在に当たらない（epic D-02 の「存在」の規則のとおり。既存の親ディレクトリへの移動は妨げない）。
			- 大文字・小文字の畳みは、ファイルシステム自身の名前の解決に任せる（区別しないファイルシステムでは `lstat` が畳んだ名前で見つける）。
			- ディレクトリの名前の大文字・小文字だけの変更は MVP で扱わない（ファイルごとの移動ではディレクトリの名前が変わらず、黙って違う結果になるため）。
			  次の2つだけを、条件3の衝突（`reason: case_only_directory_rename`）にする（区別しないファイルシステムのとき）:
			  (i) `moves[]` の各移動で、`from` と `to` のディレクトリの部分（`posixpath.dirname`）が、畳んだ名前として等しく、文字列として違うもの。
			  (ii) move-file の `request.args` で、`args.from` がファイルシステム上のディレクトリ（`os.lstat` で `S_ISDIR`）であり、`args.from` と `args.to` が畳んだ名前として等しく、文字列として違うもの。
			  `args.from` がファイルなら (ii) に当たらない（ファイルの大文字・小文字だけの改名 `foo.py` → `Foo.py` は、D-05 手順3の `move_source` の規則で通す）。
			  既存のディレクトリを大文字・小文字の違う名前で指す、ほかの移動・作成（例 `pkg/` があるときの `PKG/b.py`）は拒否しない（epic D-02 の規則どおり、既存の親ディレクトリへの移動は妨げない。ファイルは既存の `pkg/` に入る）。
			- 正規の鍵 `canonical_key(root_real, rel)`: 親ディレクトリのうち存在する最も深いものの実パス（`os.path.realpath`）に、まだない残りの成分を足し、`root_real` からの相対の POSIX 表記にして畳んだもの。境界（下の3、4）と同じ解決の結果を使う。
			- 部品は標準ライブラリだけを使い、言語のバックエンドからも import してよい（epic D-03 の許す「小さな部品」）。

			境界（boundary.py。`check_paths(root_real, git_top, paths, *, pre_paths)`）。すべての前パスと後パス、と move-file の `request.args.from`・`request.args.to`（D-05）について:
			1. 字句（`PATH_OUTSIDE_ROOT`、`details.reason`）: 空でない `str`、`/` で始まらない（`absolute`）、成分に `..` がない（`parent_reference`）、`.`・空の成分（`//`、末尾の `/`）・`\\`・NUL がない（`not_normalized`）、
			   どの成分も、畳んだ名前で `.git` でない（`git_directory`。大文字・小文字は常に区別せずに比べる）。
			2. リンク（`PATH_IS_SYMLINK`）: 前パスそのものが `os.lstat` でシンボリックリンク。後パスにシンボリックリンクがあるときは「存在」に当たるので、D-03 の条件3が拒否する。
			3. 実パス（`PATH_OUTSIDE_ROOT`、`outside_root`）: 親ディレクトリのうち存在する最も深いものの `os.path.realpath` が `root_real` の中（`os.path.commonpath` で比べる）。`git_top` があれば、その中でもあること（`outside_worktree`）。
			4. 解決後の `.git`（`PATH_OUTSIDE_ROOT`、`git_directory`）: 3の実パスに、まだない残りの成分を足した道筋の、`root_real` からの相対の成分のどれかが、畳んだ名前で `.git` なら拒否する。対象の中のシンボリックリンク（例 `alias` → `.git`）を経由した `.git` の下への読み書きを止める。
			`root_real` は `os.path.realpath(--root)`。`--root` が存在しない、ディレクトリでないときは `INVALID_ARGUMENT`。
			`git_top`（Git の worktree の最上位）は、Git のコマンドの有無に依らずに決める: (a) `root_real` から上へたどり、`.git`（ディレクトリかファイル）を持つ最初のディレクトリの実パス。
			(b) `git -C <root_real> rev-parse --show-toplevel`（環境変数 `GIT_DIR`・`GIT_WORK_TREE` を外して呼ぶ）が成功すれば、その実パス。Git がない、失敗する（所有者の検査で拒まれるなどを含む）ときは使わない。
			(a) と (b) で見つかったものをすべて `git_tops` とし、境界（3）と状態ディレクトリ（D-05）は、そのすべてについて確かめる（どちらも見つからなければ空）。以下 `git_top` と書くところは `git_tops` の各要素を指す。
			最初に見つけた違反で止まり、`details.path` にそのパスを入れる。保存（D-05）と `apply`（D-06）の両方が同じ関数を呼ぶ。
			"""
		satisfies: ["F-02", "F-03"]
	}
	"D-05": {
		title: "状態ディレクトリと保存（state.py）"
		text: """
			状態ディレクトリ `resolve_state_dir(env) -> Path`:
			- `SEM_REFACTOR_STATE_DIR`（空でなければ。相対なら作業ディレクトリからの絶対パスにする）→ `XDG_STATE_HOME`（絶対パスのときだけ）+ `/sem-refactor` → `~/.local/state/sem-refactor`。
			- `check_state_dir(state_dir, root_real, git_top)`: 状態ディレクトリの実パス（まだなければ、存在する最も深い祖先の実パスに残りを足したもの）が、`root_real` の中か、`git_top` の中なら `STATE_DIR_INSIDE_TARGET`。状態ディレクトリを作る前に呼ぶ。
			- 作るときは `mkdir(parents=True, mode=0o700)`。作れない・書けない（`OSError`）は `STATE_DIR_UNWRITABLE`（`details.path`、`details.errno`）。
			- 配置: `plans/<plan_id>/plan.json`、`plans/<plan_id>/backup/<attempt>/`（D-06）。ロックは状態ディレクトリに置かない（D-06）。
			- 状態ディレクトリの下のディレクトリ（`plans/`、`plans/<plan_id>/`、`backup/<attempt>/` とその下）を作る・ファイルを書く直前にも、その場所について同じ検査（存在する最も深い祖先の実パスに残りを足した道筋が、`root_real` と `git_tops` の外）を行う。
			  状態ディレクトリの中のシンボリックリンク（例 `plans` → 対象の中）や、`--root` が状態ディレクトリの下にある配置（例 `--root` が `<state>/plans`）でも、対象の中に何も作らずに `STATE_DIR_INSIDE_TARGET` で止まる。

			`save_plan(*, root, plan, language, operation, request, env=None, now=None) -> SavedPlan(plan_id, path)`:
			1. `root_real`、`git_top`、状態ディレクトリの検査（F-06）。
			2. `language` は `python`／`typescript`、`operation` は `move-file`／`move-symbol`／`rename-symbol`。`parse_change_plan`（D-03 の形）。
			   `request` は、統合核がバックエンドに送った要求（epic D-03 の `sem-refactor.backend/v1` の要求の JSON）そのもので、少なくとも `operation`（`operation` の引数と等しい）と `args`（オブジェクト）を持つ。
			   `operation` が `move-file` なら `args.from` と `args.to` が文字列であること。epic D-05・D-06 の「`request.to`」は、この `request.args.to` を指す（epic D-03 の要求の `args: {from, to}` に合わせた、意味を変えない解釈）。違反は `BACKEND_PROTOCOL_ERROR`。
			3. 条件1（D-03）、境界（D-04。move-file の `args.from`・`args.to` を含む）、`base_hashes` の再計算（違えば `BACKEND_RACE`、`details.paths`）、条件2〜4（D-03）、
			   move-file の先の検査: `args.to` が「存在」しないこと（`destination_exists(root, args.to, move_source=args.from)`。ファイルの大文字・小文字だけの改名は、移動元と同じなので存在しない）。存在すれば `PLAN_CONFLICT`（`reason: request_destination_exists`）。
			4. `plan_id` = UTC の `YYYYMMDDTHHMMSSZ` + `-` + `secrets.token_hex(4)`。`plans/<plan_id>` を `mkdir(exist_ok=False)` で作り、ぶつかれば乱数を引き直す。
			5. `plan.json` を、同じディレクトリの一時ファイルに書いて `os.replace`。中身は D-03 の各項目（正規化した形）に、`schema: "sem-refactor.changeplan/v1"`、`plan_id`、`created_at`（UTC の ISO 8601、`Z`）、`root`（`root_real`）、`language`、`operation`、`request`、`status: "ready"`、
			   `summary: {files_changed: len(edits), files_moved: len(moves), files_created: len(creates), files_deleted: len(deletes)}` を足す（iss-00007 が要約の残りを足す）。
			6. 対象には何も書かない（一時ファイルも状態ディレクトリの中）。

			`load_plan(state_dir, plan_id)`: `plan_id` が `^[0-9]{8}T[0-9]{6}Z-[0-9a-f]{8}$` でなければ `INVALID_ARGUMENT`、`plan.json` がなければ `PLAN_NOT_FOUND`。
			JSON として読めない、`schema` が違う、足した項目の形が違う、D-03 の形の誤りは `BACKEND_PROTOCOL_ERROR`（保存したものが壊れている。epic D-02 の「apply でも確かめ直す」の帰結）。
			`mark_applied`: `status: "applied"` と `applied_at` を、一時ファイルと `os.replace` で書く。
			"""
		satisfies: ["R-04", "F-06"]
	}
	"D-06": {
		title: "適用（apply.py）"
		text: """
			`apply_plan(*, root, plan_id, env=None, ops=None) -> ApplyResult`。CLI の `apply` はこれを呼んで `result` を出す。`ops` は書き込みの操作（下）を差し替えるテストの接続点。

			前検証（失敗したら対象に何も書かない）:
			1. `root_real`、`git_top`、状態ディレクトリの検査（F-06）と作成。
			2. `os.open(root_real, O_RDONLY | O_DIRECTORY)` で開いた記述子に `fcntl.flock(LOCK_EX | LOCK_NB)`（epic D-06 手順1）。取れなければ `APPLY_LOCKED`。状態ディレクトリの場所に依らず、同じ `--root` への適用どうしが排他になり、対象の中にファイルを作らない。ロックは関数の終わり（成功・失敗とも）に記述子を閉じて外す。
			3. `load_plan`（D-05）。`status` が `applied` なら `PLAN_ALREADY_APPLIED`。`root` が `root_real` と違えば `INVALID_ARGUMENT`（`details.plan_root`、`details.root`）。
			4. 条件1、境界（D-04）、`base_hashes` と今のファイルの一致（違うファイルをすべて集めて `PLAN_STALE`、`details.paths`）、条件2〜4（`PLAN_CONFLICT`）、move-file の先の検査（D-05 の手順3と同じ。`request` の形の誤りは `BACKEND_PROTOCOL_ERROR`）。
			5. 退避: `plans/<plan_id>/backup/<UTC の時刻>-<乱数>/files/<前パス>` に、前パスの今のバイト列を書き（ハッシュが `base_hashes` と同じことを確かめる）、`manifest.json` にパスとモード（`st_mode & 0o7777`）を書く。退避に失敗したら `STATE_DIR_UNWRITABLE` で、対象に何も書かない。

			対象への書き込みの固定（F-02）: 対象のファイルとディレクトリへの操作は、すべて「親の記述子」に対して `dir_fd` で行い、道筋の文字列では行わない。
			- 親の記述子を開く `open_parent(rel)`: (1) 親ディレクトリの実パスを D-04 の3・4のとおりに求めて確かめる（`root_real`・`git_tops` の中、`.git` なし）。
			  (2) 前検証の手順2で開いた `--root` の記述子から、その実パスの `root_real` からの相対の各成分を `os.open(成分, O_RDONLY | O_DIRECTORY | O_NOFOLLOW, dir_fd=…)` で1段ずつ開く。
			  実パスの成分なので正しくはリンクを含まず、途中がリンクに置き換えられていれば開けない（`ELOOP`・`ENOTDIR`）ので `PATH_OUTSIDE_ROOT`（`reason: changed_during_apply`）にする。
			- まだない親ディレクトリは、開けた最も深い記述子から `os.mkdir(名前, dir_fd=…)` で1段ずつ作り（日誌: `created_dir`）、作ったものを同じく `O_NOFOLLOW` で開く。
			- ファイルの作成・読み取り・置き換え・改名・削除は、葉の名前と親の記述子で行う（`os.open(…, dir_fd=)`、`os.replace(…, src_dir_fd=, dst_dir_fd=)`、`os.rename`、`os.unlink(…, dir_fd=)`、`os.rmdir(…, dir_fd=)`）。葉は常に `O_NOFOLLOW` で開く。
			これにより、確かめた後に途中のディレクトリが置き換えられても、対象の外へは書かない。一時ファイルの作成や親の作成も、この記述子の下でだけ行う（境界の確認より前に対象の外へ何かを作ることはない）。

			書き込み（並びは決まった順: 編集だけ（パスの順）→ 移動（`from` の順）→ 作成（パスの順）→ 削除（パスの順）→ 空になったディレクトリ → `applied` の記録）。各操作は日誌（journal）に、戻すための記録を足してから次へ進む:
			- 照合: 前パスを置き換える・改名する・消す操作のそれぞれの直前に、親の記述子から葉を `O_NOFOLLOW` で開いて読んだハッシュを `base_hashes` と比べる（違えば `PLAN_STALE`。葉がリンクなら `PATH_IS_SYMLINK`）。
			  親の記述子は、ファイルごとに `open_parent` で開き直す（そのとき境界を確かめ直す。epic D-06 手順5、F-02）。違えば、その code を起こして戻しへ。
			- 編集だけ: 親の記述子の下に `.<名前>.sem-refactor-<乱数>.tmp` を `O_CREAT | O_EXCL | O_WRONLY | O_NOFOLLOW` で作り（日誌: `temp_file(tmp)`。戻しでは、残っていれば消す。なければ戻せたとみなす）、新しい内容を書いて `fsync`、元のモードを `os.fchmod`、照合、`os.replace`（日誌: `replaced(path, written_hash)`）。
			- 日誌の時機（作るファイル）: 先を排他的に作ったら、書く前に日誌へ `created_file(path, written_hash, state: "creating")` を足し、内容を書き `fsync` とモードの付け直しを終えたら `state: "written"` にする。
			  戻しは、`creating` のものは内容を問わず消し（sem-refactor が作った途中のファイル）、`written` のものは今のハッシュが `written_hash` と同じときだけ消す。
			- 移動: 先の親の記述子を（なければ作って）開き、照合し、先を `O_CREAT | O_EXCL | O_WRONLY | O_NOFOLLOW` で作り（日誌: `created_file(to, written_hash, creating)`）、内容（編集があれば `new_content`、なければ元のバイト列）を書いて `fsync`、元のモードを `os.fchmod` で付け直し（umask で削られた実行ビットなどを戻す。ここで日誌を `written` にする）、
			  元を消す直前にもう一度照合して（違えば戻しへ。先は `created_file` の戻しで消える）、元を `unlink`（日誌: `unlinked(from)`）。先がすでにある（`FileExistsError`）なら `PLAN_CONFLICT`。
			  大文字・小文字だけの改名（`from` と `to` が畳んだ名前で等しい）は、照合の後、元を同じ親の記述子の下の一時名へ改名（日誌: `renamed(from, tmp)`）してから、先を同じく排他的に作り（日誌: `created_file(to, written_hash, creating)`）、書いてモードを付け直し（日誌を `written` に）、一時名を `unlink` する（日誌: `removed_tmp(tmp, from)`）。
			- 作成: 親を同じく開き（なければ作り）、先を排他的に作り（日誌: `created_file(path, written_hash, creating)`）、内容を書いて `fsync` する（日誌を `written` に。モードは `0o666` と umask で、元がないので付け直さない）。`FileExistsError` は `PLAN_CONFLICT`。
			- 削除: 照合してから `unlink`。日誌: `unlinked`。
			- 空になったディレクトリ: 移動元と削除のパスの親ディレクトリを深い順に見て、`--root` 自身より下で、シンボリックリンクでなく、空なら、その親の記述子から `rmdir`（日誌: `removed_dir`）し、その親も同じく見る。空でなければそこで止める。
			- 記録: `mark_applied`（D-05）。失敗したら、それも書き込みの失敗として戻す。
			- Git の index は触らない。対象の中に作る一時ファイルは、成功・失敗とも消す。

			戻し（書き込みの途中で例外、`KeyboardInterrupt` を含む）: 日誌を逆順にたどる。戻しの操作も、上と同じく `open_parent` で境界を確かめ直した親の記述子の下でだけ行い、開けなければ（境界の違反、途中の置き換え）そのパスを戻さずに「戻せない」に入れる。
			sem-refactor が書いた後に外から変えられたものは戻しで消さない（F-01 の保護）: `replaced` と `written` の `created_file` は、今の内容のハッシュが日誌の `written_hash` と同じときだけ戻し（`creating` の `created_file` は無条件に消す）、違えば触らずに「戻せない」（`reason: modified_after_write`）に入れる。
			`replaced` は退避の内容とモードで、同じ一時ファイルと `os.replace` の手順で戻す。`created_file` は `unlink`。`created_dir` は空なら `rmdir`（空でなければ「戻せない」）。`unlinked` は退避から `O_EXCL` で作り直してモードを戻す（先にあれば「戻せない」）。
			`removed_tmp(tmp, from)` は `from` の退避から一時名 `tmp` を `O_EXCL` で作り直してモードを戻す（続く `renamed` の戻しが一時名を元の名前へ戻す）。`renamed` は一時名を元の名前へ改名する（元の名前が先にあれば「戻せない」）。`removed_dir` は `mkdir`。
			1つの戻しが失敗しても続け、戻せなかったパスと理由を集める。全部戻せたら、原因が `PLAN_STALE`・`PLAN_CONFLICT`・`PATH_OUTSIDE_ROOT`・`PATH_IS_SYMLINK` ならその code（終了コード3）、ほかは `APPLY_FAILED_ROLLED_BACK`（5、`details.cause` に原因の code か例外の型名と message、`details.backup_dir`）。
			戻せないものがあれば `APPLY_FAILED_PARTIAL`（6、`details.unrestored: [{path, reason}]`、`details.backup_dir`、`details.cause`）。どちらも `status` は `ready` のまま。

			書き込みの操作 `FileOps`: `open_parent`、`open_exclusive`、`write_all`、`fsync`、`fchmod`、`replace`、`rename`、`unlink`、`mkdir`、`rmdir`、`hash_file` を持つ小さな class（すべて親の記述子と葉の名前を受け取る）。テストは、書いた後に外からファイルを書き換える、N 回目の呼び出しで `OSError` を起こす、照合の直前にファイルを書き換える、照合の直前に途中のディレクトリを外を指すシンボリックリンクに置き換える、戻しの操作も失敗させる、を差し替えで行う。

			`result`: `{plan_id, status: "applied", edited: [path], moved: [{from, to}], created: [path], deleted: [path], directories_created: [path], directories_removed: [path]}`（パスは `--root` からの相対、並びは書いた順）。
			"""
		satisfies: ["R-03", "F-01", "F-02", "F-03", "F-04", "F-06", "F-07"]
	}
}

compatibility: """
	新しいリポジトリなので既存の利用者はいない。封筒（`sem-refactor.cli/v1`）と plan.json（`sem-refactor.changeplan/v1`）の版は epic D-02、D-09 のとおり。
	iss-00007 は `save_plan` の引数を変えずに使い、`plan.json` の `summary` に項目を足す（足すのは互換）。
	"""

risks: [
	"大文字・小文字の区別の判定は、成分の大文字・小文字を入れ替えた道筋の有無で行うので、同じディレクトリに大文字・小文字だけ違う名前が別に並ぶ区別するファイルシステムでは、区別すると正しく判定する（inode が違う）。判定できないときは区別しない側に倒し、衝突を多めに拒否する",
	"macOS の CI のランナーのファイルシステムは大文字・小文字を区別しない前提で、大文字・小文字だけの改名のテストが走る。区別するなら、そのテストは飛ぶ（R-03 の受け入れの条件のとおり）",
	"置き換え直前の照合（内容）と置き換えの間の、同じファイルへの外からの書き込みの競合は防げない（README に書く）。途中のディレクトリの置き換えは、親の記述子に固定するので対象の外へは書かない。`flock` は助言的で、sem-refactor 以外のプロセスは止めない",
]
