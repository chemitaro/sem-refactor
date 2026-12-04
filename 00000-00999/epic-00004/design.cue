package spec

// 設計（Epic）。契約は epic-00002 の design.cue の D-02、D-03、D-09 に従う。
// tsserver の protocol と TypeScript 7 の状況の根拠は init-00001 の Artifact artifacts/20261204t022258z--engines-deep-research-report.md。

design: {
	"D-01": {
		title: "ソースとビルドの構成"
		text: """
			`backends/typescript/`（package.json、tsconfig、`src/`、`test/`、pnpm）を esbuild で単一の ESM（`src/sem_refactor/backends/typescript/backend.mjs`）にまとめ、Git で管理する。
			CI は、ビルドし直した結果が管理中のファイルと一致することを確かめる。Python のパッケージは `backend.mjs` を package data として含める。
			"""
		satisfies: ["R-01"]
	}
	"D-02": {
		title: "tsserver の解決と対話（`tsserver.ts`）"
		text: """
			- 解決と境界（R-01）。`lib/tsserver.js` が実在することを確かめる（`@typescript/typescript6` のように版が 6 でも含まないパッケージがある）。`package.json` の `version` は補助の情報で、対応の判定は実在と protocol の応答（`configure`、`projectInfo`、操作に要る要求）で行う（F-01）。
			- 子プロセスの起動: 作業ディレクトリは要求の `root`、環境から `TSS_LOG` を除き、`--disableAutomaticTypingAcquisition` を付ける。起動の直後に `configure` で `preferences: {providePrefixAndSuffixTextForRename: true, allowTextChangesInNewFiles: true}` を送る。
			- 言語サービスのプラグイン: tsconfig の `compilerOptions.plugins` は tsserver の中で任意のコードを読み込みうる（対象のコードの実行にあたる）。読み込ませない起動の方法を iss-00011 で確かめる。確かめられない間は、`plugins` を宣言した設定を含むプロジェクトでは計算せずに止まる（F-07）。
			- 入出力の形（公式の Standalone Server の文書に従う）: 要求は1行の JSON に改行を付けて標準入力へ書く。応答とイベントは標準出力から `Content-Length` の枠で読む。
			- 応答を返さない要求（`open`、`configure` の扱いを含め、型の定義で応答の有無を確かめる）は応答を待たない。応答のある要求は `request_seq` で対応させ、時間切れと終了を扱う。
			- 内容の一致（epic-00002 D-03）: バックエンドは、計算に関わるファイル（操作の対象のファイルと、tsconfig が含むソースのファイル）を読む前に要求の `started_at_ns` を基準にし、
			  `open` には読んだバイト列を `fileContent` で渡す。結果の編集が触るファイルは、そのとき `open` した内容か、読んだ時点の内容に当てて `new_content` を作り、同じバイト列から `base_hashes` を作る。
			  結果を返す前に、前パスの `st_mtime_ns` または `st_ctime_ns` が `started_at_ns` 以後になっていれば `BACKEND_RACE` を返す（ctime により、mtime を保った置き換えも検出する）。
			- 対象への書き込みを行う要求（`saveto` など）を送らない。
			"""
		satisfies: ["R-01", "F-01", "F-04", "F-06", "F-07"]
	}
	"D-03": {
		title: "編集の変換（`changes.ts`）"
		text:  "tsserver の `FileCodeEdits[]`（行・列、UTF-16）を、D-02 で決めた元の内容に当てて `new_content` にし、`base_hashes` を付ける。`isNewFile` が真のものは `creates` にする。"
		satisfies: ["R-02", "R-03", "R-04"]
	}
	"D-04": {
		title: "操作とプロジェクトの文脈（`operations.ts`）"
		text: """
			- プロジェクトの文脈: `--tsconfig`（複数可）が指定されればそれを、なければ `--root` の下の `tsconfig*.json` と `jsconfig*.json`（`node_modules` を除く）を探し、
			  見つかった各設定の文脈で、操作に関わるファイルの参照を集める。`projectInfo` の `configFileName` が期待の設定と違えば、続けずに止まる（`ENGINE_ERROR`、fail-closed）。標準の名前でない設定を tsserver に読ませる方法（外部プロジェクトとして開く、など）は iss-00012 で確かめ、結果を Epic に返す。
			  見つかった設定の一覧は doctor と要約の警告に出す。
			  複数の文脈の結果は、同じファイルへの編集が同じ最終の内容になるときだけ1つにまとめる（同じ編集は重ねない）。最終の内容が文脈によって違う、または移動・作成が食い違うときは、
			  正常なプランにせず、`conflicts` にファイルと文脈（tsconfig）を入れて返す（統合核は `PLAN_CONFLICT` で止め、プランを保存しない。F-08）。
			- rename-symbol: `navtree` で定義の位置を探し（F-02）、`rename`（`findInStrings: false`、`findInComments: false`）で位置を得る。要求は新しい名前を持たないので、各位置を `prefixText + 新しい名前 + suffixText` に置き換える編集を自分で作る。
			  計算の前に、同じ `navtree` で、宣言の場所（モジュールのトップレベル、またはクラスのメンバー）にすでに新しい名前の宣言があれば止まる（`NAME_CONFLICT`、F-09）。新しい名前が識別子として正しくなければ `INVALID_REQUEST`。
			- move-file: `getEditsForFileRename`（ディレクトリも可）。移動はファイルに展開する。移動先があれば F-03。
			- move-symbol: `getApplicableRefactors`（`triggerReason: "invoked"`、`includeInteractiveActions: true`、宣言の全体の範囲）で `Move to file` の action があることを、名前で確かめる（`isInteractive` の値では判定しない）。
			  `getEditsForRefactor` に `refactor: "Move to file"`、`action: "Move to file"`、`interactiveRefactorArguments: {targetFile}` を渡す。`isNewFile` が真なのに存在するファイルは `ENGINE_ERROR`。移動先に同名のトップレベルの宣言があれば F-05。
			"""
		satisfies: ["R-02", "R-03", "R-04", "F-02", "F-03", "F-05", "F-08", "F-09"]
	}
	"D-05": {
		title: "doctor と残りの検出"
		text:  "doctor は R-05 の項目を返す。rename-symbol の応答には旧シンボル名を、move-file の応答には旧相対パス（拡張子の有無の両方）を `leftover_patterns` として入れる。move-symbol では旧シンボル名も移動元のファイルも移動後に正しく使われ続け、どちらを入れても正しい行が残りとして出るので、`leftover_patterns` は空にする（2026-12-04 統括の判断）。"
		satisfies: ["R-05", "R-06"]
	}
	"D-06": {
		title: "テストの対象の typescript"
		text:  "fixture は一時ディレクトリに写し、境界の検証（R-01）を満たすため、typescript のパッケージをシンボリックリンクではなく写して `node_modules/typescript` に置く。対応範囲の両端として TS 5.1 の最新の修正版（5.1.x）と TS 6 の最新で回帰テストを回し、TS 5 の最新でも回す（写す版の用意の方法は iss-00011 で決める）。move-symbol は TS 5.1〜5.4 の `Move to file` の不具合（別のディレクトリの新しいファイルへの移動で相対 import を誤る、移動先に自分自身への import を足す）で壊れたコードを出すので、TS 5.5 以上を求め、5.1〜5.4 では tsserver を起動せずに `UNSUPPORTED_ENGINE`（details に必要な版）で止める。move-symbol の回帰テストは 5.5 の最新の修正版、TS 5 の最新、TS 6 の最新で回し、5.1.x では拒否を確かめる（2026-12-04 統括の判断）。"
		satisfies: ["R-01"]
	}
}

risks: [
	"TS 5 と TS 6 で `Move to file` の結果（import の並びなど）が違う（fixture の期待を版ごとに持つか、`tsc --noEmit` と意味の確認で判断する）",
	"tsserver の `navtree` だけでは、同名の宣言の区別が難しい場面がある（Issue で確かめ、必要なら `--line` の補助を足すかを統括に返す）",
	"標準の名前でない tsconfig の網羅の方法が確かめられていない（iss-00012）",
	"TypeScript 7 のネイティブ版の Move to file の対応は 2026-12 時点で未確認（Phase 2 で能力の確認を前提に別のバックエンドとして検討する）",
]
