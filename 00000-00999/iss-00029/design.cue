package spec

// 設計（Issue）。親の epic-00026 design D-03 を具体化する。契約は epic-00002 design の D-02・D-03・D-09 に従い、D-03 への追加は D-03（この文書）に記録する。

goals: [
	"move-symbol が、残る参照を壊す計画を黙って出さない",
	"バンドルの import の検査が、出力の形（改行）に左右されない",
	"利用者の `--timeout` が、tsserver の要求の時間まで届く",
]

current: """
	- `movesymbol.ts` は `references` の結果のうち、`export … from` の再エクスポートだけを `verifyUpdatedReferences` で確かめる。barrel の `export *` と、それを通る import は確かめない。
	- `tsserver.ts` の `TsServer.start(engine, root, requestTimeoutMs = 100_000)` を、`contexts.ts` の `runInContexts` などが既定の値で呼ぶ。統合核（`backend.py` の `run_backend`）は締め切りで子プロセスの群れを止めるだけで、残り時間を渡さない。
	- `tests/test_typescript_backend.py::test_backend_bundle_only_imports_node_builtins` は1行向けの正規表現で `backend.mjs` の指定子を集める。
	"""

target: """
	- move-symbol は、編集の後に残る参照を、移動の後の内容で tsserver に診断させ、新しい型の誤りがあれば `MOVE_BREAKS_BARREL` で拒み、確かめられなければ `BARREL_NOT_VERIFIED` を出す。
	- 統合核は `SEM_REFACTOR_BACKEND_TIMEOUT_MS` を渡し、TS バックエンドは要求ごとの時間を締め切りから決める。
	- バンドルの指定子は vitest のテストが構文木で集める。
	"""

design: {
	"D-01": {
		title: "残る参照の検出（`movesymbol.ts`）"
		text: """
			- 集め方: 各文脈の `compute` の中で、今の `references` の結果から、ファイルが移動元とも移動先とも `equivalentConfig` で等しくない参照を、すべて「候補」として文脈ごとに覚える（`isDefinition` は問わない。今の `contextReferences`（再エクスポート）の扱いと `verifyUpdatedReferences` は変えない）。
			- 絞り込み: `runInContexts` の後、その文脈の `getEditsForRefactor` の編集（`files`）で、次のどちらかに当たる候補だけを「残る参照」とする。
			  (a) そのファイルに、その文脈の編集が1つもない（barrel だけを通して名前を使うファイル。名前空間の import の利用 `all.area` もここに入る）。
			  (b) 参照が import・export の宣言の中にあり（`contextStart`〜`contextEnd` の本文からコメントを除いて先頭が `import` か `export`）、その範囲と重なる編集（今の `verifyUpdatedReferences` と同じ重なりの判定）がない。
			  tsserver は、移動元を直接 import するファイルでは import 文を書き換え、本文の使用箇所は書き換えない。そうしたファイルは (a) にも (b) にも当たらないので、利用側が移動元を直接 import するだけの移動では検証をしない。名前付きの再エクスポートの barrel（symbol の fixture の `src/index.ts` の `export { barrelArea }`）から別名を import する宣言は、編集が及ばなければ (b) に当たり検証する（壊れなければ結果は変わらない）。どの文脈にも残る参照がなければ、検証をしない（今の計画のまま、tsserver を余分に起動しない）。
			  既知の限界: 同じファイルに、書き換わる直接の import と、barrel を通る名前空間の import の利用（`all.area`）の両方があると、(a) にも (b) にも当たらず検出しない（apply の後の `tsc --noEmit` で見つける）。
			- `mergeContextEdits` の結果に `conflicts` があるときは検証をしない（計画は統合核で `PLAN_CONFLICT` になる）。
			- 検証は D-02 の部品で、残る参照のある文脈ごとに行う。結果が「壊れる」なら `BackendError("MOVE_BREAKS_BARREL", …, {path, line, code, message, tsconfig})`（`path` は root からの相対で `/` 区切り、`line` は移動の後の内容の1始まりの行、`code` は TypeScript の診断の番号、`message` は診断の文）を投げる。最初に見つけた1件を返す（文脈の順、ファイルのパスの順、診断の位置の順）。
			- 「確かめられない」なら、そのファイルごとに警告 `{code: "BARREL_NOT_VERIFIED", message, path}` を計画の `warnings` に足す（同じパスは1つにまとめる）。
			- `assertUnchanged(root, …, startedAtNs)` は検証の後に今と同じく行う（`BACKEND_RACE` を弱めない）。
			"""
		satisfies: ["R-01", "F-01", "F-02"]
	}
	"D-02": {
		title: "移動の後の診断（新しい部品 `verifyRemainingReferences`、`contexts.ts` か新しいファイル）"
		text: """
			- 入力: engine、root、文脈（`Context`）、残る参照のあるファイルの絶対パスの一覧、移動の後の内容（`mergeContextEdits` の `edits` の `new_content` と `creates` の `content` を、root の絶対パスに対応づけたもの）。
			- 手順: 新しい `TsServer` を起動し（作業ディレクトリは今と同じ root）、`runInContexts` と同じく `openExternalProject` と `verifyContext` で文脈の構成済みのプロジェクトを作る。
			  1. 前: 各ファイルに `semanticDiagnosticsSync`（`file`、`projectFileName` は文脈の `projectConfig`、`includeLinePosition: false`）を送り、診断を集める。
			  2. 移動の後の内容を、`updateOpen` の `openFiles`（`file`、`fileContent`、`projectRootPath: root`）で tsserver の記憶にだけ与える。対象にも一時の場所にも書かない（F-03）。
			  3. 後: 同じファイルに同じ要求を送り、診断を集める。
			- 判定: ファイルごとに、後の診断から前の診断を、`(code, text)` の組の多重集合の差で引く（位置は編集でずれうるので比べない）。差に `category` が `error` のものがあれば「壊れる」。
			  ただし、移動先が新しいファイル（計画の `creates`）のときは、モジュールが見つからない診断（TS2307、TS2792）を差から除く。まだないディレクトリの下の新しいファイルは、`updateOpen` で内容を与えても tsserver のディレクトリの探索が見つけず、apply の後には解決する import に TS2307 が出るため（実装担当の実測、2026-12-04、TS 5.5.4・5.9.3・6.0.3 の symbol の fixture の `Circle` → `src/models/circle.ts`）。barrel の破損は、barrel のモジュールそのものは見つかるので、名前の誤り（TS2305、TS2614、TS2724、TS2339 など）として出て、この除外に当たらない。
			- 確かめられない: この部品の中の `BackendError` のうち、`ENGINE_ERROR` と `UNSUPPORTED_ENGINE`（要求の拒否、知らない命令、不正な応答、tsserver の終わり、`no_response`）は、その文脈の残る参照のファイルすべてを「確かめられない」にして返す。ほかの誤りはそのまま投げる。
			- 後片付け: `finally` で `session.stop()` する（応答の前に tsserver を残さない。今の `runInContexts` と同じ）。
			- この検証の session では `verifyIsolation` をしない。`updateOpen` は推論のプロジェクトやほかの構成済みのプロジェクトを読み込みうるが、この session からは診断の比較だけを使い、計画の編集は取らないため。プラグインは今の `assertConfigsWithoutPlugins`（発見したすべての設定）で事前に止めている。
			- `tsserver.ts` の `Args` と `ResponseBodies` に `updateOpen`（`server.protocol.UpdateOpenRequestArgs`、本文なしを受ける）と `semanticDiagnosticsSync`（`server.protocol.SemanticDiagnosticsSyncRequestArgs`、本文は診断の配列。配列でなければ `protocol` の誤り）を足す。
			"""
		satisfies: ["R-01", "F-01", "F-03"]
	}
	"D-03": {
		title: "要求ごとの時間と `SEM_REFACTOR_BACKEND_TIMEOUT_MS`（epic-00002 D-03 への追加）"
		text: """
			- 統合核（`backend.py` の `run_backend`）: 起動の直前に `max(1, ceil((deadline - time.monotonic()) * 1000))` を計算し、`subprocess.Popen` に `env={**os.environ, "SEM_REFACTOR_BACKEND_TIMEOUT_MS": str(値)}` を渡す（言語を問わない。Python のバックエンドは読まない）。要求の JSON、argv、プロトコルの版は変えない。
			- TS バックエンド: 新しい小さな部品（例 `deadline.ts`）が、起動の時（`main` の最初）に変数を読み、正の10進の整数（`/^[1-9][0-9]*$/`）なら `performance.now() + 値` を締め切りとする。ないか不正なら締め切りなし。
			- 要求ごとの時間: 締め切りがあれば `min(2_147_483_647, max(0, 締め切り - performance.now()) + 1000)` ミリ秒、なければ 100_000。`TsServer` は要求ごとにこの値で時計を張る（`TsServer.start` の引数の既定の 100_000 は、締め切りから計算した値に替える。テストが明示の値を渡す使い方は残す）。
			- `engineEnvironment()` は tsserver の子にこの変数を渡さない（`TSS_` と同じく除く）。
			- 時間切れは、CLI の締め切りが先に来るので統合核の `BACKEND_TIMEOUT` になる。直接の起動（CLI なし）で時間が来たときは、今と同じ `ENGINE_ERROR`（`no_response`）。
			"""
		satisfies: ["R-03", "F-02"]
	}
	"D-04": {
		title: "バンドルの指定子の検査（vitest）"
		text: """
			- `backends/typescript/test/` に、`typescript`（devDependencies の 6.0.3）の `ts.createSourceFile` で本文を読み、`ImportDeclaration` と `ExportDeclaration` の `moduleSpecifier`、`import(…)`（`SyntaxKind.ImportKeyword` を呼ぶ式）と `require(…)` の最初の引数の文字列を、木を歩いて集める関数を置く（テストの部品。バンドルには入れない）。
			- テスト: 1行と複数行の `import { a, b } from "fs"` で同じ指定子 `["fs"]` が出る、動的な import と require も集める、`../../src/sem_refactor/backends/typescript/backend.mjs` のすべての指定子が `node:` で始まり、空でない、複数行の import（`import {` の後に改行）の指定子が集めた中にある。
			- Python の `test_backend_bundle_only_imports_node_builtins` は消さずに残す（緩めない）。
			"""
		satisfies: ["R-02"]
	}
	"D-05": {
		title: "誤りと警告の表、文書"
		text: """
			- `src/sem_refactor/errors.py` の `ERROR_EXIT_CODES` に `"MOVE_BREAKS_BARREL": 3`、`backend.py` の `HINTS` に `MOVE_BREAKS_BARREL`（例: \"Update the imports that use the moved name through a barrel, or re-export it from the destination, then preview again.\"）を足す。これでバックエンドが返してよい code の行（epic-00002 D-09 の3・バックエンド）に加わる。
			- `docs/reference.md`: 誤りの表に `MOVE_BREAKS_BARREL`（3）、警告の表に `BARREL_NOT_VERIFIED` を足す。
			- README の既知の制限（今の 285〜299 行付近）: 「`export *` の barrel を通る参照はプレビューが成功しても壊れうる」を「壊れる参照は `MOVE_BREAKS_BARREL` で拒み、確かめられないと `BARREL_NOT_VERIFIED` を出す」に、「要求が 100 秒で切れる」を「要求の時間は `--timeout` に従う」に替え、「複数行の import の検査の範囲が限られる」の文を消す。e2e の印の付いた囲みには触れない。
			"""
		satisfies: ["R-04"]
	}
	"D-06": {
		title: "fixture と偽のエンジン"
		text: """
			- barrel の fixture: `tests/fixtures/typescript/` の下に、move-symbol 用の小さな fixture（例 `barrel/`）を足す。`src/shapes.ts`（移す関数）、`src/all.ts`（`export * from \"./shapes\";`）、`src/viaall.ts`（複数行の `import {\\n  area,\\n} from \"./all\";` を含む）、`src/nsall.ts`（`import * as all from \"./all\"; all.area(…)`）、移動先も出す barrel の場合を組む fixture（例 `src/both.ts` が `export * from \"./shapes\"; export * from \"./geometry\";` を出し、それだけを使うファイル）を、ケースごとに使い分けられるように置く（既存の fixture は変えない。テストが一時ディレクトリへ写して不要なファイルを消してよい）。
			- 応答しない tsserver: `tests/fixtures/typescript/engines/` に、`configure` 以外の要求に答えない（または指定の命令に答えない）偽の tsserver を足すか、`contexts.js` に mode を足す。診断の要求を拒む mode も足す（F-01 のテスト）。
			"""
		satisfies: ["R-01", "R-03", "F-01"]
	}
}

compatibility: "CLI・ChangePlan・バックエンドの JSON の形と版、argv は変えない。`SEM_REFACTOR_BACKEND_TIMEOUT_MS` は追加の入力で、ない場合は今の動き（100 秒）。新しいコード `MOVE_BREAKS_BARREL`（誤り、3）と `BARREL_NOT_VERIFIED`（警告）を足す。残る参照のない move-symbol と、rename-symbol・move-file の結果は変わらない。"

risks: [
	"検証の tsserver を1つ余分に起動するので、残る参照のある move-symbol は遅くなる: 残る参照は (a)・(b) に絞り、利用側が移動元を直接 import するだけの移動では起動しない。時間は `--timeout` に従う",
	"`updateOpen` で開いたファイルが別のプロジェクトを読み込み、診断が文脈の外の設定に左右される: 診断は `projectFileName` で文脈のプロジェクトに固定し、比較は前後の差だけを見る",
	"移動の前から型の誤りがあるファイル: 差だけを見るので、前からある誤りでは止まらない",
	"`semanticDiagnosticsSync` を知らない古い版: move-symbol は 5.5 以上なので知っている。知らなければ `BARREL_NOT_VERIFIED`",
	"iss-00027（`errors.py` に `BACKUP_CORRUPT`）、iss-00030（README）と同じファイルに触れる: PR の前に origin/main を merge して解消し、test_commands を通し直す",
]
