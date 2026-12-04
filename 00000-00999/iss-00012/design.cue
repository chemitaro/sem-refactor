package spec

// 設計（Issue）。契約の正本は epic-00004 の design.cue（D-02〜D-06）と epic-00002 の design.cue（D-02、D-03、D-09）。
// iss-00011 の design.cue の D-03（engine、tsserver）、D-04（tsconfig）、D-06（changes）、D-08（テストの仕組み）をそのまま使い、ここには足す部品と細部の決めだけを書く。

goals: [
	"move-file を、ファイルとディレクトリ、相対 import・別名・barrel・別の tsconfig の参照まで、TS 5.1.6・5.9.3・6.0.3 で正しく計算する",
	"複数の tsconfig の文脈の仕組みを、操作に依存しない部品（`contexts.ts`）にし、iss-00013 が rename-symbol と move-symbol に流用できるようにする",
	"文脈を1つずつ別の tsserver で計算し、黙った統合（tsserver の最初のものを採る動き）をせず、食い違いを `conflicts` で示す",
]

current: """
	main（b38d721）: `main.ts` は move-file と move-symbol に `UNSUPPORTED_TARGET`（`not_implemented`）を返す。`tsserver.ts` の要求の型は `configure`、`open`、`projectInfo`、`navtree`、`rename`、`exit` だけで、
	応答の本文がない応答を `configure` だけ許す。`changes.ts` の `SourceFiles` は UTF-8 のソースだけを読む。`tsconfig.ts` は探索、標準の設定、プラグインの判定（`tsc --showConfig`）を持つ。
	"""

target: """
	```text
	backends/typescript/src/
	  contexts.ts   文脈の選択、包みの用意と同値の確認、文脈ごとの tsserver の起動と停止、結果の突き合わせ（D-02、D-03）。操作に依存しない
	  movefile.ts   move-file（D-01、D-04、D-05）
	  paths.ts      移動の要求の検証、移動するファイルの列挙、移動先の存在の規則（D-01）
	  changes.ts    足す: 移動だけのファイルのハッシュ `hashFile`、tsserver のファイル名から root の相対への変換（rename.ts の `editsFromRename` の外の判定を共通にする）
	  tsserver.ts   足す: 要求 `openExternalProject`（本文のない応答を許す）と `getEditsForFileRename`
	  main.ts       move-file を movefile.ts へ振り分ける（move-symbol は not_implemented のまま）
	tests/
	  fixtures/typescript/move/            move-file の fixture
	  fixtures/typescript/expected/move-*/ ケースごとの期待（変わる・移るファイルだけ）
	  fixtures/typescript/engines/         足す: 文脈ごとに違う編集を返す偽の tsserver（D-06）
	  test_typescript_move.py              move-file の結合テスト（直接の起動と統合核から）
	```
	"""

design: {
	"D-01": {
		title: "移動の要求の検証、列挙、移動先の存在（paths.ts）"
		text: """
			`args.from`・`args.to` は統合核が正規化した `root` からの相対の POSIX 表記。tsserver を起動する前に、次の順で確かめる（どれも tsserver も `tsc` も起動しない）。
			1. 形: 絶対パス、成分の `..`・`.`・空を含むなら `INVALID_REQUEST`（`details.field`）。`from === to`、または `to` が `from` の下（`to` が `from + "/"` で始まる）なら `INVALID_REQUEST`（`details.field: "to"`）。
			   `from` か `to` の成分に `node_modules` があれば `UNSUPPORTED_TARGET`（`reason: "outside_project"`、`details.path`）。
			2. `from` を `fs.lstatSync`: ない・シンボリックリンク・通常のファイルでもディレクトリでもないなら `INVALID_REQUEST`（`details.field: "from"`）。実パスが `root` の中にない（途中のディレクトリのリンク）なら `INVALID_REQUEST`（`details.field: "from"`）。
			3. 列挙（ディレクトリ）: `from` の下を、リンクをたどらずに歩き、通常のファイルを `moves: [{from: <前の相対>, to: <to + 残りの部分>}]` にする（パスの順）。
			   通常のファイルでもディレクトリでもないもの（リンクを含む）があれば `UNSUPPORTED_TARGET`（`reason: "not_regular_file"`、`details.path`）。ファイルが1つもなければ `UNSUPPORTED_TARGET`（`reason: "empty_directory"`）。
			   ファイルのない下位のディレクトリ（空のディレクトリ）ごとに `{code: "EMPTY_DIRECTORY_NOT_MOVED", message, path}` の警告を作る。
			4. 移動先の存在（epic-00002 D-02 の規則。統合核の `fsrules.destination_exists` に合わせ、違うところは止める側に倒す。統合核も保存の前に確かめ直す）: `to` と、列挙した各 `moves[].to` について、
			   先のパスそのものに `lstat` で何か（種類を問わない）があれば存在する。途中の各階層は、ないかディレクトリ（リンクの先がディレクトリを含む）なら問題なく、ディレクトリでないものがあれば存在する。
			   ただし、ファイルの移動で、先と移動元のパスが違い、NFC にして小文字にすると同じで、先のパスそのものが移動元と同じファイル（`dev` と `ino` が同じ）なら、大文字・小文字だけの改名として存在しないとみなす。
			   ディレクトリの移動で、先のパスそのものが `from` と同じディレクトリ（`dev` と `ino` が同じ。大文字・小文字を区別しないファイルシステムでの大文字・小文字だけの改名）なら `UNSUPPORTED_TARGET`（`reason: "case_only_directory_rename"`。統合核は同じ要求を `PLAN_CONFLICT` で止める）。
			   存在すれば `DESTINATION_EXISTS`（`details.path`）。
			"""
		satisfies: ["F-01", "F-05"]
	}
	"D-02": {
		title: "文脈の選択と包み（contexts.ts の前半、操作に依存しない）"
		text: """
			- 選択 `selectContexts(root, explicit)`: `discoverConfigs(root, explicit)`（iss-00011）で `configs`（探索と指定の和）を得る。`explicit` があれば文脈はその正規化した値（指定の順、重複を除く）、なければ `configs` の全部（並べた順）。
			  `configs` のうち文脈でないものは、`{code: "TSCONFIG_NOT_SEARCHED", message: "References from <tsconfig> were not searched", path}` の警告にする（並べた順）。文脈が0なら `UNSUPPORTED_TARGET`（`reason: "no_tsconfig"`）。
			- 事前の停止（F-03）: `findPluginDeclarations(engine, root, configs)`（iss-00011。探索と指定の全部と、その references の先）が1件でも返せば、rename と同じく `UNSUPPORTED_TARGET`（`language_service_plugins` か `tsconfig_unverifiable`、`details.configs`）。tsserver を起動しない。
			- 一時ディレクトリ: `fs.mkdtempSync(join(os.tmpdir(), "sem-refactor-ts-"))` を1つ作る前に、`os.tmpdir()` の実パスが境界（`root` と、engine.ts の Git の最上位）の中なら `ENGINE_ERROR`（`reason: "temp_inside_root"`）。作った後も実パスで同じ確認をする。
			  操作の終わりに（成功・失敗とも、応答の前に）`fs.rmSync(dir, {recursive: true, force: true})` で消す。
			- 文脈の用意 `prepareContext(engine, root, tsconfig, tempDir, index)`:
			  - 名前が `tsconfig.json` か `jsconfig.json` なら、その絶対パスをそのまま使う（`projectConfig`）。
			  - それ以外は、`<tempDir>/ctx-<index>/tsconfig.json` に包み `{"extends": <元の設定の絶対パス>, "references": [...]}` を書く。`references` は、元の設定の `tsc --showConfig` の `references[].path` を元の設定のディレクトリから絶対パスにしたもの（ないなら鍵を書かない。`extends` は references を受け継がないため）。
			    既定の include の補い: 包みの `tsc --showConfig` が失敗し、元の設定の `--showConfig` の結果が `include` の鍵を持たず `files` を持つ（連鎖が `files`・`include` を持たず、既定の `**/*` を元の設定のディレクトリで解いた場合。typescript 6.0.3 で、包みでは既定の include が包みのディレクトリで解かれて入力なし（TS18003）になることを確かめた）ときだけ、
			    包みを `{"extends": ..., "references": ..., "files": [<元の設定の結果の files を元の設定のディレクトリから絶対パスにしたもの>]}` に書き直し、もう一度 `--showConfig` を動かして下の同値の確認をする（区切りのレビュー CP-1 の P2 から、2026-12-04）。
			  - 同値の確認（F-06）: 元の設定と包みの両方に `tsc --showConfig -p` を動かし（iss-00011 の `showConfig` を、結果の JSON を返す形で共有する）、包みが失敗したら、または次の比べ方で違えば `UNSUPPORTED_TARGET`（`reason: "tsconfig_context_mismatch"`、`details.tsconfig`、`details.key`）。
			    比べ方: 最上位の `files`、`include`、`exclude`、`references[].path` の各文字列は、それぞれの設定のディレクトリから絶対パスにして（すでに絶対ならそのまま）順に比べる。
			    `compilerOptions` の鍵の集合は同じであること。値は、`baseUrl`、`rootDir`、`rootDirs`、`typeRoots`、`outDir`、`outFile`、`declarationDir`、`tsBuildInfoFile`、`sourceRoot`、`mapRoot` の文字列（配列の要素を含む）は同じく絶対パスにして比べ、ほかの鍵（`paths` を含む）は JSON の値をそのまま比べる。
			    ほかの最上位の鍵は値をそのまま比べる。既定の include を補った包みも同じ比べ方で、元の設定の `files` と同じ一覧であることを確かめる。
			  - 包みの文脈で、元の設定のファイルの本文（コメントを含む生の文字列）に `"files"`、`"include"`、`"exclude"` のどれかがあれば、`{code: "TSCONFIG_NOT_UPDATED", message: "<tsconfig> is not updated for moved files", path: <元の設定>}` の警告を返す（TypeScript は最上位の設定、つまり包みの鍵だけを更新するため）。`${configDir}` を使う設定は、`paths` が絶対パスに展開される・`include` が包みで入力なしになる・パスの値が違う、のどれかでここで止まる（typescript 6.0.3 で確かめた）。
			"""
		satisfies: ["R-02", "F-03", "F-06", "R-04"]
	}
	"D-03": {
		title: "文脈ごとの計算と突き合わせ（contexts.ts の後半、操作に依存しない）"
		text: """
			- `runInContexts(engine, root, contexts, compute)`: 文脈を順に1つずつ、`TsServer.start(engine, root)`（iss-00011 の起動。configure を含む）→
			  `openExternalProject({projectFileName: <tempDir>/ctx-<index>/external, rootFiles: [{fileName: projectConfig}], options: {}})`（tsserver は名前が標準の設定を構成済みのプロジェクトにする）→
			  読み込みの確認（epic D-04 の fail-closed）: `projectInfo({file: projectConfig, projectFileName: projectConfig, needFileNameList: false})` の `configFileName` が `projectConfig` と等しい（iss-00011 の `equivalentConfig` で比べる）こと、`languageServiceDisabled` が真でないこと。
			  誤りの応答（プロジェクトがない）・違う名前は `ENGINE_ERROR`（`reason: "unexpected_project"`、`details.expected`、`details.actual`）、言語サービスが無効なら `ENGINE_ERROR`（`reason: "language_service_disabled"`、`details.tsconfig`）→
			  `compute(session, context)` → `stop()`（`finally`）。この確認の要求の形が3つの版で動くことは S-01 で実際の tsserver で確かめ、動かなければ実装を止めてタスク担当に返す。
			  1つの tsserver には1つの文脈だけを読ませる（`getEditsForFileRename` は読み込んだ全プロジェクトの結果を黙ってまとめるため。ファイルを `open` しないので、tsserver が開いたファイルの既定のプロジェクトを自動で読み込むことはない）。
			  ただし、文脈の設定が `references` を持てば、tsserver は参照先のプロジェクトも同じ tsserver に読み込み、文脈の中ではファイルごとに最初の結果を採る（`loadAncestorProjectTree`）。参照先の設定が探索で別の文脈にもなる既定の場合は、文脈どうしの突き合わせで食い違いが見つかる（risks）。
			  例外は止めてから投げ直し、残りの文脈を計算しない。
			- `tsserver.ts`: 要求の型に `openExternalProject`（成功の応答の本文は `true`。オブジェクトの本文を求めない扱いにする）と `getEditsForFileRename`（応答の本文は `FileCodeEdits[]`）を足す。`projectInfo` の引数に `projectFileName` を渡せるようにする。書き込みの要求は引き続き型で使えない。
			- 突き合わせ `mergeContextEdits(root, sources, results)`（純粋な関数。`results` は文脈ごとの `{tsconfig, files: FileCodeEdits[]}`）:
			  0. 包みのファイル自身（`<tempDir>/ctx-<index>/tsconfig.json`）への編集は捨てる（TypeScript が最上位の設定として包みの `files` などを更新するため。元の設定への影響は D-02 の `TSCONFIG_NOT_UPDATED` で示す）。
			  1. 各文脈の各 `fileName` を `root` からの相対にする（`path.relative`。`..` で始まる・絶対のまま・成分に `node_modules` を含むなら `UNSUPPORTED_TARGET`、`reason: "outside_project"`、`details.path`。rename.ts と共通の関数にする）。
			  2. 文脈ごとに、ファイルの編集を `sources.read(path)`（iss-00011 の読み方。ないファイル・リンク・UTF-8 でないなら `UNSUPPORTED_TARGET`。新しいファイルを作る編集もここで止まる）の本文に `applyEdits` で当て、最終の内容を得る。元と同じなら、その文脈はそのファイルに編集を出さなかったとみなす。
			  3. ファイルごとに、編集を出した文脈の最終の内容を集め、すべて同じなら1つの `edits` にする（同じ編集を重ねない）。2つ以上の違う内容があれば、そのファイルは `edits` に入れず、
			     `conflicts` に `{path, reason: "context_mismatch", contexts: [{tsconfigs: [<同じ内容を出した文脈>], sha256: <最終の内容の UTF-8 の SHA-256>}]}`（内容の種類ごと、最初に出た文脈の順）を入れる（F-02）。
			  4. 編集を出さない文脈は食い違いとみなさない（requirement の decisions）。
			  返すのは `{edits, base_hashes, conflicts}`（`edits` と `base_hashes` は iss-00011 の `buildEdits` と同じ形と順）。
			"""
		satisfies: ["R-02", "F-02", "F-06"]
	}
	"D-04": {
		title: "move-file（movefile.ts）"
		text: """
			1. D-01 の検証と列挙。2. `resolveEngine(root)`（iss-00011）。3. D-02 の選択と事前の停止。4. 一時ディレクトリを作り、各文脈を D-02 で用意する。
			5. D-03 の `runInContexts` で、各文脈に `getEditsForFileRename({oldFilePath: join(root, from), newFilePath: join(root, to)})`（ディレクトリも同じ要求）を送り、応答の本文を集める。応答の要素に `isNewFile` が真のものがあれば `ENGINE_ERROR`（`reason: "unexpected_new_file"`）。
			6. D-03 の突き合わせで `edits`、`base_hashes`、`conflicts` を得る。移動するファイルで `base_hashes` にまだないものは `hashFile(root, path)`（`O_RDONLY | O_NOFOLLOW | O_NONBLOCK` で開き、`fstat` が通常のファイル、全バイトの SHA-256。UTF-8 でなくてよい。読めなければ `UNSUPPORTED_TARGET`、`reason: "not_regular_file"`）で足す。
			7. プラン: `{edits, moves: <D-01 の列挙。ファイルなら [{from, to}]>, creates: [], deletes: [], base_hashes, warnings: <D-02 の TSCONFIG_NOT_SEARCHED、TSCONFIG_NOT_UPDATED、D-01 の EMPTY_DIRECTORY_NOT_MOVED の順>, conflicts, leftover_patterns: <D-05>, engine: {name: "tsserver", version}}`。
			8. 応答の前に、一時ディレクトリを消し（D-02）、すべての前パス（`edits[].path` と `moves[].from`）に `assertUnchanged`（iss-00011。mtime か ctime が `started_at_ns` 以後、消えた、で `BACKEND_RACE`）。
			tsserver が読むファイルの内容は、バックエンドが読んだバイト列と別に tsserver がディスクから読む。どちらも `started_at_ns` の後に読むので、前パスの変化は 8 の確認で見つかる（epic-00002 D-03 の保証の範囲）。
			"""
		satisfies: ["R-01", "F-04", "F-06", "R-04"]
	}
	"D-05": {
		title: "move-file の leftover_patterns"
		text: """
			旧パス `from` と新しいパス `to` から、同じ規則で語の列を作る `pathPatterns(p, isDirectory)`:
			- ファイル: `p`、拡張子を除いた `s`（最後の成分の最後の `.` から後を除く。`.d.ts` などの二重の拡張子は扱わない）、`s` の最後の2成分（成分が2つ以上のとき）。`s` の最後の成分が `index` なら、親のディレクトリ `d`（`.` でないとき）と、その最後の2成分も足す。
			- ディレクトリ: `p` と、その最後の2成分（成分が2つ以上のとき）。
			- 成分が1つだけの語は、前に `/` を付ける（`./old` や `@/old` に一致させ、`old` だけの広すぎる一致を避ける）。
			`leftover_patterns` は、旧パスの語のうち、新しいパスのどの語の部分文字列でもないもの（重複を除き、作った順）。新しいパスに含まれる語を除くのは、正しく更新された import の行が残りとして報告されるのを避けるため。
			"""
		satisfies: ["R-03"]
	}
	"D-06": {
		title: "テスト、fixture、偽のエンジン"
		text: """
			- vitest（`backends/typescript/test/`）: D-01 の形の検証と存在の規則（一時ディレクトリで）、D-02 の同値の比べ方（`--showConfig` の JSON を与える純粋な関数）、D-03 の突き合わせ（同じ内容の統合、違う内容の `conflicts`、編集のない文脈、外のパス）、D-05 の語の作り方。
			- fixture `tests/fixtures/typescript/move/`: package.json、`tsconfig.json`（`src` だけ。module `esnext`、moduleResolution `bundler`、target `es2022`、strict、noEmit、skipLibCheck、types `[]`、`paths: {"@/*": ["./src/*"]}`）、
			  `tsconfig.test.json`（`tsconfig.json` を extends し、`src` と `test` を含む）、`src/util.ts`（自身が `./shared/consts` を相対で import する）、`src/shared/consts.ts`、`src/index.ts`（barrel。`export * from "./util"` と `export { ... } from "./feature"`）、
			  `src/feature/index.ts` と `src/feature/widget.ts`（ディレクトリ名で import される）、`src/feature/logo.bin`（UTF-8 でないバイト列）、
			  `src/app.ts`（`./util`、`@/util`、`./feature` を import）、`test/util.test.ts`（`../src/util` と `@/util` を import し、`declare const vi: {mock(path: string): void}` の後に `vi.mock("../src/util")` を書く）。
			  空の下位ディレクトリの場合は、テストが写した後に `src/feature/empty/` を作る別のケースで確かめる（Git で空のディレクトリを持てないため）。
			  期待のファイルは `expected/move-file/`（`src/util.ts` → `src/lib/util.ts`）と `expected/move-dir/`（`src/feature` → `src/components/feature`）に、移動・変更の後の該当のファイルだけを置く。TS 5.1.6・5.9.3・6.0.3 で期待が違えば版ごとの期待を持つ。
			- 統合核からの結合（`tests/test_typescript_move.py`。iss-00011 の `typescript_support` を使う）: 3つの版で、fixture の写しに版を写し、`sem_refactor.cli.main(["move-file", "--root", <写し>, "--from", ..., "--to", ..., "--json"])` のプレビュー → 木の写し取りの比較（不変）→ `apply` → 期待との一致・旧パスがない・元のディレクトリがない → `tsc --noEmit -p tsconfig.test.json`（写した版の `lib/tsc.js`）が終了の状態0。
			  `SEM_REFACTOR_STATE_DIR` と `TMPDIR` はテストの一時ディレクトリに向け、プレビューの後に `TMPDIR` の下に `sem-refactor-ts-` で始まるものが残っていないこと、iss-00011 の pid を書く包みの tsserver の pid がないことを確かめる。
			- 直接の起動（`backend.mjs` に要求を渡す。6.0.3）: F-01、F-03、F-05、F-06（`${configDir}` を使う標準の名前でない設定、tsserver の pid のファイルがないこと）と F-04（移動だけのファイルを `os.utime` で mtime を戻して書き換える）。
			- 偽のエンジン `engines/contexts.js`（`lib/tsserver.js` として写す）: `configure`・`openExternalProject` に成功を返し、`projectInfo` には環境変数（テストが与える）に応じて正しい `configFileName`、違う `configFileName`、`languageServiceDisabled: true` のどれかを返し、`getEditsForFileRename` には、直前の `openExternalProject` の `rootFiles[0].fileName` の名前で決まる、同じファイルへの違う編集を返す（F-02 を統合核から確かめる。実際の tsserver で食い違いを確実に起こす設定は版に依存するため）。
			  統合核の結果は `PLAN_CONFLICT`（`details.conflicts[].backend.reason == "context_mismatch"`）で、`plans/` が増えない。同じ内容の統合（R-02）は、実際の tsserver で `tsconfig.json` と `tsconfig.test.json` が同じ `src/app.ts` の編集を出す fixture で確かめる。
			"""
		satisfies: ["R-01", "R-02", "R-03", "R-04", "F-02"]
	}
}

compatibility: """
	統合核との契約は変えない。rename-symbol の振る舞いは変えない（`showConfig` の共有と、外のパスの判定の共通化は、意味を変えないリファクタリング。iss-00011 のテストがそのまま通ること）。
	iss-00013 は `selectContexts`、`prepareContext`、`runInContexts`、`mergeContextEdits` をそのまま使える。rename-symbol に使うときは、`rename` 要求がファイルを `open` させ、tsserver が開いたファイルの既定のプロジェクト（最も近い `tsconfig.json`）を自動で読み込むため、
	1つの tsserver に1つの文脈という分離が崩れうる（`projectFileName` の指定と、開かずに済むかの確かめが要る）。この注意を report.md に残す。
	"""

risks: [
	"文脈ごとに tsserver を起動するので、設定の多い対象では時間がかかる（要求ごとの 100 秒の時間切れは iss-00011 のまま。統合核の `--timeout` で全体を延ばす）",
	"`references` を持つ文脈は、参照先のプロジェクトも同じ tsserver に読み込み、その中では tsserver の最初の結果が採られる。`--tsconfig` で親だけを選ぶと、参照先の結果との食い違いは見つからない（既定の探索では参照先も別の文脈になり突き合わせで見つかる。iss-00013 で rename に流用するときも同じ前提）",
	"包みは元の設定の `references` を絶対パスで写すが、`extends` で受け継がれない最上位の鍵がほかにあれば、同値の確認で止まる（fail-closed。止まりすぎるなら利用者が `--tsconfig` で文脈を選ぶ）",
	"編集を出さない文脈を食い違いとみなさないので、ある文脈では移動したファイルに解決されない import が、別の文脈の編集で書き換わることがある（tsserver の既定の動きと同じ。型検査とテストで見つける）",
	"`getEditsForFileRename` の import の並びや拡張子の扱いが版で違う（版ごとの期待で扱い、意味は `tsc --noEmit` で確かめる）",
	"leftover の語は部分文字列で探すので、旧パスの語を含む無関係な文字列も報告される（警告だけで、適用は止めない）",
]
