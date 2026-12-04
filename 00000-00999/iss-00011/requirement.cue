package spec

// 要件（Issue）。epic-00004 の plan.cue の slices."iss-00011" から、epic の R-01、R-02、R-05、R-06、F-01、F-02、F-04、F-06、F-07、F-09 を任された。
// 番号の対応: この Issue の R-01 = epic R-01（解決・境界・副作用なしの起動）、R-02 = epic R-02（rename-symbol）、R-03 = epic R-05（doctor）、
// R-04 = epic R-06（leftover_patterns。rename-symbol の部分）、R-05 = epic D-01・D-06（ソース・ビルド・CI・fixture の土台）。
// F-01 = epic F-01、F-02 = epic F-02、F-03 = epic F-04、F-04 = epic F-06、F-05 = epic F-07、F-06 = epic F-09、F-07 = epic-00002 D-03 の要求の形。
// 契約は epic-00002 の design.cue の D-02（ChangePlan）、D-03（呼び出しの契約。2026-12-04 の options とバックエンドの義務の版）、D-09（誤りの code）と、
// iss-00007 の design.cue の D-02（応答の検証の細部）に従う。

schema: "specdock/v1"

assurance: {
	level:  "standard"
	reason: "副作用のない ChangePlan を返すだけで、適用は安全核が検証し、誤りはプレビューで却下でき PR を戻せば元に戻る"
}

purpose: """
	TypeScript のバックエンドの土台（`backends/typescript/` のソース、開発の品質ゲート、単一の `backend.mjs` へのビルドと CI での一致の確認）を作り、
	対象プロジェクト自身の `typescript/lib/tsserver.js` を境界を確かめて解決・起動し、protocol で対話して、`rename-symbol` の ChangePlan と TypeScript の `doctor` の項目を返す。
	iss-00012（move-file）と iss-00013（move-symbol）は、この土台（解決、起動、対話、編集の変換、内容の一致、fixture の仕組み）の上に操作を足す。
	"""

background: """
	main（7ae5784）には統合核（iss-00006）と、バックエンドの呼び出し・プレビュー・doctor の枠組み（iss-00007）が入っている。
	`src/sem_refactor/backend.py` の `LAUNCHERS["typescript"]` は、`node` と、パッケージの中の `backends/typescript/backend.mjs` があれば `[node, backend.mjs]` を返す登録をすでに持ち、
	今は `backend.mjs` がないので `BACKEND_START_FAILED`（`not_installed`）になる。
	npm の `typescript` の `latest`（2026-12-04）は `lib/tsserver.js` を持たないネイティブ版の 7.0.2 で、対応の範囲 5.1〜6.x の各系列の最新は 5.1.6、5.9.3、6.0.3。
	"""

includes: [
	"`backends/typescript/`（package.json、pnpm-lock.yaml、tsconfig.json、biome.json、`src/`、`test/`）と、esbuild による `src/sem_refactor/backends/typescript/backend.mjs` へのビルド（Git で管理）",
	"開発の品質ゲート（`tsc --noEmit`、biome、vitest）と、ビルドの結果がコミットしたものと一致することの CI での確認",
	"要求の検証、対象の tsserver の解決・境界・版の確認・起動・protocol での対話・停止（epic D-02）",
	"言語サービスのプラグインを読み込ませない起動の方法の確認と、確かめられない間の停止（epic F-07）",
	"編集の変換（行・列の UTF-16 の位置から `new_content`、`base_hashes`）と、内容の一致（`BACKEND_RACE`）",
	"`rename-symbol`（`navtree` による定義の位置、`NAME_CONFLICT`、`rename` と `prefixText + 新しい名前 + suffixText`）と `leftover_patterns`",
	"TypeScript の `doctor` の項目（Node.js、tsserver の場所と版、tsconfig の一覧、プラグイン）",
	"TypeScript の fixture（`tests/fixtures/typescript/`）と、TS 5.1.6・5.9.3・6.0.3 を写した回帰テスト、統合核から通した `rename-symbol` のプレビュー→`apply`→`tsc --noEmit`",
	"CI に Node.js と pnpm の用意を足し、README の開発の節に TypeScript のバックエンドの開発の手順を足す",
]

excludes: [
	"`move-file`（iss-00012）、`move-symbol`（iss-00013）。この Issue のバックエンドは、この2つの操作に `UNSUPPORTED_TARGET`（`details.reason: \"not_implemented\"`）を返す",
	"複数の tsconfig の文脈の網羅と結果の突き合わせ（epic D-04 の後半と F-08。標準の名前でない設定を tsserver に読ませる方法の確定を含めて iss-00012）。この Issue の rename-symbol は、操作の対象のファイルの標準の設定の文脈1つで計算する（decisions）",
	"TypeScript 7 以上のアダプター、TypeScript 5.0 以下（epic の excludes）",
	"統合核（`src/sem_refactor/` の Python）の契約の変更。`backend.py` は、TypeScript の起動の登録のテストに要る最小の変更（同梱の `backend.mjs` の場所をモジュールの変数にする）だけを許す",
]

requirements: {
	"R-01": {
		title: "対象プロジェクトの tsserver を、境界と版を確かめて解決し、対象に副作用を残さずに起動・停止できる（epic R-01）"
		text: """
			`createRequire(<root>/package.json).resolve("typescript/lib/tsserver.js")` で解決し、実パスが `root`（`root` が Git の worktree の中なら、その最上位）の中にあることを確かめる。
			`node <tsserver.js> --disableAutomaticTypingAcquisition` を、作業ディレクトリ `root`、環境から `TSS_` で始まる変数を除いて起動する。バックエンドの実行時の依存は Node.js の標準だけ。
			"""
		acceptance: [
			"TS 5.1.6、5.9.3、6.0.3 のそれぞれを fixture の一時ディレクトリの `node_modules/typescript` に写し、統合核から `rename-symbol` のプレビューと `apply` を行った後、対象の木（隠しファイルを含む）に、編集したファイルの内容の変化以外の違い（ファイルの追加と削除。ログ、キャッシュ、`tsconfig.tsbuildinfo` など）がない",
			"`root` の外（親のディレクトリの `node_modules`）にしか typescript がないときは、tsserver を起動せずに `UNSUPPORTED_ENGINE`（`details.reason: \"outside_root\"`）で止まる。typescript がどこにもないときは `UNSUPPORTED_ENGINE`（`details.reason: \"not_found\"`）",
			"成功の応答と誤りの応答のどちらでも、応答を書く前に tsserver の子プロセスが終わっている（テスト用の包みの tsserver が書いた pid のプロセスが、応答の後に存在しない）",
		]
	}
	"R-02": {
		title: "`rename-symbol` で、シンボルを参照ごと改名した ChangePlan を返す（epic R-02）"
		text:  "`--symbol` は `Name`（モジュールのトップレベルの宣言）か `ClassName.member`。tsserver の `navtree` で定義の位置を探し、`rename` の各位置を `prefixText + 新しい名前 + suffixText` に置き換える。"
		acceptance: [
			"fixture で、トップレベルの関数とクラスの改名が、別ファイルの import と参照（短縮のプロパティ `{ name }` と再エクスポートを含む）も書き換え、プレビュー→`apply` の後のソースが期待のファイルと一致し、`tsc --noEmit` が通る（TS 5.1.6、5.9.3、6.0.3 のそれぞれ）",
			"同名のメソッドを持つ2つのクラスで `ClassName.member` を指定すると、指定したクラスのメソッドとその呼び出しだけが改名され、もう一方のクラスのメソッドと呼び出しは変わらない",
			"文字列リテラルとコメントの中の旧名は書き換えない",
			"ChangePlan の `base_hashes` が、編集したファイルの計算に使った元のバイト列の SHA-256 で、`engine` が `{name: \"tsserver\", version: <対象の TypeScript の版>}`",
		]
	}
	"R-03": {
		title: "TypeScript の `doctor` の項目を返す（epic R-05）"
		acceptance: [
			"`sem-refactor doctor --root <fixture> --language typescript` が、Node.js の版、対象の tsserver の場所（`root` からの相対）と TypeScript の版、見つかった tsconfig の一覧、プラグインの宣言の有無の各項目を ok で返す",
			"TypeScript の版が 5.1 未満か 7 以上、`lib/tsserver.js` がない、typescript が見つからない・`root` の外にある、Node.js が 20 未満のときは、その項目が error で、直し方（`hint`）を持つ。tsconfig が見つからない、またはプラグインを宣言した tsconfig があるときは warning",
			"doctor は対象に何も書かず、tsserver を起動しない",
		]
	}
	"R-04": {
		title: "旧名を `leftover_patterns` として統合核に渡す（epic R-06 の rename-symbol の部分）"
		acceptance: [
			"rename-symbol の応答の `leftover_patterns` が旧名（`ClassName.member` なら member の名前）だけを持ち、文字列の中に旧名を含む fixture のプレビューの `warnings` に `LEFTOVER_REFERENCE` が出る",
		]
	}
	"R-05": {
		title: "TypeScript のバックエンドのソース・品質ゲート・ビルド・fixture の土台があり、同梱の `backend.mjs` がソースから再現できる（epic D-01、D-06）"
		acceptance: [
			"`backends/typescript/` で `pnpm install --frozen-lockfile` と `pnpm run check`（`tsc --noEmit`、biome、vitest）が通る",
			"`pnpm run build` の後に `git diff --exit-code -- src/sem_refactor/backends/typescript/backend.mjs` が差分なしで、CI（ubuntu-latest、macos-latest）がこれを確かめる",
			"開発の依存（typescript、esbuild、vitest、biome、@types/node と、テスト用の typescript の別名）は `backends/typescript/package.json` だけにあり、`pyproject.toml` の依存と fixture には入らない。`backend.mjs` は Node.js の標準のモジュール（`node:` の接頭辞）だけを import する",
			"wheel に `sem_refactor/backends/typescript/backend.mjs` が入る",
			"CI では、Node.js か、テスト用の typescript の版が用意されていないとき、TypeScript のテストを飛ばさずに失敗させる",
		]
	}
}

failures: {
	"F-01": {
		title: "対応しないエンジンでは、別のエンジンに切り替えずに止まる（`UNSUPPORTED_ENGINE`、epic F-01）"
		text: """
			`lib/tsserver.js` が実在しない、`package.json` の `version` が 5.1 未満か 7 以上か読めない、Node.js が 20 未満、
			tsserver が操作に要る要求（`configure`、`projectInfo`、`navtree`、`rename`）を知らない要求として拒む（応答の `message` が `Unrecognized JSON command` で始まる）ときは、`UNSUPPORTED_ENGINE`（`details.reason`）で止まる。
			"""
	}
	"F-02": {
		title: "シンボルが見つからない、候補が複数ある、改名できない種類のときは、理由を示して止まる（epic F-02）"
		text:  "`SYMBOL_NOT_FOUND`、`SYMBOL_AMBIGUOUS`（`details.candidates` に各候補の種類と行）、`UNSUPPORTED_TARGET`（tsserver の `canRename` が偽、改名の位置が `root` の外か `node_modules` の下、標準の tsconfig・jsconfig がない、など。`details.reason`）。"
	}
	"F-03": {
		title: "tsserver が落ちた、誤りを返したときは、tsserver を終わらせ、部分的なプランを返さない（`ENGINE_ERROR`、epic F-04）"
		text:  "応答しない（1つの要求に 100 秒応答がない）ときも `ENGINE_ERROR`（`reason: \"no_response\"`）。統合核の `--timeout` が先に切れたときは、統合核がプロセスのグループを止めて `BACKEND_TIMEOUT` になる（decisions）。"
	}
	"F-04": {
		title: "計算の途中で、前パスのファイルの `st_mtime_ns` か `st_ctime_ns` が `started_at_ns` 以後になったときは止まる（`BACKEND_RACE`、epic F-06）"
	}
	"F-05": {
		title: "tsconfig（`extends` と `references` でたどれるものを含む）が言語サービスのプラグイン（`compilerOptions.plugins`）を宣言しているとき、または宣言がないことを確かめられないときは、tsserver を起動せずに止まる（`UNSUPPORTED_TARGET`、`details.reason` は `\"language_service_plugins\"` か `\"tsconfig_unverifiable\"`、epic F-07）"
	}
	"F-06": {
		title: "新しい名前が、宣言の場所（モジュールのトップレベル、またはクラスのメンバー）ですでに使われているときは止まる（`NAME_CONFLICT`、epic F-09）。識別子として正しくない、予約語、旧名と同じときは `INVALID_REQUEST`"
	}
	"F-07": {
		title: "要求の形が契約（epic-00002 D-03）に合わないときは、tsserver を起動せずに `INVALID_REQUEST` で止まる"
	}
}

constraints: [
	"開発の依存は `backends/typescript/package.json` だけに置く。対象の fixture と利用者の環境には入らない（init-00001 R-01）",
	"protocol の型は、開発の依存の typescript（6.0.3）の `ts.server.protocol` から型だけを使う。バックエンドのプロセスは実行時に typescript（開発の依存も対象のものも）を読み込まない。対象の typescript は、境界と版を確かめた上で、子プロセス（`tsserver.js` と `tsc.js --showConfig`）としてだけ動かす（epic-00004 の constraints）",
	"バックエンドは対象のファイルに書かず、対象の中にファイルを作らず、tsserver に書き込みの要求（`saveto` など）を送らず、tsserver にログ・トレースの引数（`--logFile`、`--traceDirectory`）を渡さない（epic-00002 D-03）",
	"公開 OSS: 秘密、個人の情報、機械固有の絶対パスをコミットしない。テストは一時ディレクトリの中だけで対象と状態ディレクトリ（`SEM_REFACTOR_STATE_DIR`）を作る",
	"開発機によっては Homebrew の `node` が壊れているので、手順とテストは `PATH` の先頭にある動く Node.js（20 以上）を使い、特定の機械のパスを書かない",
	"iss-00008（Python）と iss-00014（Skill）が並行に進むので、`pyproject.toml`、`uv.lock`、`src/sem_refactor/cli.py`、`.github/workflows/ci.yml` の変更は最小にし、`src/sem_refactor/backends/__init__.py` を作らない（Python のバックエンドの Issue の範囲）",
]

decisions: [
	"rename-symbol は、操作の対象のファイルの標準の設定（ファイルのディレクトリから `root` まで上へたどって、各ディレクトリで `tsconfig.json`、次に `jsconfig.json` を見て最初に見つかったもの）の文脈1つで計算する。複数の文脈の網羅と F-08 は iss-00012（epic の slices の範囲）。ほかに見つかった設定は、プランの警告 `TSCONFIG_NOT_SEARCHED` で示す（タスク担当、2026-12-04、epic-00004 plan.cue の slices の解釈）",
	"TS の版の行列は、CI のジョブを増やさず、pytest のパラメータで 5.1.6、5.9.3、6.0.3 を回す。版は `backends/typescript/package.json` の開発の依存の別名（`npm:typescript@<版>`）で固定し、テストはそれを fixture の `node_modules/typescript` にシンボリックリンクでなく写す（タスク担当、2026-12-04、epic D-06 の「写す版の用意の方法は iss-00011 で決める」）",
	"tsserver の無応答（epic F-04）は、バックエンドが要求ごとに 100 秒（統合核の `--timeout` の既定 120 秒より短い）待って `ENGINE_ERROR`（`no_response`）にする。要求は統合核の時間切れを運ばないので、利用者が `--timeout` を 100 秒以下にしたときは統合核の `BACKEND_TIMEOUT` が先に働く（どちらも tsserver を終わらせ、部分的なプランを返さない。タスク担当、2026-12-04）",
	"プラグインを読み込ませない tsserver の起動の方法はない、と判断した: typescript 6.0.3 の `Project.enablePluginsWithOptions` は `options.plugins` があれば、ホストが `require` を持つ限り（Node.js のサーバーは常に持つ）、`--pluginProbeLocations` と実行中の tsserver の `../../..`（対象の `node_modules`）から読み込み、公開の起動の引数（`--globalPlugins`、`--pluginProbeLocations`、`--allowLocalPluginLoads`、`--serverMode`）に、意味の解析を保ったまま止めるものがない。そこで宣言があれば止まる（F-05。タスク担当、2026-12-04、typescript 6.0.3 の `lib/typescript.js` と `lib/_tsserver.js` を読んだ結果）",
	"tsconfig の `plugins` の判定は、`extends` を正しくたどるため、対象の typescript の `lib/tsc.js`（tsserver と同じ境界と版の確認を通したもの）を `--showConfig -p <設定>` で子プロセスとして動かし、出力の JSON の `compilerOptions.plugins` と `references` で行う。`--showConfig` はプラグインを読み込まず、何も書かない（typescript 6.0.3 で確かめた）。`--showConfig` が失敗した（終了の状態が0でない、JSON でない、時間切れ）設定は、理由を問わず判定できないとして止まる（fail-closed。本文の字句では判定しない）。実装担当が typescript 6.0.3 で、未知の compiler option（TS5023）と単一引用符の JSON（TS1327）で `--showConfig` が失敗する設定が、extends 先のプラグインを tsserver に読み込ませることを再現し、字句の判定がそれを見落としたため。入力のない設定（TS18003）も、tsserver が設定のプロジェクトとして開けばプラグインを読み込みうるので、同じく止まる（タスク担当、2026-12-04、2回目と3回目の仕様の変更）",
	"rename-symbol のトップレベルの宣言（`Name`）の改名で、tsserver が短縮のプロパティ `{ Old }` に返す `suffixText: \": Old\"`（そのままでは `{ New: Old }` になり型検査に通らない。TS 5.1.6・5.9.3・6.0.3 で再現）は、プロパティ名を保ち値の側を変える `{ Old: New }` に補正する。補正は design D-05 の条件をすべて満たす位置に限り、ほかの予期しない `suffixText` では止まる（タスク担当、2026-12-04、4回目の仕様の変更。実装担当の S-04 の再現による）",
]
