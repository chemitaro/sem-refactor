package spec

// 要件（Epic）。配布。init-00001 から R-01（端から端の確認）、R-06、R-07 を任された。

schema: "specdock/v1"

assurance: {
	level:  "standard"
	reason: "利用者の .agents/skills へ書き込むが、既存の変更を上書きせず止まり、再導入やファイル削除で戻せる"
}

purpose: "利用者とエージェントが、CLI と同梱の Skill を導入し、文書の手順だけで最初のリファクタリングまで進められる。"

includes: [
	"`skills/semantic-refactoring/SKILL.md` と `skills/semantic-refactoring/scripts/sem-refactor`（薄いラッパー）",
	"`sem-refactor install-skill`（Skill をパッケージ内から `.agents/skills/` へ導入・更新）",
	"README と導入文書、外部インストールからの端から端のスモークテスト",
]

excludes: [
	"`.claude/skills` へのリンクの自動作成（文書で案内する）",
	"PyPI への公開",
]

requirements: {
	"R-01": {
		title: "同梱の Skill が、エージェントに安全な手順を指示する"
		text:  "Skill は短く保ち、いつ使うか、プレビュー → 要約の確認 → `apply` → 対象の検証 → `rg` で旧パスの確認、の順、拒否と警告の読み方、静的解析の死角（handoff 4）を書く。"
		acceptance: [
			"`SKILL.md` に、frontmatter（`name`、`description`）と上の手順がある",
			"ラッパー `scripts/sem-refactor` は、PATH 上の `sem-refactor` に引数をそのまま渡し、見つからなければ導入の方法を標準エラーに出して終了コード 127 で終わる",
		]
	}
	"R-02": {
		title: "`install-skill` が、Skill を `.agents/skills/semantic-refactoring/` に導入・更新する"
		text:  "既定の置き場は `~/.agents/skills/`、`--target <dir>` で `<dir>/semantic-refactoring/` に置く（例: ワークスペースの `.agents/skills`）。"
		acceptance: [
			"初めての導入でファイルが置かれ、置いたファイルのハッシュの記録（`.sem-refactor-skill.json`）が残る",
			"同じ版の再導入は何も変えない。新しい版への更新は、導入先のすべてのファイルが記録と一致するときだけ、まとめて行う（一部だけの更新はしない）。更新の途中で失敗したら、導入先は更新の前の状態のまま残り、誤りを返す（F-03）",
			"`--force` は、記録と違うファイルと記録のないファイルを、状態ディレクトリの `skill-backups/<時刻>/` に退避してから上書きし、退避先を結果に示す。F-02 の安全でない導入先は `--force` でも止まる",
			"`--dry-run` は何も書かずに、作る・更新する・そのまま・衝突（`--force` なら退避して上書き）のファイルの一覧を返す",
		]
	}
	"R-03": {
		title: "README と導入文書で、導入から最初のリファクタリングまでを再現できる"
		text:  "README の導入から最初の例までのコードの囲みに印（`<!-- e2e -->`）を付け、R-04 の端から端の確認がその囲みのコマンドをそのまま実行する。README と確認の手順が別々に書かれて食い違うことを防ぐ。"
		acceptance: [
			"README に、`uv tool install git+https://github.com/chemitaro/sem-refactor`、`install-skill`、`doctor`、Python と TypeScript のプレビューと `apply` の例、Claude Code で Skill を読ませるリンクの作り方、既知の死角がある",
		]
	}
	"R-04": {
		title: "外部インストールした CLI で、両言語の操作を端から端まで確かめる"
		acceptance: [
			"CI で、README の印の付いた囲みのコマンドを、インストールの URL だけを検証するコミットの `git+file://` に置き換えて、一時の `HOME`、`UV_TOOL_DIR`、`UV_TOOL_BIN_DIR` の上で順に実行する: `uv tool install`、`install-skill`（一時の `HOME` の `.agents/skills` に置かれる）、`doctor`、Python と TypeScript の fixture を写した Git リポジトリでのプレビューと `apply`",
			"`apply` の直後（対象の検証を走らせる前）に、fixture の全ファイル（Git が無視するもの、`.git` を除く）の一覧とハッシュを、プレビューの前に取った一覧と比べ、意図したソースの変更以外の追加・変更・削除がないことを確かめる。`git status --porcelain --ignored` の確認も合わせて行う",
			"その後、fixture の対象の検証（Python は `python -m compileall` と import の確認、TypeScript は `tsc --noEmit`）が通る（検証が作るファイルは非汚染の比較に含めない）",
		]
	}
}

failures: {
	"F-01": {
		title: "導入先に、記録と違う（利用者が変えた）ファイルや記録のないファイルがあるときは、何も書かずに止まり、`--force` を求める"
	}
	"F-02": {
		title: "導入先がシンボリックリンクで外を指すなど、書けない・安全でないときは止まる"
	}
	"F-03": {
		title: "導入・更新の途中で書き込みに失敗したときは、導入先を前の状態（前の版のファイルと記録、または導入の前の不在）に戻し、新旧のファイルが混ざった状態を残さない"
	}
}
