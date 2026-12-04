package spec

// 設計（Epic）。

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
			解決と境界（R-01）、`package.json` の `version` からの版の判定（F-01）、子プロセスの起動、`Content-Length` の枠の protocol の読み書き、
			`configure`、`open`（関係するファイル）、要求と応答の対応（`request_seq`）、時間切れと終了。対象への書き込みを行う要求（`saveto` など）を送らない。
			"""
		satisfies: ["R-01", "F-01", "F-04"]
	}
	"D-03": {
		title: "編集の変換（`changes.ts`）"
		text:  "tsserver の `FileCodeEdits[]`（行・列、UTF-16）を、元のファイルの内容に当てて `new_content` にし、`base_hashes`（元のバイト列の SHA-256）を付ける。`fileName` が新しいファイルなら `creates` にする。"
		satisfies: ["R-02", "R-03", "R-04"]
	}
	"D-04": {
		title: "操作（`operations.ts`）"
		text: """
			- rename-symbol: `navtree` で定義の位置を探し（F-02）、`rename`（`findInStrings: false`、`findInComments: false`）の位置を編集にする。
			- move-file: `getEditsForFileRename`（ディレクトリも可）。移動はファイルに展開する。移動先があれば F-03。
			- move-symbol: `getApplicableRefactors` で `Move to file` を確かめ、`getEditsForRefactor` に `interactiveRefactorArguments: {targetFile}` を渡す。
			- `--tsconfig` が指定されたら、そのプロジェクトの文脈でファイルを開く。
			"""
		satisfies: ["R-02", "R-03", "R-04", "F-02", "F-03"]
	}
	"D-05": {
		title: "doctor と残りの検出"
		text:  "doctor は R-05 の項目を返す。各操作の応答に、旧相対パス（拡張子の有無の両方）と旧シンボル名を `leftover_patterns` として入れる。"
		satisfies: ["R-05", "R-06"]
	}
	"D-06": {
		title: "テストの対象の typescript"
		text:  "fixture は一時ディレクトリに写し、境界の検証（R-01）を満たすため、typescript のパッケージをシンボリックリンクではなく写して `node_modules/typescript` に置く。TS 5 と TS 6 の両方で回帰テストを回す方法（版を変えた写し）は iss-00011 で決める。"
		satisfies: ["R-01"]
	}
}

risks: [
	"TS 6 の `Move to file` の結果は、TS 5 と import の並びなどが違う（fixture の期待を版ごとに持つか、`tsc --noEmit` と意味の確認で判断する）",
	"tsserver の `navtree` だけでは、同名の宣言の区別が難しい場面がある（Issue で確かめ、必要なら `--line` の補助を足すかを統括に返す）",
]
