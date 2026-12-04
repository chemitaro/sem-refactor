package spec

// 要件（Issue）。epic-00005 の plan.cue の slices."iss-00014" から、epic の R-01、R-02、F-01〜F-03 を任された。
// 番号の対応: この Issue の R-01 = epic R-01（Skill の本文）、R-02 = epic R-01 のラッパー、R-03 = epic R-02（install-skill）と epic D-01（同梱）、
// R-04 = epic-00002 R-01 の封筒（新しいサブコマンド）。F-01〜F-03 = epic F-01〜F-03。

schema: "specdock/v1"

assurance: {
	level:  "standard"
	reason: "利用者の .agents/skills へ書き込むが、既存の変更を上書きせず止まり、再導入やファイル削除で戻せる"
}

purpose: """
	コーディングエージェントが、同梱の Agent Skill（`skills/semantic-refactoring/`）を読み、プレビュー → 要約の確認 → `apply` → 対象の言語の検証 → `rg` による旧パスの確認の順で、
	sem-refactor を安全に使える。利用者は `sem-refactor install-skill` で、その Skill を `.agents/skills/` に導入・更新でき、自分で変えたファイルは黙って上書きされない。
	"""

background: """
	統合核（iss-00006）とバックエンドの呼び出し・プレビュー・doctor（iss-00007）が main に入った。CLI のサブコマンドは `apply`、`doctor`、`move-file`、`move-symbol`、`rename-symbol`。
	Skill の正本と、それを利用者の `.agents/skills/` へ置く仕組みはまだない。言語のバックエンド（iss-00008、iss-00011）は並行して作られる。
	"""

includes: [
	"`skills/semantic-refactoring/SKILL.md`（frontmatter と手順）と `skills/semantic-refactoring/scripts/sem-refactor`（薄いラッパー）",
	"hatchling の `force-include` による wheel への同梱と、`importlib.resources` による読み込み（ソースの木からの実行でも同じ部品で読む）",
	"`src/sem_refactor/skill_installer.py` と CLI の `install-skill`（`--target`、`--dry-run`、`--force`、`--json`）",
	"README の開発の節の追記（Skill の正本と `install-skill` の試し方）",
]

excludes: [
	"`.claude/skills` へのリンクの自動作成（iss-00015 の文書で案内する）",
	"README の導入と最初の例の節、`docs/` の参照、外部インストールからの端から端の確認（iss-00015）",
	"Skill の導入先の削除（アンインストール）のコマンド",
	"PyPI への公開",
]

requirements: {
	"R-01": {
		title: "同梱の Skill が、エージェントに安全な手順を指示する"
		text: """
			`SKILL.md` は短く保ち（目安 150 行以内）、次を書く: いつ使うか（使わないとき）、最初の `doctor`、プレビュー（3つの操作）、要約の確認（`warnings`、`diff_path` の diff）、
			`apply --plan`、対象の言語の検証（Python: `ruff`、`pyright`、`pytest`。TypeScript: `tsc --noEmit`、`eslint`、`vitest`。対象が持つものだけ）、`rg` による旧パス・旧名の確認、
			拒否（`ok: false`）と警告の読み方、静的解析の死角（handoff 4）。コマンドは Skill の `scripts/sem-refactor` を通して呼ぶ。
			"""
		acceptance: [
			"`SKILL.md` の先頭に YAML の frontmatter があり、`name: semantic-refactoring` と、空でない `description`（いつ使うかを含む）を持つ",
			"本文に、プレビュー → 要約の確認 → `apply` → 対象の言語の検証 → `rg` の確認の順の手順があり、その順に現れる",
			"本文が挙げる誤りの code と警告の code は、どれも CLI が実際に返しうるもの（epic-00002 D-09 の表と、iss-00007 の警告の code）である",
			"本文に、handoff 4 の死角（Python: `importlib.import_module`、`mock.patch` の文字列、entry points など。TypeScript: 動的 `import()`、`vi.mock`/`jest.mock`、`import.meta.glob`、`package.json` の `exports`、ファイルによるルーティング。再エクスポートと複数の tsconfig）がある",
			"Skill のどのファイルにも、機械固有の絶対パス（`/Users/`、`/Volumes/`、`/home/` で始まるもの）と個人の環境の名前がない",
		]
	}
	"R-02": {
		title: "ラッパー `scripts/sem-refactor` が、PATH 上の `sem-refactor` に引数をそのまま渡す"
		acceptance: [
			"PATH 上の `sem-refactor` を、受けた引数（空白を含む引数、空の引数を含む）をそのまま渡して実行し、その終了コードと標準出力・標準エラーをそのまま返す",
			"PATH 上に `sem-refactor` がなければ、導入の方法（`uv tool install git+https://github.com/chemitaro/sem-refactor`）を標準エラーに出し、終了コード 127 で終わる",
			"ラッパー自身のディレクトリが PATH にあっても、ラッパー自身を呼ばない（自分を飛ばして次を探し、なければ 127）",
			"POSIX の `sh` で動き、macOS と Linux で同じに振る舞う",
		]
	}
	"R-03": {
		title: "`install-skill` が、同梱の Skill を `<target>/semantic-refactoring/` に導入・更新する"
		text: """
			既定の `<target>` は `~/.agents/skills`（`HOME` から決める）、`--target <dir>` で変えられる（例: ワークスペースの `.agents/skills`）。`<target>` がなければ作る。
			同梱の Skill は、wheel からの実行でもソースの木からの実行（`uv run`）でも、同じ内容が読まれる。
			"""
		acceptance: [
			"初めての導入で、同梱の全ファイルが置かれ（ラッパーは実行ビットあり）、記録 `.sem-refactor-skill.json`（`version` と、各ファイルの `sha256:<hex>`）が残る",
			"同じ内容の再導入は、導入先を何も変えず（ファイルの内容、mtime、記録）、`changed: false` を返す",
			"新しい内容への更新は、導入先のすべての管理するファイルが記録と一致するときだけ、ディレクトリごと入れ替えてまとめて行う。記録にない利用者のファイル（同梱のパスと重ならないもの）は、入れ替えの後も残る",
			"`--dry-run` は何も書かず（`<target>` も作らず）に、作る・更新する・そのまま・消す・衝突のファイルの一覧を返す。衝突があっても `ok: true` で、`--force` が要るかを示す",
			"`--force` は、衝突のファイルを状態ディレクトリの `skill-backups/<時刻>/` に退避してから入れ替え、退避先を結果に示す",
			"wheel（`uv build --wheel`）の中に `sem_refactor/_skill/semantic-refactoring/` の `SKILL.md` とラッパーがあり、その内容はリポジトリの `skills/semantic-refactoring/` と同じ",
		]
	}
	"R-04": {
		title: "`install-skill` は、ほかのコマンドと同じ封筒と終了コードで結果を返す"
		acceptance: [
			"出力は `sem-refactor.cli/v1` の封筒 1つで、`command` は `install-skill`。成功は終了コード 0、`SKILL_CONFLICT` と `SKILL_TARGET_UNSAFE` は 3、引数の誤りは `INVALID_ARGUMENT` の 2、`STATE_DIR_INSIDE_TARGET` は 3、状態ディレクトリに書けないときは `STATE_DIR_UNWRITABLE` の 4",
			"`sem-refactor install-skill --help` が終了コード 0 で、既存のサブコマンドの振る舞いは変わらない",
		]
	}
}

failures: {
	"F-01": {
		title: "導入先に、記録と違う（利用者が変えた）ファイルや、記録のないのに同梱のパスと重なるファイルがあるときは、何も書かずに `SKILL_CONFLICT` で止まり、`--force` を求める"
	}
	"F-02": {
		title: "導入先がシンボリックリンクであるか、その中にシンボリックリンクや通常のファイル・ディレクトリでないものがあるか、ディレクトリでないか、書けないときは、何も書かずに `SKILL_TARGET_UNSAFE` で止まる（`--force` と `--dry-run` でも止まる）。`--force` で、状態ディレクトリと導入先の一方が他方の中にあるときは `STATE_DIR_INSIDE_TARGET` で止まる"
	}
	"F-03": {
		title: "導入・更新の途中で書き込みに失敗したときは、導入先を前の状態（前の版のファイルと記録、または導入の前の不在）に戻して誤りを返し、新旧のファイルが混ざった状態を残さない"
	}
}

constraints: [
	"テストは導入先を一時ディレクトリにし、`HOME` と `SEM_REFACTOR_STATE_DIR` を一時ディレクトリに向ける（tests/conftest.py の既存の自動の fixture）",
	"公開 OSS の境界: 秘密情報、機械固有の絶対パス、個人の環境の名前を、Skill とテストとコードに入れない",
	"対象の非汚染（init-00001 R-01）: `install-skill` は `--root` を取らず、対象のリポジトリに書かない。退避は状態ディレクトリにだけ置く",
	"epic-00002 の封筒（R-01）と誤りの表（D-09）を変えない。`SKILL_CONFLICT` と `SKILL_TARGET_UNSAFE` はすでに表と `errors.py` にある",
]

decisions: [
	"同梱のファイルと同じ内容のファイルは、記録の有無によらず『そのまま』に分け、衝突にしない（内容を失わないため。タスク担当の判断、2026-12-04）",
	"新しい版で同梱から外れたファイルは、記録と一致すれば『消す』、違えば衝突にする（epic の4つの分類に『消す』を足す。タスク担当の判断、2026-12-04）",
	"記録が読めない（JSON でない、形が違う）ときは、記録がないものとして分け、結果の `warnings` に `SKILL_RECORD_INVALID` を1件足す（タスク担当の判断、2026-12-04）",
	"`<target>` 自身の途中のシンボリックリンク（例: dotfiles で管理する `~/.agents`）は許し、`<target>/semantic-refactoring` とその中だけを F-02 の対象にする（タスク担当の判断、2026-12-04）",
]
