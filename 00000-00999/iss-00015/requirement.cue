package spec

// 要件（Issue）。epic-00005 の plan.cue の slices."iss-00015" から、epic の R-03、R-04 を任された。
// 番号の対応: この Issue の R-01 = epic R-03（README の導入から最初の例まで）、R-02 = epic D-04（README の対応範囲と制限・トラブルシュート、docs/ の参照）、
// R-03 = epic R-04（外部インストールからの端から端の確認）と init-00001 R-01（非汚染）、R-04 = epic R-04 の CI のジョブ（macOS と Linux）。

schema: "specdock/v1"

assurance: {
	level:  "standard"
	reason: "文書とスモークテストの追加で、既存の動作は変えず、PR を戻せば元に戻る"
}

purpose: """
	利用者とエージェントが、README だけを読んで、リポジトリの外から sem-refactor を導入し、`doctor`、Skill の導入、Python と TypeScript の3操作のプレビューと `apply` まで進められ、
	対応範囲と既知の制限を事前に知ることができる。その README の手順は、CI が外部インストールした配布物でそのまま実行して確かめ、文書と実際の動作が食い違わない。
	"""

background: """
	Phase 1 の全機能（統合核 iss-00006・iss-00007、Python の3操作 iss-00008〜iss-00010、TypeScript の3操作 iss-00011〜iss-00013、Skill と install-skill iss-00014）が main（105b1d7）に入った。
	README は初期の概要（Planned Commands、Status）と、各 Issue が足した日本語の開発の節だけで、導入・最初の例・対応範囲の利用者向けの説明がない。
	CI はリポジトリの中の `uv run` でテストし、wheel に backend.mjs が入ることだけを確かめていて、外部インストールした CLI で両言語を動かす確認はない。
	"""

includes: [
	"README.md の利用者向けの全体（概要、前提、導入、Skill の導入と Claude Code のリンク、最初の例、安全の保証、対応範囲と既知の制限、トラブルシュート、開発）",
	"`docs/reference.md`（コマンドと引数、JSON の封筒とプレビューの要約、誤りの code と終了コード、警告、状態ディレクトリと環境変数）",
	"`tests/e2e/`（README の印の付いた囲みを外部インストールの上で実行する端から端のテスト。既定では飛ばす）と、その期待の結果の fixture（`tests/fixtures/e2e/`）",
	"README と参照の文書の静的な検査（既定の `uv run pytest` で動く）",
	"`.github/workflows/ci.yml` の端から端のジョブ（ubuntu-latest と macos-latest）",
	"`skills/semantic-refactoring/SKILL.md` の、README と食い違う記述の修正（あれば）",
]

excludes: [
	"CLI、統合核、言語のバックエンドの動作の変更（端から端の確認で不具合が見つかったら、直さずに統括へ報告する）",
	"PyPI への公開と、版の付け替え",
	"`.claude/skills` へのリンクの自動作成（README で案内する）",
	"`docs/initial-design-handoff.md` の変更",
]

requirements: {
	"R-01": {
		title: "README の導入から最初の例までを、利用者がそのまま実行して再現できる"
		text: """
			README に、外部インストール（`uv tool install git+https://github.com/chemitaro/sem-refactor`）、Skill の導入（`sem-refactor install-skill`）と Claude Code から読ませるリンク、
			`doctor`、Python と TypeScript のそれぞれで `rename-symbol`・`move-file`・`move-symbol` のプレビューと `apply`、適用後の検証を、コピーして実行できるコードの囲みで書く。
			例の対象（デモのプロジェクト）は、README の囲みの中で、ホームの下の新しいディレクトリ（`~/sem-refactor-demo/python`、`~/sem-refactor-demo/typescript`）に作る。
			端から端の確認が実行する囲みには、直前の行に印 `<!-- e2e:<名前> -->` を付ける。
			"""
		acceptance: [
			"README に、前提（Python 3.11 以上、uv、Git、`jq`、TypeScript の例には Node.js 20 以上と npm）、`uv tool install git+https://github.com/chemitaro/sem-refactor`、`sem-refactor install-skill`、`~/.claude/skills/semantic-refactoring` へのシンボリックリンクの作り方、`doctor`、両言語の3操作のプレビューと `apply`、適用後の検証（Python は `python3 -m compileall` と import、TypeScript は `tsc --noEmit`）の囲みがある",
			"印の付いた囲みは、`install`、`skill`、`python-setup`、`python-doctor`、`python-refactor`、`python-verify`、`typescript-setup`、`typescript-doctor`、`typescript-refactor`、`typescript-verify` のちょうど10個で、この順に並び、どれも `sh` の囲みである（静的な検査で確かめる）",
			"README のプレビューの説明が、要約の `plan_id`、件数、`warnings`、`diff_path` の読み方と、`apply` までは対象が変わらないことを示す",
		]
	}
	"R-02": {
		title: "README と参照の文書で、対応範囲・既知の制限・トラブルシュートと、コマンドの正確な形が分かる"
		text: """
			README に、安全の保証（プレビューが先、外部の状態ディレクトリ、ハッシュと境界の照合、全か無かの適用、対象の非汚染）、
			言語ごとの対応範囲と既知の制限（iss-00008〜iss-00014 の report の残りのリスクと、main の README の各節にある制限）、トラブルシュート（`doctor` の読み方と主な誤りの code）を書く。
			`docs/reference.md` に、全サブコマンドと引数、JSON の封筒、プレビューの要約の鍵、全部の誤りの code と終了コード、警告の code、状態ディレクトリと環境変数を書く。
			"""
		acceptance: [
			"README の対応範囲と制限の節に、少なくとも次がある: TypeScript は対象のプロジェクトの `typescript` 5.1 以上 7 未満（TS 7 のネイティブ版は対象外）と Node.js 20 以上、TypeScript の `move-symbol` は 5.5 以上（5.1〜5.4 は `UNSUPPORTED_ENGINE`）、`export default`・1文で複数の名前の宣言・`export *` の barrel を通した参照の破損の扱い、全 tsconfig の文脈での計算と `PLAN_CONFLICT`、tsserver の要求ごとの 100 秒の時間切れ、Python は Rope 1.15 以上 2 未満で、名前空間パッケージ・単独の `.pyi`・`__init__.py` 自体の移動・source folder の直下への移動は対象外、サブクラスで上書きしたメソッドとプロパティの改名の扱い、注釈だけで型が決まる呼び出し（`UNSURE_REFERENCE`）、関数の中の import など Rope が書き換えない位置、NFKC と BOM と NUL の制約、静的解析の死角（動的 import、文字列で指すもの）、適用時の照合後の短い競合と助言的なロック",
			"`docs/reference.md` に、`errors.ERROR_EXIT_CODES` の全部の code とその終了コード、CLI の全サブコマンド（`doctor`、`move-file`、`move-symbol`、`rename-symbol`、`apply`、`install-skill`）とその全部の引数がある（静的な検査で、ソースの argparse から取った一覧と突き合わせる）",
			"README と `docs/reference.md` と `skills/semantic-refactoring/SKILL.md` に、機械固有の絶対パス（`/Users/`、`/Volumes/`、`/home/`）と秘密情報がなく、SKILL.md の記述が README と食い違わない",
		]
	}
	"R-03": {
		title: "外部インストールした配布物で、README の手順が端から端まで通り、対象を汚さない"
		text: """
			端から端のテストが、README の印の付いた囲みを取り出し、インストールの URL だけを検証するコミットの `git+file://` に置き換え、
			一時の `HOME`、`UV_TOOL_DIR`、`UV_TOOL_BIN_DIR`、`SEM_REFACTOR_STATE_DIR` の上で、リポジトリの外を作業ディレクトリにして、順に実行する。
			"""
		acceptance: [
			"`uv tool install` の後、PATH 上の `sem-refactor` が一時の `UV_TOOL_BIN_DIR` の中を指し、導入された配布物（一時の `UV_TOOL_DIR` の下）に `sem_refactor/backends/typescript/backend.mjs` と `sem_refactor/_skill/semantic-refactoring/SKILL.md` がある",
			"`skill` の囲みの後、一時の `HOME` の `.agents/skills/semantic-refactoring/SKILL.md` があり、`~/.claude/skills/semantic-refactoring` のリンクを通して SKILL.md を読める",
			"`python-doctor` と `typescript-doctor` の出力が `ok: true` の封筒で、共通の検査とその言語の検査に `error` がない",
			"`*-refactor` の囲み（3つのプレビューと `apply`）の直後に、対象の Git が無視しないファイル（`.git` を除く）のパスと sha256 の一覧が、期待の結果の fixture と完全に一致し、`git status --porcelain --ignored` の無視されたもの（`!!`）の行がプレビューの前と同じである（`.ropeproject/`、プラン、キャッシュが対象に現れない）",
			"プランが一時の `SEM_REFACTOR_STATE_DIR` の下に保存されている",
			"その後の `*-verify` の囲み（Python は `python3 -m compileall` と import の確認、TypeScript は `tsc --noEmit`）が終了コード 0 で終わる（検証が作るファイルは非汚染の比較に含めない）",
		]
	}
	"R-04": {
		title: "端から端の確認が、CI の専用のジョブとして macOS と Linux で動く"
		acceptance: [
			"`.github/workflows/ci.yml` に、ubuntu-latest と macos-latest で端から端のテストを有効にして実行するジョブがあり、PR で合格する",
			"既定の `uv run pytest` では端から端のテストは飛ばされ（ネットワークと時間を使うため）、有効にしたときに必要な道具（`uv`、`git`、`node`、`npm`、`jq`、`python3`）がなければ飛ばさずに失敗する",
		]
	}
}

failures: {
	"F-01": {
		title: "README の印の付いた囲みが欠ける・増える・順が変わる・インストールの URL がちょうど1つ見つからないときは、端から端のテストと静的な検査が失敗する（黙って一部だけを確かめない）"
	}
	"F-02": {
		title: "囲みのどれかが 0 以外の終了コードで終わったときは、その囲みの名前、終了コード、標準出力、標準エラーを示して失敗する"
	}
	"F-03": {
		title: "端から端のテストは、本物のホーム（Skill の導入先、Claude Code のリンク、デモの対象）、本物の状態ディレクトリ、ツールの導入先、リポジトリの作業ツリーに書かない（それらは一時ディレクトリの中だけに書く）。ダウンロードのキャッシュ（呼び出し元の `UV_CACHE_DIR`、`XDG_CACHE_HOME`）は共有してよい"
	}
}

constraints: [
	"公開 OSS の境界: 秘密情報、個人情報、機械固有の絶対パスをコミットしない",
	"CLI・統合核・バックエンドの動作と、epic-00002 の D-02・D-03・D-09 の契約は変えない",
	"端から端のテストはネットワーク（uv と npm の取得）を使う。既定のテストの実行には含めない",
	"`pyproject.toml`、`uv.lock`、`src/sem_refactor/cli.py`、`.github/workflows/ci.yml` の変更は最小にする",
]

decisions: [
	"README の利用者向けの節は英語で書き、既存の日本語の `## 開発` の節（開発者向け）は残す。既存の README の冒頭と SKILL.md が英語で、公開 OSS の利用者向けのため（タスク担当、2026-12-04）",
	"デモの対象はテストの fixture の写しではなく、README の囲みの中で作る小さなプロジェクトにする。利用者が README だけで同じ手順を再現でき、CI はその同じ囲みを実行するため。epic D-03 の『fixture は git init したコピー』は、README の囲みが `git init` した対象を作ることで満たし、期待の結果は `tests/fixtures/e2e/` に置く（タスク担当、2026-12-04）",
	"プレビューの `plan_id` の取り出しには `jq` を使い、前提に書く（GitHub の ubuntu-latest と macos-latest に入っている）（タスク担当、2026-12-04）",
	"TypeScript のデモは `npm install --no-save --no-package-lock typescript@5.9.3` で対象の中に TypeScript を入れ、`node_modules/` を `.gitignore` で無視する。版を固定して再現性を保ち、npm が作るロックファイルを期待の結果から外すため（タスク担当、2026-12-04）",
]
