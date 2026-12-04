package spec

// 要件（Initiative）。型 specdock/v1。初期の文脈は docs/initial-design-handoff.md（本人と合意済みの方針）。

schema: "specdock/v1"

assurance: {
	level:  "strict"
	reason: "利用者の対象リポジトリのソースを書き換える公開 CLI と ChangePlan JSON 契約を初めて定めるため、誤った書き換えや契約の破壊は利用者のコードと後続の互換性に及ぶ"
}

purpose: """
	Claude Code や Codex などの CLI 型コーディングエージェントが、ファイル・モジュールの移動、トップレベルのシンボルの移動、
	シンボルの改名を、import と参照の更新まで含めて、言語ネイティブのエンジン（Python: Rope、TypeScript: 対象プロジェクトの tsserver）に
	決定的に任せられるようにする。対象リポジトリは一切汚さない。
	"""

background: """
	エージェントが `rg` と手作業の置換で構造的なリファクタリングを行うと、トークンと時間を大量に消費し、参照の取りこぼしや
	同名の別シンボルの誤編集が起きる。IDE（PyCharm、VS Code）が人に提供してきた意味的なリファクタリングを、CLI から
	プレビュー優先・fail-closed で使える形にする。合意済みの方針は `docs/initial-design-handoff.md` にある。
	"""

includes: [
	"統合 CLI（Python、uv）: `doctor`、`move-file`、`move-symbol`、`rename-symbol`、`apply`、`install-skill`",
	"ChangePlan JSON 契約、外部の状態ディレクトリへのプラン保存、適用前の検証（SHA-256、境界、衝突）と安全な適用",
	"Python バックエンド（Rope）と TypeScript バックエンド（対象の `typescript/lib/tsserver.js` を動的に読む純 TS/Node のアダプター）",
	"同梱の Agent Skill（`skills/semantic-refactoring/`）と、`.agents/skills/` へ導入・更新する組み込みインストーラー",
	"Python と TypeScript の fixture による回帰テスト、非汚染の確認、導入文書",
]

excludes: [
	"`batch` コマンド、常駐デーモン（Unix Domain Socket）、MCP サーバー（Phase 2 以降）",
	"TypeScript 7 のネイティブ LSP アダプター、TS 6 互換の明示的なフォールバック（Phase 2）",
	"Python の `topackage` などの言語固有の追加コマンド、再エクスポートの方針の選択（Phase 2）",
	"関数内のローカル変数・引数の改名（MVP はモジュールのトップレベルとクラスのメンバー）",
	"PyPI と npm への公開（MVP は Git からの `uv tool install` で配る）",
	"Windows（MVP は macOS と Linux）",
]

constraints: [
	"公開 OSS（MIT）。秘密情報、個人情報、非公開リポジトリへの言及、機械固有の絶対パスを入れない",
	"対象リポジトリに、依存（`pyproject.toml`、`uv.lock`、`package.json`、`pnpm-lock.yaml`、`.venv`、`node_modules`）、`.ropeproject/`、プラン、キャッシュを一切加えない。Git の index を変えず、コミットしない",
	"バックエンドは JSON の要求を受けて ChangePlan の JSON を返すだけで、対象のファイルに書かない。書き込みは統合核の `apply` だけが行う",
	"CLI の実行環境は Python 3.11 以上。TypeScript バックエンドは PATH 上の Node.js 20 以上で動く",
]

decisions: [
	"ハイブリッド統合: 1つの CLI と安全核に、副作用のない言語別バックエンドを ChangePlan JSON 契約で接続する（handoff 2.3）",
	"CLI と Agent Skill を先に作り、MVP では MCP を作らない（handoff 2.2）",
	"TypeScript は ts-morph ではなく、対象プロジェクトの tsserver を使う（版の一致と3操作の網羅、handoff 3.2）",
	"バックエンドは統合核の子プロセスとして起動し、標準入出力で JSON を1往復する（Python バックエンドも同じ契約で別プロセス）",
	"MVP の PR は、統括（Claude）が最終品質ゲートと CI の合格を確かめてマージする。本人の言葉:「このMVPの作成についてはプルリクエストのマージ許可を統括あなた自身に付与します。ユーザーはプルリクエストを確認しないし、マージ可否の判断もしません。あなた自身で自己診断して進めてください。」（2026-12-04、統括セッションの会話）",
	"MVP の配布は `uv tool install git+https://github.com/chemitaro/sem-refactor`。TypeScript バックエンドはビルド済みの単一 `.mjs` をパッケージに同梱し、利用者側でのビルドを要らなくする",
]

requirements: {
	"R-01": {
		title: "外部に導入した CLI が、対象リポジトリを汚さずに動く"
		text:  "利用者は `uv tool install` で `sem-refactor` を PATH に置き、対象リポジトリに何も追加せずに全コマンドを使える。"
		acceptance: [
			"fixture の対象リポジトリで、プラン生成と適用を一通り行った後、`git status --porcelain --ignored` に意図したソースの変更以外（`.ropeproject/`、依存の定義、ロックファイル、プラン、キャッシュ）が現れない",
			"プラン、diff、退避、キャッシュは、対象の外の状態ディレクトリ（既定は `$XDG_STATE_HOME/sem-refactor/`、未設定なら `~/.local/state/sem-refactor/`、`SEM_REFACTOR_STATE_DIR` で変えられる）の下にだけ置かれ、状態ディレクトリが対象の `--root` やその Git worktree の中を指すときは何も書かずに止まる",
		]
	}
	"R-02": {
		title: "Python で move-file、move-symbol、rename-symbol のプランを作り、適用できる"
		acceptance: [
			"fixture で、モジュールの移動（絶対・相対 import）、クラスの既存・新規ファイルへの移動、同名クラスを区別した改名、`src/` レイアウトと外部 `.venv` の依存の解決、`__init__.py` の再エクスポートが、適用後に期待どおりのソースになる",
		]
	}
	"R-03": {
		title: "TypeScript で move-file、move-symbol、rename-symbol のプランを作り、適用できる"
		acceptance: [
			"fixture で、ファイルの移動（相対と `@/*` のパス別名）、クラス・関数の別ファイルへの移動、同名メソッドを区別した改名、barrel の `index.ts`、複数の tsconfig とテストファイルからの参照が、適用後に期待どおりのソースになり、fixture の `tsc --noEmit` が通る",
		]
	}
	"R-04": {
		title: "変更するコマンドは既定でプレビューだけを行い、明示した `apply` でだけファイルを書き換える"
		acceptance: [
			"`move-file`、`move-symbol`、`rename-symbol` は対象のファイルを変えず、`plan_id`、変更・移動・作成・削除の件数、`warnings`、`diff_path` を持つ短い JSON を返す。衝突があればプランを作らず、誤りの JSON に衝突を示す",
			"`apply --plan <plan_id>` だけが、検証に通ったプランを対象へ書き込む",
		]
	}
	"R-05": {
		title: "`doctor` が言語ごとの準備の状態と、使えない理由を示す"
		acceptance: [
			"`doctor --root <dir> --json` が、Python（実行環境、Rope、対象の `.venv` と版）と TypeScript（Node.js、対象の tsserver の場所と版）の状態を、項目ごとの ok・warning・error と直し方で返す",
		]
	}
	"R-06": {
		title: "同梱の Agent Skill を `.agents/skills/` に導入・更新できる"
		acceptance: [
			"`sem-refactor install-skill` が `skills/semantic-refactoring/`（`SKILL.md` と薄いラッパー）を既定で `~/.agents/skills/` に、`--target` で指定した場所に置き、`--dry-run` と、利用者が変えたファイルを上書きしない保護を持つ",
			"Skill が、プレビュー、適用、対象の言語の検証（`ruff`、`pyright`、`pytest` または `tsc`、`eslint`、`vitest`）、旧パスの文字列の `rg` 確認の手順を、エージェントに指示する",
		]
	}
	"R-07": {
		title: "初めての利用者が、文書だけで導入から最初のリファクタリングまでを行える"
		acceptance: [
			"README の手順どおりに、外部インストール、Skill の導入、`doctor`、プレビュー、適用を、Python と TypeScript の例で再現できる",
		]
	}
}

failures: {
	"F-01": {
		title:    "プラン作成後に対象のファイルが変わったら、`apply` は何も書かずに止まる"
		impact:   "古いプランを適用すると、利用者やエージェントの後からの編集を失う"
		recovery: "ハッシュの不一致を示して止まるので、利用者はプランを作り直す"
	}
	"F-02": {
		title:    "`--root` や worktree の外（シンボリックリンクの解決後を含む）を指すパスは、プランでも適用でも拒否する"
		impact:   "対象外のファイルや別のリポジトリを書き換える"
		recovery: "拒否の理由とパスを示して止まり、何も書かない。利用者は正しい `--root` で作り直す"
	}
	"F-03": {
		title:    "曖昧なシンボル指定、移動先の衝突、未対応の構文は、プランを作らずに止まる"
		impact:   "同名の別シンボルや既存ファイルを誤って書き換える"
		recovery: "候補と衝突の内容を示して止まる。利用者は指定を絞って再実行する"
	}
	"F-04": {
		title:    "適用の途中で書き込みに失敗したら、書いたファイルを元に戻し、結果を報告する"
		impact:   "一部だけ書き換わり、import が壊れた状態で残る"
		recovery: "退避した元の内容から戻し、戻せなかったファイルがあれば一覧で示す"
	}
	"F-05": {
		title:    "対応しないエンジン（`lib/tsserver.js` を持たない TypeScript 7 などの版、TypeScript 5.1 未満、Node.js がない、CLI の Python より新しい対象の Python）では、別のエンジンに黙って切り替えずに止まる"
		impact:   "対象の版と合わないエンジンが、誤ったプランを作る"
		recovery: "`doctor` とコマンドの誤りが、理由と直し方を示す"
	}
	"F-06": {
		title:    "静的解析では書き換えられない動的・文字列の参照は、黙って見逃さずに警告で示す"
		impact:   "`importlib`、`mock.patch(\"...\")`、`vi.mock(...)`、動的 `import(...)` などに旧パスが残り、実行時に壊れる"
		recovery: "プランの `warnings` と Skill の手順（対象の検証と `rg` による旧パスの確認）で、エージェントが残りを直す"
	}
}
