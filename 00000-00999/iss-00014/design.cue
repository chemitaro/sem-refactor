package spec

// 設計（Issue）。epic-00005 の design.cue の D-01（同梱）と D-02（インストーラー）を具体化する。
// 封筒と誤りの code は epic-00002 の R-01 と D-09 に従い、変えない。

goals: [
	"Skill の正本はリポジトリの `skills/semantic-refactoring/` の1か所にし、wheel とソースの木の両方で同じ内容を読む",
	"導入先の利用者の変更を黙って失わない。更新は全か無か（ディレクトリごとの入れ替え）",
	"インストーラーは対象のリポジトリに触れず、状態ディレクトリには `--force` の退避だけを書く",
]

current: "Skill の正本も `install-skill` もない。CLI は `apply`、`doctor`、3つのプレビューのサブコマンドを持つ。`errors.py` には `SKILL_CONFLICT`、`SKILL_TARGET_UNSAFE`（終了コード 3）がすでにある。"
target:  "`sem-refactor install-skill` が、同梱の Skill を `~/.agents/skills/semantic-refactoring/`（または `--target`）に、記録とハッシュで守りながら導入・更新する。"

design: {
	"D-01": {
		title: "Skill の正本（`skills/semantic-refactoring/`）"
		text: """
			ファイルは2つ（MVP）: `SKILL.md` と `scripts/sem-refactor`（Git のモード 100755）。

			`SKILL.md`（英語。エージェントが読む指示なので、ほかの Skill と同じく英語で書く）:
			- frontmatter: `name: semantic-refactoring`、`description`（Python・TypeScript のファイル移動、シンボルの移動、改名で、参照を意味の上で書き換えたいときに使う、という1〜2文）。
			- 節: When to use / when not（文字列だけの置換、対応外の言語、生成されたコード）、Setup（`scripts/sem-refactor doctor --root <repo>`）、
			  Workflow（1. プレビュー `move-file`・`move-symbol`・`rename-symbol` の例、2. 要約の確認: `ok`、件数、`warnings`、`warnings_truncated`、`diff_path` の diff を読む、
			  3. `apply --root <repo> --plan <plan_id>`、4. 対象の言語の検証（対象が持つものだけ）、5. `rg` で旧パス・旧名を探し、残りを直す）、
			  Reading results（終了コード 2・3・4・5・6 の意味と、主な code ごとの次の行動: `PLAN_STALE` はプレビューからやり直す、`PLAN_CONFLICT`・`DESTINATION_EXISTS` は先を変える、
			  `SYMBOL_AMBIGUOUS` は指定を絞る、`LANGUAGE_AMBIGUOUS` は `--language`、`BACKEND_START_FAILED` は `doctor`、`APPLY_FAILED_PARTIAL` は手で確かめて利用者に知らせる、警告 `LEFTOVER_REFERENCE`）、
			  Blind spots（handoff 4 の一覧）、Rules（プランの JSON や diff を手で編集しない、対象に依存を足さない、Git の index とコミットは sem-refactor が触らないので自分で扱う）。
			- コマンドの例のパスは `scripts/sem-refactor` からの相対で書き、機械固有の絶対パスを書かない。150 行以内。

			`scripts/sem-refactor`（POSIX `sh`、`#!/bin/sh`）:
			自分の実パスを `cd -P` と `pwd -P` で求め、`PATH` を `:` で分けて順に、空の要素を除き、`<dir>/sem-refactor` が実行できるファイルで、その実パスが自分と違う最初のものに `exec "$cand" "$@"` する。
			見つからなければ、標準エラーに `sem-refactor: command not found on PATH.` と導入の方法（`uv tool install git+https://github.com/chemitaro/sem-refactor`）を出し、`exit 127`。
			`command -v` は自分自身を返しうるので使わない。
			"""
		satisfies: ["R-01", "R-02"]
	}
	"D-02": {
		title: "同梱と読み込み（`src/sem_refactor/skill_installer.py` の `bundled_skill()`）"
		text: """
			`pyproject.toml` に `[tool.hatch.build.targets.wheel.force-include]` で `"skills/semantic-refactoring" = "sem_refactor/_skill/semantic-refactoring"` を足す（sdist はリポジトリの全体を含む既定のまま）。
			`bundled_skill() -> SkillBundle` は、`importlib.resources.files("sem_refactor") / "_skill" / "semantic-refactoring"` があればそこを、なければ（ソースの木の editable の導入）
			`Path(__file__).resolve().parents[2] / "skills" / "semantic-refactoring"` を読む。どちらもなければ `INTERNAL_ERROR`。
			`SkillBundle` は `version`（`sem_refactor.__version__`）と、ファイルの一覧 `files: Mapping[str, BundledFile]`（POSIX の相対パス → `data: bytes`、`executable: bool`）を持つ。
			一覧は再帰で集め、名前で並べる。`__pycache__`、`.DS_Store`、`.sem-refactor-skill.json` は含めない。`executable` は `scripts/` の下のファイル（MVP はラッパーだけ）。
			"""
		satisfies: ["R-03"]
	}
	"D-03": {
		title: "導入先の検査と分類（`plan_install`）"
		text: """
			`dest = <target>/semantic-refactoring`。`<target>` は `os.path.abspath` で絶対にし（途中のシンボリックリンクは許す）、`<target>` が存在してディレクトリでなければ `SKILL_TARGET_UNSAFE`（reason `target_not_directory`）。
			安全の検査（F-02。どれも `SKILL_TARGET_UNSAFE`、details に `path` と `reason`）:
			- `dest` がシンボリックリンク（`symlink`）、ディレクトリでない（`not_directory`）。
			- `dest` の中を `os.walk`（リンクをたどらない）で見て、シンボリックリンク（`symlink`）、通常のファイル・ディレクトリでないもの（`special_file`）がある。
			- `--dry-run` を含めて、`dest` があれば `dest` と `<target>` に、なければ `<target>`（または作る最も近い既存の祖先）に `os.access(W_OK | X_OK)` がない（`not_writable`）。
			記録 `dest/.sem-refactor-skill.json`: `{"version": str, "files": {相対パス: "sha256:<hex>"}}`。読めない・形が違う・`files` の鍵のどれかが正規化した相対の POSIX パスでない（空、絶対パス、`.` か `..` の要素、空の要素、`\\`、NUL、記録自身の名前）ときは、記録全体をなしとし、警告 `SKILL_RECORD_INVALID` を足す（dest の外を読み書きしないため）。
			分類（ファイルごと。`cur` は今の内容のハッシュ、`rec` は記録のハッシュ、`new` は同梱のハッシュ）:
			- 同梱にあるパス: 今なし → `created`。`cur == new` → `unchanged`（記録の有無によらない）。`rec` があり `cur == rec` → `updated`。それ以外（記録なし、または `cur != rec`）→ `conflicts`。
			- 記録にあり同梱にないパス: 今なし → 何もしない。`cur == rec` → `deleted`。違う → `conflicts`。
			- どちらにもないファイル（記録の外の利用者のファイル）→ `preserved`（入れ替えの後も残す）。
			- 形の衝突: 同梱のパスの先がディレクトリなら、そのディレクトリ（一覧では末尾に `/` を付けたパス）を、同梱のパスの途中の階層が通常のファイルなら、そのファイルを、`conflicts` に入れる（妨げるものそのものが衝突。その中身は `preserved` に入れない）。
			`changed` は、`created`・`updated`・`deleted`・`conflicts` のどれかがあるか、記録がない・`version` か `files` が新しい記録と違うとき true。
			"""
		satisfies: ["R-03", "F-01", "F-02"]
	}
	"D-04": {
		title: "入れ替え（`install_skill`、全か無か）"
		text: """
			`install_skill(target: str | None, *, dry_run: bool, force: bool, env: Mapping[str, str] | None = None, now: datetime | None = None) -> dict`。
			`target` が None なら、`variables = os.environ if env is None else env` の `variables.get("HOME")` が空でなければそれ、空なら `Path.home()` の下の `.agents/skills`（`state.resolve_state_dir` と同じ読み方）。
			1. `plan_install` で分類する。`force` なら、衝突や変更の有無と `dry_run` によらず、ここで状態ディレクトリと `dest` の入れ子を確かめる（手順4の `STATE_DIR_INSIDE_TARGET`）。`dry_run` なら書かずに結果を返す（`requires_force` = 衝突があるか）。
			2. 衝突があり `force` でなければ `SKILL_CONFLICT`（details: `target`（dest の絶対パス）、`conflicts`（相対パスの並び））、hint は `--force` で退避して上書きできること。
			3. `changed` が false なら何も書かずに返す（mtime も変えない）。
			4. `force` で衝突があれば、状態ディレクトリ（`state.resolve_state_dir(env)`）の `skill-backups/<YYYYMMDDTHHMMSSZ>-<8桁の16進>/semantic-refactoring/<相対パス>` に、衝突のファイル（形の衝突のディレクトリは木ごと）を写す（モードを保つ）。退避したものは新しい版に写さない。
			   入れ子の検査（手順1で行う）: 状態ディレクトリの実パスが `dest` の実パスの中、または `dest` が状態ディレクトリの中にあるときは、`--force` なら（`--dry-run`、衝突なし、変更なしでも）何も書かずに `STATE_DIR_INSIDE_TARGET`（3）で止まる（入れ替えで退避が消えるのを防ぐ）。
			   状態ディレクトリと退避のディレクトリを作れない・書けないときは `STATE_DIR_UNWRITABLE` で、導入先に何も書かない。
			5. `<target>` を `mkdir(parents=True, exist_ok=True)` で作る。`tempfile.mkdtemp(prefix=".semantic-refactoring.tmp-", dir=<target>)` に、同梱の全ファイル（ラッパーは 0o755、ほかは 0o644）、
			   `preserved` のファイルとディレクトリの写し（`shutil.copy2`。退避した衝突のファイルは写さない）、新しい記録を書く。一時ディレクトリのモードは 0o755。
			6. `dest` があれば `os.rename(dest, <target>/.semantic-refactoring.old-<乱数>)`、続けて `os.rename(tmp, dest)`。
			   5〜6 のどこかで例外（`BaseException` を含む）が起きたら、一時ディレクトリを消し、古いほうを `dest` の名前に戻してから、誤りを上げる。
			   `OSError` は `SKILL_TARGET_UNSAFE`（reason `write_failed`、details に `errno`）にし、ほかの例外はそのまま上げる（CLI が `INTERNAL_ERROR` にする）。
			7. 古いほうを `shutil.rmtree` で消す。失敗しても成功とし、残った場所を `warnings` の `SKILL_OLD_COPY_LEFT`（`path`）に入れる。
			結果（封筒の `result`）: `{"target": dest の絶対パス, "version": 同梱の版, "previous_version": 記録の版か null, "dry_run": bool, "changed": bool, "requires_force": bool,
			"files": {"created": [...], "updated": [...], "unchanged": [...], "deleted": [...], "conflicts": [...], "preserved": [...]}, "backup_dir": 退避先か null, "warnings": [{"code", "message", "path"?}]}`。
			各一覧は相対パスの名前の順。`requires_force` は dry-run 以外では、衝突を `--force` で越えたときだけ true。
			テストのために、5〜6 の書き込みの部品（`_write_tree`、`os.rename` の呼び出し）を monkeypatch で失敗させられる単位に分ける。
			"""
		satisfies: ["R-03", "F-01", "F-03"]
	}
	"D-05": {
		title: "CLI の `install-skill`（`src/sem_refactor/cli.py`）"
		text: """
			サブコマンド `install-skill`: `--target <dir>`（任意）、`--dry-run`、`--force`、`--json`（受け付けるだけ）。`--root` は取らない。`allow_abbrev=False`。
			`main()` の `command` の判定の一覧に `install-skill` を足し、`install_skill(...)` の結果を封筒の `result` に入れる。誤りの扱い（`SemRefactorError`、`INTERNAL_ERROR`）は既存のまま。
			ほかのサブコマンドの引数と振る舞いは変えない（並行の Issue との衝突を小さくするため、変更は分岐と parser の追加だけにする）。
			"""
		satisfies: ["R-04"]
	}
	"D-06": {
		title: "README の開発の節"
		text: "開発の節に、Skill の正本が `skills/semantic-refactoring/` にあること、`uv run sem-refactor install-skill --target <一時ディレクトリ> --dry-run` での試し方、テストが `HOME` と `SEM_REFACTOR_STATE_DIR` を一時ディレクトリに向けることを、3〜5行で足す。導入と最初の例の節は iss-00015 が書く。"
		satisfies: ["R-03"]
	}
}

compatibility: "新しいサブコマンドとファイルを足すだけで、既存のコマンドと封筒は変えない。記録 `.sem-refactor-skill.json` の鍵は `version` と `files` だけにし、後の版も同じ形で読み書きする（形が変わると、前の版の導入先が衝突として扱われるため）。"

risks: [
	"一時ディレクトリと古いほうの改名の間に、別のプロセスが導入先を作ると、2つ目の改名が失敗する。そのときは F-03 の戻しで前の状態に戻り、誤りを返す",
	"`os.access` の検査は、実際の書き込みの成否を保証しない。書き込みの失敗は D-04 の戻しで扱う",
	"editable の導入でリポジトリの外へ `sem_refactor` だけを写すと、ソースの木の読み込みが失敗する。そのときは `INTERNAL_ERROR` で、導入先に書かない",
]
