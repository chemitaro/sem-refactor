package spec

// 設計（Issue）。契約の正本は epic-00004 の design.cue（D-02〜D-06。2026-12-04 の D-05・D-06 の追記を含む）と epic-00002 の design.cue（D-02、D-03、D-09）。
// iss-00011 の design.cue の D-03（engine、tsserver）、D-04（tsconfig）、D-05（rename の位置と名前の規則）、D-06（changes）、D-08（テストの仕組み）と、
// iss-00012 の design.cue の D-01（paths）、D-02・D-03（contexts）、D-06（偽のエンジン）をそのまま使い、ここには足す部品と細部の決めだけを書く。

goals: [
	"move-symbol を、既存・新しいファイル（同じ・別のディレクトリ）、相対 import・別名・barrel・別の tsconfig の参照まで、TS 5.5.4・5.9.3・6.0.3 で正しく計算し、5.1〜5.4 では計算せずに止める",
	"rename-symbol を、iss-00012 の文脈の部品で、探索したすべての tsconfig の文脈で計算し、食い違いを `conflicts` で示す",
	"どの操作も `open` せずに `projectFileName` で文脈を指定し、計算の後に読み込まれたプロジェクトを確かめて、文脈が混ざらないことを fail-closed で保証する",
]

current: """
	main（1e7732b）: `main.ts` は move-symbol に `UNSUPPORTED_TARGET`（`not_implemented`）を返す。`rename.ts` は `defaultConfigFor` の標準の設定1つで、ファイルを `open`（`fileContent` 付き）して
	`projectInfo`・`navtree`・`rename` を送る。`contexts.ts` は `selectContexts`、`withContextDirectory`、`prepareContext`、`runInContexts`（`openExternalProject` と `projectInfo` による読み込みの確認）、
	`mergeContextEdits`（既存のファイルだけ）を持つ。`tsserver.ts` の要求の型は `configure`、`open`、`projectInfo`、`openExternalProject`、`getEditsForFileRename`、`navtree`、`rename`、`exit`。
	"""

target: """
	```text
	backends/typescript/src/
	  tsserver.ts    足す: 要求 selectionRange、getApplicableRefactors、getEditsForRefactor、synchronizeProjectList（D-01）
	  contexts.ts    足す: 文脈がファイルを含むか（contextContains）、計算の後の文脈の分離の確かめ（runInContexts の中）、mergeContextEdits の新しいファイル（creates）（D-02）
	  rename.ts      置き換え: 文脈の部品で計算し、open しない（D-03）
	  movesymbol.ts  新規: move-symbol（D-04）
	  main.ts        move-symbol を movesymbol.ts へ振り分ける
	backends/typescript/package.json   devDependencies に typescript-5.5: "npm:typescript@5.5.4"
	tests/
	  typescript_support.py             版の一覧に 5.5 を足す
	  fixtures/typescript/symbol/        move-symbol と複数の文脈の rename の fixture（D-05）
	  fixtures/typescript/expected/      ケースごとの期待（変わる・作られるファイルだけ。版で違えば版ごと）
	  fixtures/typescript/engines/contexts.js   足す: rename と move-symbol の要求への、文脈ごとに違う応答、synchronizeProjectList
	  test_typescript_symbol.py          move-symbol と複数の文脈の rename の結合テスト（直接の起動と統合核から）
	README.md                            TypeScript の move-symbol と rename-symbol の説明と制限（D-06）
	```
	"""

design: {
	"D-01": {
		title: "tsserver.ts の要求の型"
		text: """
			要求の型に足す（どれも応答の本文を持つ。書き込みの要求は引き続き型で使えない）:
			- `selectionRange`（`SelectionRangeRequestArgs`。本文は `SelectionRange[]`）
			- `getApplicableRefactors`（`GetApplicableRefactorsRequestArgs`。本文は `ApplicableRefactorInfo[]`）
			- `getEditsForRefactor`（`GetEditsForRefactorRequestArgs`。本文は `RefactorEditInfo`）
			- `references`（`FileLocationRequestArgs`。本文は `ReferencesResponseBody`。move-symbol の更新されない参照の下調べ、D-04 の e2）
			- `synchronizeProjectList`（公開の `ts.server.protocol` に型がない（typescript 6.0.3 の `typescript.d.ts` に `SynchronizeProjectListRequestArgs`・`ProjectFilesWithDiagnostics` がないことを実装担当が確かめた、2026-12-04）ので、`tsserver.ts` に必要最小限の構造型を置く。引数は `{knownProjects: []}`、本文は `{info?: {projectName: string, isInferred: boolean}}[]` として扱い、境界で形を検証する（配列でない、`info` の `projectName` が文字列でない・`isInferred` が真偽値でない要素があれば `ENGINE_ERROR`、`reason: "protocol"`）。TypeScript の内部の型定義は取り込まない）
			`open` の型は残してよいが、rename・move-file・move-symbol のどれも送らない（R-05）。`synchronizeProjectList` のほかの型は、開発の依存の typescript 6.0.3 の `ts.server.protocol` から、型だけを使う。
			"""
		satisfies: ["R-05"]
	}
	"D-02": {
		title: "contexts.ts の拡張（操作に依存しない）"
		text: """
			- `contextContains(session, context, absolutePath)`: `projectInfo({file: context.projectConfig, projectFileName: context.projectConfig, needFileNameList: true})` の `fileNames` に、
			  `absolutePath` と同じファイル（iss-00011 の `equivalentConfig` と同じ比べ方。大文字・小文字を区別しないファイルシステムを含む）があれば真。`fileNames` がなければ `ENGINE_ERROR`（`reason: "protocol"`）。
			- 文脈の分離（R-05）: `runInContexts` は、各文脈の `compute` が返った後、`stop()` の前に `synchronizeProjectList({knownProjects: []})` を送り、各要素の `info` を確かめる。
			  `info.isInferred` が真のもの、または `info.projectName` が、文脈の `projectConfig`、文脈の `externalProject`、許される参照先のどれでもないものがあれば、
			  `ENGINE_ERROR`（`reason: "context_mixed"`、`details.tsconfig`、`details.projects: [<余分なプロジェクトの名前>]`）を投げる（結果を使わない）。
			  許される参照先は、余分な構成済みのプロジェクトがあるときだけ求める: 文脈の元の設定（包みなら元の設定）から `tsc --showConfig`（iss-00011 の `showConfig`）の `references[].path` をたどり（推移的。`path` がディレクトリなら `tsconfig.json` を足す）、
			  得た設定の絶対パスと `equivalentConfig` で比べる。`showConfig` が失敗すれば許さない（fail-closed）。
			  この確かめは move-file にも効く（move-file はファイルを open しないので、今のテストはそのまま通る）。
			- `runInContexts` の `compute` は今の形（`(session, context) => Promise<FileCodeEdits[]>`）のまま。文脈がファイルを含まないときの省き方は、各操作の `compute` が `contextContains` で決め、空の配列を返す。
			- `mergeContextEdits(root, sources, results, newFiles = [])`: `newFiles` は、ディスクにないことを操作が確かめた、作ってよい root からの相対のパス（move-symbol の移動先）。
			  `newFiles` のパスへの編集は、`sources.read` で読まずに、空の文字列に `applyEdits` で当てた全文を最終の内容にする（空なら編集なし）。文脈どうしの比べ方と `conflicts` の形は既存のファイルと同じ。
			  一致した内容は `creates: [{path, content}]`（パスの順）にし、`base_hashes` には入れない。`newFiles` にないパスで、ないファイルへの編集は、今のとおり `sources.read` の誤り（`UNSUPPORTED_TARGET`）。
			  返すのは `{edits, creates, base_hashes, conflicts}`（move-file は `creates` を使わない）。
			"""
		satisfies: ["R-05", "F-03", "F-08", "R-01", "R-02"]
	}
	"D-03": {
		title: "rename-symbol の置き換え（rename.ts）"
		text: """
			1. 今の検証（`requestedFile`、`symbol` の形、`new_name` の識別子と旧名との違い、`node_modules` の下）はそのまま。
			2. `resolveEngine(root)`。`selectContexts(root, options.tsconfigs)`（iss-00012）で `configs`・`selected`・`warnings` を得て、`assertConfigsWithoutPlugins(engine, root, configs)`（F-06）。`defaultConfigFor` は使わない（ほかで使わなければ消す）。
			3. `withContextDirectory` の中で、`selected` の各設定を `prepareContext` で用意し、`runInContexts` の `compute` で、文脈ごとに:
			   a. `contextContains(session, context, file)` が偽なら空の配列を返す（その文脈は計算しない）。
			   b. `navtree({file, projectFileName: context.projectConfig})` → iss-00011 の `renameLocation`（`SYMBOL_NOT_FOUND`、`SYMBOL_AMBIGUOUS`、`UNSUPPORTED_TARGET`、`NAME_CONFLICT`）。
			   c. `rename({file, projectFileName: context.projectConfig, ...position, findInStrings: false, findInComments: false})`。`canRename` が偽なら今のとおり `UNSUPPORTED_TARGET`（`cannot_rename`）。
			   d. 位置の組（`SpanGroup`）ごとに、`relativeEditPath` で相対にし、`sources.read` の本文と iss-00011 の `renameEdits` で `TextEdit[]` にして、`{fileName: group.file, textChanges}` の配列で返す。
			   ファイルを `open` しない。
			4. どの文脈も宣言のファイルを含まなければ `UNSUPPORTED_TARGET`（`reason: "file_not_in_context"`、`details.file`、`details.tsconfigs: selected`）。
			5. `mergeContextEdits(root, sources, results)` で `edits`・`base_hashes`・`conflicts` を得る。
			6. プラン: `{edits, moves: [], creates: [], deletes: [], base_hashes, warnings: <selectContexts の TSCONFIG_NOT_SEARCHED>, conflicts, leftover_patterns: [oldName], engine}`。
			   包みの `TSCONFIG_NOT_UPDATED` は、改名ではファイルを移さないので出さない。
			7. 一時ディレクトリを消した後、`assertUnchanged(root, Object.keys(base_hashes), startedAtNs)`（F-05）。
			iss-00011 の `projectInfo` による標準の設定の確かめ（`unexpected_project`）は、iss-00012 の `runInContexts` の読み込みの確認に置き換わる。
			"""
		satisfies: ["R-02", "R-03", "R-04", "R-05", "F-03", "F-05", "F-06", "F-08"]
	}
	"D-04": {
		title: "move-symbol（movesymbol.ts）"
		text: """
			1. 要求の検証（tsserver も `tsc` も起動しない。F-07）:
			   - 形: `from`・`to` が絶対パス、成分の `..`・`.`・空を含めば `INVALID_REQUEST`（`details.field`）。成分に `node_modules` があれば `UNSUPPORTED_TARGET`（`reason: "outside_project"`、`details.path`）。
			   - 拡張子: `from`・`to` が `.ts`、`.tsx`、`.mts`、`.cts`、`.js`、`.jsx` のどれかで終わり、`.d.ts`・`.d.mts`・`.d.cts` で終わらないこと。違えば `INVALID_REQUEST`（`details.field`）。
			   - `symbol`: `.` を含まず、iss-00011 の `isIdentifier` を満たすこと。違えば `INVALID_REQUEST`（`details.field: "symbol"`）。
			   - `from`: `lstat` で通常のファイル（リンクでない）で、実パスが `root` の中。違えば `INVALID_REQUEST`（`details.field: "from"`）。
			   - `to`: `from` と同じ文字列、または `lstat` で `from` と同じファイル（`dev` と `ino`）なら `INVALID_REQUEST`（`details.field: "to"`）。
			     `lstat` で何かあれば、通常のファイル（リンクでない）で、実パスが `root` の中で、実パスの最後の成分が `to` の最後の成分と同じ（大文字・小文字の違いで別の名前のファイルに当たっていない）こと。違えば `INVALID_REQUEST`（`details.field: "to"`）。これを「既存の移動先」とする。
			     なければ、途中の各階層が、ないかディレクトリ（リンクの先がディレクトリを含む）であること。ディレクトリでないものがあれば `DESTINATION_EXISTS`（`details.path`。iss-00012 の paths.ts の存在の規則の途中の階層の部分を共有する）。これを「新しい移動先」とする。
			2. `resolveEngine(root)`。版（`engine.version` の主・副の番号）が 5.5 より前なら `UNSUPPORTED_ENGINE`（`reason: "move_symbol_version"`、`version`、`minimum: "5.5.0"`。F-04）。
			3. `selectContexts`、`assertConfigsWithoutPlugins`（F-06）、`withContextDirectory`、`prepareContext`（D-03 と同じ）。
			4. `runInContexts` の `compute`（文脈ごと。`file = join(root, from)`、`target = join(root, to)`、`projectFileName: context.projectConfig` をすべての要求に付ける）:
			   a. `contextContains(file)` が偽なら空の配列を返す。既存の移動先で `contextContains(target)` が偽なら `UNSUPPORTED_TARGET`（`reason: "target_not_in_context"`、`details.tsconfig`、`details.path: to`）。
			   b. `navtree(file)` のトップレベルの項目から、iss-00011 の `select`（`top` の種類。`SYMBOL_NOT_FOUND`、`SYMBOL_AMBIGUOUS`、import の別名は `UNSUPPORTED_TARGET` の `alias`）で項目を選ぶ。
			      `export default` の判定: tsserver の `kindModifiers` は `default` を出さない（5.5.4・5.9.3・6.0.3 で実装担当が確かめた、2026-12-04）ので、項目の `spans[0].start` から `nameSpan.start` までの本文（宣言の頭。修飾子、`function`・`class` などの語、デコレーター）から、
			      `/* */` と `//` のコメントを除いた文字列に、語としての `default`（`\\bdefault\\b`）があれば `UNSUPPORTED_TARGET`（`reason: "default_export"`）。デコレーターの引数の文字列などで誤って止まるのは許す（fail-closed）。
			      バックエンドのプロセスに typescript を読み込んではならない（epic-00004 の constraints）ので、`createSourceFile` などの構文解析は使わない。`nameSpan` がない、または `spans` が2つ以上（多重の宣言・宣言の併合）なら `UNSUPPORTED_TARGET`（`reason: "unsupported_declaration"`）。
			   c. 既存の移動先なら、`navtree(target)` のトップレベルの項目に、名前が `symbol` のもの（種類を問わず、import の別名を含む）があれば `DESTINATION_EXISTS`（`details.path: to`、`details.existing: {kind, line}`。F-01）。
			   d. 移動の範囲: `selectionRange({file, locations: [nameSpan.start]})` の最初の要素から `parent` をたどった連鎖で、`parent` を持たない範囲（ファイル全体）のすぐ内側の範囲を選ぶ。連鎖が2つ未満なら `UNSUPPORTED_TARGET`（`reason: "unsupported_declaration"`）。
			      `navtree` のほかのトップレベルの項目（import の別名を除く）の `spans[0]` がこの範囲に入れば `UNSUPPORTED_TARGET`（`reason: "multiple_declarations"`、`details.names`）。
			   e. `getApplicableRefactors({file, startLine, startOffset, endLine, endOffset, triggerReason: "invoked", includeInteractiveActions: true})` に、名前が `Move to file` の refactor と、その名前が `Move to file` で `notApplicableReason` のない action がなければ `UNSUPPORTED_TARGET`（`reason: "move_not_applicable"`）。`isInteractive` の値では判定しない（epic D-04）。
			   e2. 更新されない参照の下調べ: `references({file, ...nameSpan.start})` の各参照のうち、`isDefinition` が偽で、`contextStart`・`contextEnd` を持ち、その範囲の本文（宣言の全体）からコメントを除いた文字列が `export` で始まり、`from` の句（`\\bfrom\\s*["']`）を持つもの（直接の再エクスポート。Move to file が書き換えない形）で、
			      `from` と `to` でないファイルにあり、参照の範囲の本文がちょうど `symbol` のもの（別名、たとえば `barrelArea` は含まない）の、ファイルと範囲（`start`・`end`）を文脈ごとに覚える。
			      import の宣言（Move to file が移動元からの import を書き換える）、`from` のない `export { X }`（ローカルの名前の再エクスポート。移動元からの import が書き換われば正しい）、式の中の利用（`contextStart` を持たず、名前が変わらない）、
			      barrel から import する利用側（`import { X } from "./index"`）は対象にしない。barrel を通した `export { X } from "./index"` のように移動元でないモジュールからの直接の再エクスポートも止まるが、それは許す（fail-closed。README に書く）。
			      （5.5.4・6.0.3 で、`import { area } from`・`export { area } from`・`export { area as other } from` の `area` は `contextStart` を持ち、`area(1)` と `s.area(3)` は持たないこと、直接の再エクスポートのファイルは編集されないことをタスク担当が確かめた。
			      5.5.4・5.9.3・6.0.3 で、`export { barrelArea, Circle };` と、利用側の `import { Circle as BarrelCircle } from "./index"` の `Circle` も `contextStart` を持って返り、書き換えなくても型検査が通ることを実装担当が確かめた。2026-12-04）
			      `Move to file` は直接の再エクスポート（`export { area } from "./shapes"`）や名前空間の import（`s.area`）の参照を書き換えないことがあり（3つの版で直接の再エクスポートが残り、`tsc` が TS2614 を出すことを実装担当が確かめた、2026-12-04）、そのまま返すと壊れたコードになるため。
			   f. `getEditsForRefactor({同じ範囲, refactor: "Move to file", action: "Move to file", interactiveRefactorArguments: {targetFile: target}})`。本文に `notApplicableReason` があれば `UNSUPPORTED_TARGET`（`move_not_applicable`）。
			      既存のファイル（新しい移動先でないパス）への編集に `isNewFile` が真のものがあれば `ENGINE_ERROR`（`reason: "unexpected_new_file"`、`details.path`）。本文の `edits` を返す。
			5. どの文脈も `from` を含まなければ `UNSUPPORTED_TARGET`（`file_not_in_context`）。
			6. `mergeContextEdits(root, sources, results, 新しい移動先なら [to])`。文脈ごとに、e2 で覚えた各参照の範囲が、同じ文脈の `getEditsForRefactor` の同じファイルへの `textChanges` のどれかの範囲と重ならない（`change.start < ref.end` かつ `ref.start < change.end` を重なりとする。接するだけ、長さ0の挿入は重ならない）なら `UNSUPPORTED_TARGET`（`reason: "reference_not_updated"`、`details.path`、`details.line`。ファイル単位でなく参照ごとに確かめ、同じファイルのほかの文が書き換わっても書き換わらない参照を見逃さない。tsserver が書き換えない参照があり、適用すると型検査が落ちるため）。`conflicts` が空なら、`edits` に `from` があり、`edits` か `creates` に `to` があることを確かめ、なければ `ENGINE_ERROR`（`reason: "incomplete_move"`）。
			7. プラン: `{edits, moves: [], creates, deletes: [], base_hashes, warnings: <selectContexts の TSCONFIG_NOT_SEARCHED>（と、新しい移動先なら包みの文脈の TSCONFIG_NOT_UPDATED。TypeScript は新しいファイルを最上位の設定の files に足すことがあるため）, conflicts, leftover_patterns: [], engine}`。
			8. 一時ディレクトリを消した後、`assertUnchanged(root, Object.keys(base_hashes), startedAtNs)`（F-05）。統合核は `creates` の存在の規則を保存の前に確かめ直す。
			移動元が空に近くなっても消さない。`Move to file` が足す `export`（移動元に残る宣言を移動先が使う場合）と、移動先から移動元への import の循環は、tsserver の結果のまま返す（型検査は利用者が確かめる。README に書く）。
			"""
		satisfies: ["R-01", "R-03", "R-04", "F-01", "F-02", "F-04", "F-05", "F-06", "F-07", "F-08"]
	}
	"D-05": {
		title: "テスト、fixture、偽のエンジン"
		text: """
			- テスト用の typescript: `backends/typescript/package.json` の devDependencies に `"typescript-5.5": "npm:typescript@5.5.4"` を足し、ロックファイルを更新する。`tests/typescript_support.py` の版の一覧を `("5.1", "5.5", "5.9", "6.0")` にする（今の版ごとのテストは、その版を指名して使うので変わらない）。
			- fixture `tests/fixtures/typescript/symbol/`: package.json、`tsconfig.json`（`src` だけ。iss-00012 の move の fixture と同じ compilerOptions と `paths: {"@/*": ["./src/*"]}`）、`tsconfig.test.json`（`tsconfig.json` を extends し、`src` と `test`）、
			  `src/constants.ts`（`export const PI`）、`src/shapes.ts`（`./constants` を相対で import し、JSDoc 付きの `export function area`、`area` を使う `export class Circle`、`export const unit = 1, double = 2;`、`export default function describe`）、
			  `src/geometry.ts`（既存の移動先。別の宣言を持つ）、`src/index.ts`（barrel。`import { area as barrelArea, Circle } from "./shapes";` と `export { barrelArea, Circle };` の2文）、`src/app.ts`（`./shapes` と `@/shapes` から import し、`./index` から `barrelArea` を import）。
			  barrel の `area` に別名を付けるのは、短縮形の再エクスポート（`export { area }`）の改名で tsserver が `suffixText: " as area"` を返し、iss-00011 の `renameEdits` が `unexpected_rename_text` で止めるため（3つの版、両方の文脈で実装担当が確かめた、2026-12-04。iss-00011 のこの停止は変えない）。
			  import と export の2文にするのは、`Move to file` が直接の再エクスポート（`export { ... } from`）を書き換えないため（D-04 の e2。2文の形は3つの版の3ケースで `tsc` が通り、改名でも余分な `suffixText` が出ないことを実装担当が確かめた、2026-12-04）、
			  `test/shapes.test.ts`（`../src/shapes` と `@/shapes` から import）。具体の中身は実装担当が決め、期待のファイルは、`tsc --noEmit -p tsconfig.test.json` が通ることと、import が移動先を指すことを確かめてから置く。
			- 期待のファイル `expected/move-symbol-existing/`（`area` → `src/geometry.ts`）、`expected/move-symbol-new/`（`Circle` → `src/circle.ts`）、`expected/move-symbol-new-dir/`（`Circle` → `src/models/circle.ts`）、
			  `expected/rename-contexts/`（`src/shapes.ts` の `area` → `surface`。`Circle` のメンバーの `area` は変わらない）に、変わる・作られるファイルだけを置く。版で期待が違えば版ごとの期待を持つ。
			- 統合核からの結合（`tests/test_typescript_symbol.py`。iss-00011 の `typescript_support` を使う）: fixture の写しに版を写し、`sem_refactor.cli.main([...,"--json"])` のプレビュー → 木の写し取りの比較（不変）→ プランの `edits`・`creates`・`base_hashes`・`engine`・`leftover_patterns` → `apply` → 期待との一致 → `tsc --noEmit -p tsconfig.test.json`（写した版の `lib/tsc.js`）。
			  move-symbol の3ケースは 5.5・5.9・6.0、rename-contexts は 5.1・5.9・6.0。`SEM_REFACTOR_STATE_DIR` と `TMPDIR` はテストの一時ディレクトリに向け、プレビューの後に `TMPDIR` の下に `sem-refactor-ts-` で始まるものがないことを確かめる。
			- 直接の起動（`backend.mjs` に要求を渡す。6.0.3、版の誤りは 5.1.6）: F-01（同名の宣言、同名の import の別名）、F-02（ない名前、`unit`（複数の宣言）、`describe`（`export default`）、import の別名、テストが写した後に足す `src/reexport.ts`（`export { area } from "./shapes";`）がある状態の `area` の移動で `reference_not_updated`（`details.path: "src/reexport.ts"`））、F-04（5.1.6 で `UNSUPPORTED_ENGINE`、tsserver を起動しない）、
			  F-05（編集するファイルを `os.utime` で mtime を戻して書き換えると `BACKEND_RACE`）、F-06（プラグインの宣言で tsserver を起動しない）、F-07（要求の誤りの各場合。tsserver を起動しない）、F-08（`to` が `test/` の既存のファイルで `tsconfig.json` の文脈が移動元を含みそれを含まない場合の `target_not_in_context`、どの文脈にもないファイルの `file_not_in_context`）。
			  tsserver を起動しないことは、iss-00011 の pid を書く包みの tsserver で確かめる。
			- 偽のエンジン `engines/contexts.js` の拡張: `synchronizeProjectList` に、環境変数（テストが与える）に応じて、文脈のプロジェクトだけ、または余分なプロジェクトを含む一覧を返す。`projectInfo` の `needFileNameList` に、`openExternalProject` の設定に応じたファイルの一覧を返す。
			  `navtree`・`rename`・`selectionRange`・`getApplicableRefactors`・`getEditsForRefactor` に、直前の `openExternalProject` の設定の名前で決まる、同じファイル（または同じ新しいファイル）への違う結果を返す。
			  環境変数に応じて、`getEditsForRefactor` が既存のファイルの編集に `isNewFile: true` を付ける応答と、移動元の編集を含まない応答も返す（T-10 の `unexpected_new_file` と `incomplete_move`）。
			  統合核から、rename-symbol と move-symbol の食い違いが `PLAN_CONFLICT`（`details.conflicts[].backend.reason == "context_mismatch"`）で `plans/` が増えないこと（F-03）、余分なプロジェクトで `ENGINE_ERROR`（`context_mixed`）になることを確かめる。
			- vitest: `mergeContextEdits` の `newFiles`（同じ内容の統合で `creates` が1つ、違う内容で `conflicts`、空の全文は編集なし、`newFiles` にないないファイルは `UNSUPPORTED_TARGET`）、`contextContains` と分離の確かめの判定（純粋な部分）、
			  move-symbol の要求の検証と範囲の選び方（`selectionRange` の連鎖と `navtree` を与える純粋な関数）、版の比べ方。
			  実際の tsserver（devDependencies の typescript 6.0.3）で、`runInContexts` の `compute` が `open` を送ると `ENGINE_ERROR`（`context_mixed`）になること（R-05）。
			- 回帰: iss-00011 の rename-symbol のテストと iss-00012 の move-file のテストが通る（R-02 の受け入れの3つ目に挙げた3つの改め以外の期待を変えない。`missing` は `file_not_in_context` で、設定のない場合の `no_tsconfig` を足す。`linked_standard` は成功し、プラグインの印がないことを確かめる）。`test_move_symbol_is_not_implemented` は消し、move-symbol が `not_implemented` を返さないことを確かめるテストに置き換える。
			"""
		satisfies: ["R-01", "R-02", "R-03", "R-04", "R-05", "F-01", "F-02", "F-03", "F-04", "F-05", "F-06", "F-07", "F-08"]
	}
	"D-06": {
		title: "README"
		text: """
			README の `## 開発` の、Python の move-file などの説明の後に、TypeScript の段落を足す（日本語、今の書き方に合わせる）:
			rename-symbol と move-file と move-symbol は、探索したすべての tsconfig（`--tsconfig` で選べる）の文脈で計算し、結果が食い違えば `PLAN_CONFLICT` で止まること。
			move-symbol はトップレベルの1つの宣言（`export default` と、1つの文で複数の名前を宣言する文を除く）を既存・新しいファイルへ移し、対象の TypeScript が 5.5 以上であること（5.1〜5.4 は `UNSUPPORTED_ENGINE`）。
			そのシンボルの直接の再エクスポート（`export { x } from "..."`。移動元でない barrel からの再エクスポートを含む）があれば `UNSUPPORTED_TARGET`（`reference_not_updated`）で止まり、利用者が import と `from` のない export の2文に書き換えてから移すこと。移動先に同じ名前（そのシンボルの import を含む）があれば `DESTINATION_EXISTS`（import なら消してから移す）。`leftover_patterns` は出さない。移動元に残る宣言への `export` の追加や import の循環は tsserver の結果のままなので、適用後に型検査とテストで確かめること。
			"""
		satisfies: ["R-01"]
	}
}

compatibility: """
	統合核との契約は変えない。rename-symbol の振る舞いは、探索した設定がすべて文脈になること（別の tsconfig の参照も改名し、指定がないときの `TSCONFIG_NOT_SEARCHED` が出ない、食い違いで `PLAN_CONFLICT`）と、
	どの文脈も宣言のファイルを含まないときの誤り（iss-00011 の `ENGINE_ERROR` の `unexpected_project`、または `tsconfig.json` がなく別の設定だけがあるときの `no_tsconfig` から、`UNSUPPORTED_TARGET` の `file_not_in_context` へ）と、
	シンボリックリンクの標準の名前の設定（iss-00011 の `defaultConfigFor` は拾い、探索は拾わない）が文脈にもプラグインの判定にも入らなくなること（open しないので tsserver も読み込まず、プラグインは動かない）が変わる。改名の結果のソースは変わらない。
	move-file は、文脈の分離の確かめが加わるだけ（open しないので結果は変わらない）。
	"""

risks: [
	"文脈ごとに tsserver を起動するので、設定の多い対象では rename-symbol も時間がかかる（要求ごとの 100 秒の時間切れは iss-00011 のまま。統合核の `--timeout` で全体を延ばす）",
	"`references` を持つ文脈は、参照先のプロジェクトも同じ tsserver に読み込み、`rename` はそれらの位置をまとめる。参照先は分離の確かめで許すので、`--tsconfig` で親だけを選ぶと参照先との食い違いは見つからない（既定の探索では参照先も別の文脈になり、突き合わせで見つかる。iss-00012 と同じ前提）",
	"open しないので、tsserver はディスクの内容で計算する。`started_at_ns` の後の変化は `assertUnchanged` で見つかるが、計算と読み取りの間の変化で mtime と ctime の両方が `started_at_ns` より前になることはない（epic-00002 D-03 の保証の範囲）",
	"`Move to file` の import の並び、別名と相対の選び方、空行の数は版で違う（版ごとの期待で扱い、意味は `tsc --noEmit` で確かめる）",
	"移動先の同名の判定を import の別名にも広げたので、移動先がすでにそのシンボルを import している正しい移動も止まる（利用者は import を消してから移す。README に書く）",
	"5.5.4 の Move to file に、ここで確かめていない誤りが残っている可能性がある（fixture の `tsc --noEmit` で見える範囲だけを保証する）",
]
