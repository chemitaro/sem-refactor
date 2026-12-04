package spec

// 設計（Issue）。契約の正本は epic-00004 の design.cue（D-01〜D-06）と epic-00002 の design.cue（D-02、D-03、D-09）、iss-00007 の design.cue の D-02。
// ここには、それを `backends/typescript/` のモジュールに割り付けた構成と、契約が書いていない細部の決め（意味を変えない解釈）だけを書く。

goals: [
	"tsserver の解決・起動・対話・停止と、編集の変換・内容の一致を、iss-00012・iss-00013 がそのまま使える部品にする",
	"純粋な部分（要求の検証、枠の読み取り、位置の変換、シンボルの選択、識別子の判定、版の判定）を vitest の単体で、tsserver との結合を pytest の fixture で確かめる",
	"同梱の `backend.mjs` を、固定した esbuild の版で決定的にビルドし、CI でソースとの一致を確かめる",
]

current: """
	main（7ae5784）: `backends/typescript/` はない。`backend.py` の `_launch_typescript` は `Path(__file__).resolve().parent / "backends/typescript/backend.mjs"` を関数の中で組み、なければ `BACKEND_START_FAILED`（`not_installed`）。
	`tests/test_backend.py` の `("typescript", "node_only", "not_installed")` と `tests/test_doctor.py` の既定の登録のテストは、`backend.mjs` がないことに依存する。CI は Python だけを用意する。
	"""

target: """
	```text
	backends/typescript/
	  package.json        private、"type": "module"、packageManager（pnpm の版を固定）、engines.node ">=20"、scripts（build、check、typecheck、lint、test）
	                      devDependencies: typescript 6.0.3、esbuild、vitest、@biomejs/biome、@types/node（いずれも完全な版で固定）、
	                      typescript-5.1: "npm:typescript@5.1.6"、typescript-5.9: "npm:typescript@5.9.3"、typescript-6.0: "npm:typescript@6.0.3"（テスト用、D-08）
	  pnpm-lock.yaml、tsconfig.json（strict、noEmit、module NodeNext）、biome.json（ビルドの出力を対象外に）
	  src/
	    main.ts           入口: 標準入力を読み、要求を検証し、操作に振り分け、応答を1回だけ書き、終了の状態を決める（D-02）
	    request.ts        要求の検証と `started_at_ns` の正確な読み取り（D-02）
	    errors.ts         BackendError（code は epic D-09 のバックエンドの行だけ）
	    engine.ts         対象の typescript の解決・境界・版・Node.js の版の確認（D-03）
	    tsconfig.ts       設定の探索と、標準の設定の決定、プラグインの宣言の判定（D-04）
	    tsserver.ts       tsserver の子プロセス、Content-Length の枠、要求と応答の対応、停止（D-03）
	    changes.ts        位置の変換、編集の適用、base_hashes、内容の一致の確認（D-06）
	    rename.ts         rename-symbol（D-05）
	    doctor.ts         TypeScript の doctor の項目（D-07）
	  test/               vitest の単体テスト（*.test.ts）
	src/sem_refactor/backends/typescript/backend.mjs   ビルドの結果（Git で管理。`src/sem_refactor/backends/__init__.py` は作らない）
	tests/
	  typescript_support.py         Node.js とテスト用の typescript の版の用意・写し、fixture の写し、木の写し取り（D-08）
	  test_typescript_backend.py    backend.mjs を直接起動する結合テストと、CLI から通したテスト（D-08）
	  fixtures/typescript/          fixture と期待のファイル、テスト用の偽のエンジン（D-08）
	```
	"""

design: {
	"D-01": {
		title: "ソース・品質ゲート・ビルドと CI（epic D-01）"
		text: """
			- `pnpm run build` = esbuild で `src/main.ts` を `--bundle --platform=node --format=esm --target=node20 --legal-comments=none` で、`../../src/sem_refactor/backends/typescript/backend.mjs` に1ファイルで書く（ソースマップ、最小化、時刻・絶対パスの埋め込みなし。esbuild の版を固定し、macOS と Linux で同じバイト列になる）。
			  ビルドの結果の先頭に、生成物であることと再ビルドの手順を示す1行の注釈（`--banner:js`）を入れる。
			- `pnpm run check` = `tsc --noEmit`、`biome check`（ソースとテスト。ビルドの結果は対象外）、`vitest run` を順に行う。
			- `backend.mjs` は `node:` の接頭辞のついた Node.js の標準のモジュールだけを import する（protocol の型は `import type` で使い、esbuild が消す）。テスト（T-01）が、出力の import と require を調べて確かめる。
			- `backend.py` の変更は1つだけ: 同梱の場所をモジュールの変数 `TYPESCRIPT_BACKEND: Path`（今と同じパス）にし、`_launch_typescript` がそれを読む。テストは `monkeypatch.setattr(backend, "TYPESCRIPT_BACKEND", <ないパス>)` で `not_installed` を確かめる（今の `node_only` と doctor の既定の登録のテストをこれに合わせる）。
			- wheel: hatch はパッケージのディレクトリの Python でないファイルも入れるので、`pyproject.toml` は変えない。CI と test_commands で `uv build --wheel` の結果に `sem_refactor/backends/typescript/backend.mjs` があることを確かめる。
			- CI（`.github/workflows/ci.yml` の今のジョブに手順を足す。行列は変えない）: `actions/setup-node`（Node.js 24）、`pnpm/action-setup`（`package.json` の `packageManager` の版）、
			  `backends/typescript` で `pnpm install --frozen-lockfile`、`pnpm run check`、`pnpm run build` と `git diff --exit-code -- src/sem_refactor/backends/typescript/backend.mjs`、wheel の確認、その後に今の Python の手順（pytest は Node.js のある `PATH` で動く）。
			  action の版は、その時点の最新の主版を `gh api` で確かめて使う。GitHub Actions は環境変数 `CI=true` を与える（D-08 の飛ばさない条件）。
			"""
		satisfies: ["R-05"]
	}
	"D-02": {
		title: "入口、要求の検証、応答（main.ts、request.ts、errors.ts）"
		text: """
			- 標準入力を EOF まで読み、UTF-8（不正な列は誤り）で読み、`JSON.parse` する。読めない、オブジェクトでないときは `INVALID_REQUEST`。
			- 要求の形（epic-00002 D-03）: 鍵はちょうど `protocol`、`operation`、`root`、`args`、`options`、`started_at_ns`。`protocol` は `"sem-refactor.backend/v1"`、`operation` は `move-file`、`move-symbol`、`rename-symbol`、`doctor` のどれか、
			  `root` は絶対パスの文字列で、`fs.realpathSync(root) === root` かつディレクトリ。`args` は操作ごとの鍵ちょうど（rename-symbol `{file, symbol, new_name}` は空でない文字列、doctor `{}`、move-file `{from, to}`、move-symbol `{from, symbol, to}`）。
			  `options` はオブジェクトで、鍵は `tsconfigs`（空でない文字列のリスト）だけを許す。違えば `INVALID_REQUEST`（`details.field`）。
			- `started_at_ns`: `JSON.parse` の数は 2^53 を超えると精度を失うので、元の文字列から、最上位のオブジェクトの鍵 `"started_at_ns"` に続く10進の整数の字句（正規表現 `"started_at_ns"\\s*:\\s*(\\d+)\\s*[,}]` がちょうど1回一致すること、かつ `JSON.parse` の値が `Number.isInteger` で 0 以上であること。小数・指数・負は一致しない）を `BigInt` で読む。満たさなければ `INVALID_REQUEST`。
			- move-file と move-symbol は、要求の検証を通った後に `UNSUPPORTED_TARGET`（`details.reason: "not_implemented"`）を返す（iss-00012、iss-00013 が置き換える）。
			- 応答: 成功 `{protocol, ok: true, plan}`（doctor は `{protocol, ok: true, checks}`）、失敗 `{protocol, ok: false, error: {code, message, details}}`。鍵はこれだけ。
			  `BackendError(code, message, details)` の code は epic D-09 のバックエンドの行（`SYMBOL_NOT_FOUND`、`SYMBOL_AMBIGUOUS`、`DESTINATION_EXISTS`、`NAME_CONFLICT`、`UNSUPPORTED_SYNTAX`、`UNSUPPORTED_TARGET`、`INVALID_REQUEST`、`UNSUPPORTED_ENGINE`、`ENGINE_ERROR`、`BACKEND_RACE`）の型に限る。
			  予期しない例外は `ENGINE_ERROR`（`message` に例外の文、スタックは標準エラーへ）。
			- 順序: 操作の処理が終わったら（成功・失敗とも）、`finally` で tsserver を止めて（D-03 の停止）から、応答の JSON に改行を付けて標準出力に1回だけ書き、書き終わり（`write` の callback）を待ってから、成功は終了の状態0、失敗は1で終わる（`process.exitCode` を設定し、`process.exit` で出力を切らない）。
			- 標準出力には応答だけを書く（ほかの出力は標準エラー）。
			"""
		satisfies: ["F-07", "F-03", "R-01"]
	}
	"D-03": {
		title: "エンジンの解決・境界・版と、tsserver の対話（engine.ts、tsserver.ts）"
		text: """
			解決（`resolveEngine(root) -> {tsserverPath, packageDir, version}`。doctor と操作が共有する）:
			1. Node.js の版: `process.versions.node` の主版が 20 未満なら `UNSUPPORTED_ENGINE`（`reason: "node_version"`、`details.node`）。
			2. `createRequire(path.join(root, "package.json")).resolve("typescript/lib/tsserver.js")`。`MODULE_NOT_FOUND` なら、`resolve("typescript/package.json")` も試し、
			   それも見つからなければ `UNSUPPORTED_ENGINE`（`reason: "not_found"`）、`package.json` は見つかり `lib/tsserver.js` だけがないなら `reason: "tsserver_missing"`。
			3. 実パス（`fs.realpathSync`）が、境界のディレクトリ（`root`、または `git -C <root> rev-parse --show-toplevel` が成功すればその実パス。`GIT_DIR`・`GIT_WORK_TREE` を外した環境で、失敗は Git でないとみなす）の中になければ `UNSUPPORTED_ENGINE`（`reason: "outside_root"`、`details.path`）。
			4. `packageDir` = `tsserver.js` の実パスの `../..`。その `package.json` の `name` が `typescript` で、`version` が `^\\d+\\.\\d+\\.\\d+` で始まり、(主, 副) が (5,1) 以上 (7,0) 未満であること。読めない・合わなければ `UNSUPPORTED_ENGINE`（`reason: "version"`、`details.version`）。
			   `lib/tsserver.js` が通常のファイルとして実在しない（`@typescript/typescript6` のようなパッケージ）ときも `reason: "tsserver_missing"`。
			起動（`TsServer.start(engine, root)`）:
			- `child_process.spawn(process.execPath, [tsserverPath, "--disableAutomaticTypingAcquisition", "--suppressDiagnosticEvents", "--noGetErrOnBackgroundUpdate", "--locale", "en"], {cwd: root, env: <TSS_ で始まる変数を除いた process.env>, stdio: ["pipe", "pipe", "pipe"]})`。
			  ログ・トレース・プラグインの引数（`--logFile`、`--traceDirectory`、`--globalPlugins`、`--pluginProbeLocations`、`--allowLocalPluginLoads`、`--cancellationPipeName`、`--useNodeIpc`）は渡さない。標準エラーは末尾 4000 文字だけをためる。
			- 起動の直後に `configure`（`{preferences: {providePrefixAndSuffixTextForRename: true, allowTextChangesInNewFiles: true}}`）を送り、応答を待つ。
			枠と対話:
			- 要求は `{seq, type: "request", command, arguments}` の JSON に `\\n` を付けて標準入力へ書く。`seq` は1からの連番。
			- 標準出力はバイトのバッファーとして読み、`Content-Length: N` の見出しの行（`\\r\\n` 区切り）と空行の後の N バイトを1つの電文として UTF-8 で読み `JSON.parse` する（N は本文の後の改行を含むバイト数。分割された・複数がまとまった・多バイト文字が分かれたチャンクを扱う）。見出しが読めないときは `ENGINE_ERROR`（`reason: "protocol"`）。
			- `type: "response"` は `request_seq` で待っている要求に対応させる。`type: "event"` は捨てる。
			- 応答を返さない要求は `open` と `exit` だけ（protocol の型で応答の型がない）。それ以外（`configure`、`projectInfo`、`navtree`、`rename`）は応答を待つ。
			- 応答の `success` が偽: `message` が `Unrecognized JSON command` で始まれば `UNSUPPORTED_ENGINE`（`reason: "unsupported_command"`、`details.command`）、それ以外は `ENGINE_ERROR`（`details.command`、`details.message`）。
			- 子が終わった（`exit`）・標準出力が閉じた・`spawn` が失敗したときは、待っている要求をすべて `ENGINE_ERROR`（`reason: "exited"`、`details.exit_code`、`details.signal`、`details.stderr_tail`）で失敗させる。
			- 書き込みの要求（`saveto`、`reload` など）は型で使えないようにし、送らない。
			- 応答を待つ要求は、送ってから既定 100 秒（`TsServer` の生成の引数で変えられ、vitest が短くする。本番の入口は既定を使い、環境変数では変えない）応答がなければ `ENGINE_ERROR`（`reason: "no_response"`、`details.command`）。
			停止（`stop()`。何度呼んでもよい）: `exit` を送り、子の `exit` を最大 2 秒待ち、終わらなければ `SIGKILL` を送り、`exit` を待つ。子が自分で作った子孫はない（自動の型の取得を止めているため）。
			"""
		satisfies: ["R-01", "F-01", "F-03"]
	}
	"D-04": {
		title: "設定の探索、標準の設定、プラグインの宣言（tsconfig.ts）"
		text: """
			- 探索 `discoverConfigs(root, explicit)`: `root` の下を、シンボリックリンクのディレクトリをたどらず、`node_modules` と `.git` に入らずに歩き、名前が `tsconfig*.json` か `jsconfig*.json` の通常のファイルを集める（`root` からの相対の POSIX 表記、並べたもの）。
			  `options.tsconfigs` の各値は、`root` からの相対（または `root` の中の絶対パス）に正規化し、`..` を含む・`root` の外・通常のファイルでないものは `INVALID_REQUEST`（`details.tsconfig`）。指定はリストの先頭に足す（重複を除く）。
			- 標準の設定 `defaultConfigFor(root, file)`: `file` のディレクトリから `root` まで（`root` を含む）上へたどり、各ディレクトリで `tsconfig.json`、次に `jsconfig.json` を見て、最初に通常のファイルとして在るもの。なければ `UNSUPPORTED_TARGET`（`reason: "no_tsconfig"`）。
			  `options.tsconfigs` が与えられ、その中に標準の設定がないときは `UNSUPPORTED_TARGET`（`reason: "tsconfig_context_not_supported"`、`details.tsconfigs`。複数・標準の名前でない文脈は iss-00012）。
			- プラグイン `findPluginDeclarations(engine, root, configs) -> [{tsconfig, plugins: [name], verified: bool}]`: バックエンドのプロセスには typescript を読み込まない。各設定（探索の全部）について、
			  `spawn(process.execPath, [packageDir/lib/tsc.js, "--showConfig", "-p", <設定の絶対パス>], {cwd: root, env: D-03 と同じ})` を動かし（標準出力をためる。1つあたり 60 秒で止め、止めたら失敗とみなす）、
			  終了の状態0で標準出力が JSON なら、`compilerOptions.plugins` が空でないとき `{verified: true}` で集め、`references` の各 `path`（設定のディレクトリからの相対。ディレクトリなら `tsconfig.json` を足す）も、まだ見ていなければ同じく調べる（`root` の外を指す参照も読むだけで調べる）。
			  失敗（0でない終了、JSON でない、60 秒の時間切れ。入力のない設定の TS18003、未知の compiler option の TS5023 など）したときは、理由を問わず（本文の字句では判定しない）、判定できない設定として `{tsconfig, plugins: [], verified: false, error: <tsc の出力の最初の行>}` で集める。存在しない設定は飛ばす（tsserver も読めない）。
			  `tsc.js --showConfig` はプラグインを読み込まず、何も書かない（typescript 6.0.3 で確かめた。テスト T-05 で印のファイルがないことを確かめる）。
			  `verified: true` の宣言が1件でもあれば、rename-symbol は tsserver を起動せずに `UNSUPPORTED_TARGET`（`reason: "language_service_plugins"`、`details.configs`）。なく、判定できない設定があれば `UNSUPPORTED_TARGET`（`reason: "tsconfig_unverifiable"`、`details.configs`、`hint` は統合核のもの）。doctor はどちらも warning にする（D-07）。
			- tsserver の `projectInfo` の `configFileName` は、`root` を足した標準の設定の絶対パスと比べ（大文字・小文字を区別しないファイルシステムでは畳んで比べる）、違えば `ENGINE_ERROR`（`reason: "unexpected_project"`、`details.expected`、`details.actual`。epic D-04 の fail-closed）。
			"""
		satisfies: ["F-05", "F-02", "R-03"]
	}
	"D-05": {
		title: "rename-symbol（rename.ts）"
		text: """
			1. 引数: `args.file` は `root` からの相対（統合核が正規化済み）で、`fs.lstatSync` が通常のファイル（シンボリックリンクでない）。ない・シンボリックリンク・通常でないなら `INVALID_REQUEST`（`details.field: "file"`）。tsserver が返したほかのファイルの読み取りの誤りは D-06 の `UNSUPPORTED_TARGET`。
			   `args.symbol` は `Name` か `Owner.member`（`.` で分けて1つか2つの空でない部分。ほかは `INVALID_REQUEST`）。
			   `args.new_name` は識別子: `/^[\\p{ID_Start}$_][\\p{ID_Continue}$\\u200C\\u200D]*$/u` に合い、ECMAScript の予約語（`break`〜`yield`、`await`、`enum`、`implements`、`interface`、`let`、`package`、`private`、`protected`、`public`、`static`、`null`、`true`、`false`）でなく、旧名と違う。違えば `INVALID_REQUEST`（F-06）。
			2. エンジンを解決し（D-03）、標準の設定を決め（D-04）、プラグインを調べる（D-04）。ここまでは tsserver を起動しない。
			3. tsserver を起動し、`configure`、`open`（`{file: <root と file を join した絶対パス>, fileContent: <読んだバイト列の UTF-8>, projectRootPath: root}`。ファイルは D-06 の読み方で読む）、`projectInfo`（`{file, needFileNameList: false}`）で設定を確かめる（D-04）。
			4. `navtree`（`{file}`）の根の `childItems` から選ぶ:
			   - `Name`: 種類が `class`、`interface`、`type`、`enum`、`function`、`const`、`let`、`var`、`module` で `text` が Name の項目。
			   - `Owner.member`: 根の子で種類が `class`、`interface`、`enum` で `text` が Owner の項目（1つでなければ、0なら `SYMBOL_NOT_FOUND`、2つ以上なら `SYMBOL_AMBIGUOUS`）の `childItems` のうち、種類が `method`、`property`、`getter`、`setter`、`enum member` で `text` が member の項目。
			   - 候補が0: 同じ名前の `alias`（import・export の別名）があれば `UNSUPPORTED_TARGET`（`reason: "alias"`）、なければ `SYMBOL_NOT_FOUND`。member が `constructor` なら `UNSUPPORTED_TARGET`。
			   - 候補が2つ以上: すべてが同じ名前の `getter` と `setter` の組なら最初の1つ。それ以外は `SYMBOL_AMBIGUOUS`（`details.candidates: [{kind, kindModifiers, line}]`、`line` は `spans[0].start.line`）。重ねた宣言（関数の多重定義など）は tsserver が1つの項目にまとめる。
			   - 位置は選んだ項目の `nameSpan.start`（なければ `UNSUPPORTED_TARGET`、`reason: "no_name_span"`）。
			5. 衝突（F-06）: `Name` なら根の子の全項目（種類を問わない。`alias` を含む）、`Owner.member` なら Owner の `childItems` の全項目に、`text` が新しい名前のものがあれば `NAME_CONFLICT`（`details.existing: {kind, line}`）。
			6. `rename`（`{file, line, offset, findInStrings: false, findInComments: false}`）: `info.canRename` が偽なら `UNSUPPORTED_TARGET`（`reason: "cannot_rename"`、`details.message` に `localizedErrorMessage`）。
			   `locs` の各 `file` を `root` からの相対にし（`path.relative`。`..` で始まる・絶対パスのまま・成分に `node_modules` を含むなら `UNSUPPORTED_TARGET`（`reason: "outside_project"`、`details.path`））、各 `loc` を `{start, end, newText: (prefixText ?? "") + new_name + (suffixText ?? "")}` の編集にする。
			   短縮のプロパティの補正（`Name` の改名だけ）: tsserver 5.1.6・5.9.3・6.0.3 は、import したクラスを値に使う短縮のプロパティ `{ Old }` の位置に、`prefixText` なし・`suffixText: ": Old"` を返し、そのままでは `{ New: Old }`（プロパティ名が変わり、値が消えた旧名を指す）になって型検査に通らない（実装担当が3つの版で再現）。
			   トップレベルの宣言の改名は値の束縛の改名で、短縮のプロパティではプロパティ名を保ち値の側を変えるのが正しいので、次の条件をすべて満たす位置だけを `newText: Old + ": " + new_name` に補正する: 改名が `Name`、`prefixText` が空かない、`suffixText` がちょうど `": " + Old`、その位置の元の本文がちょうど `Old`。
			   `Name` の改名で、それ以外の空でない `suffixText` が来たときは `UNSUPPORTED_TARGET`（`reason: "unexpected_rename_text"`、`details.path`、`details.line`、`details.suffix_text`）で止まる。`prefixText`（`Old: ` や `Old as ` など）はそのまま使う。`Owner.member` の改名ではプロパティ名を変えるのが目的なので、tsserver の出力を補正せずに使う（`{ newMember: member }` が正しい）。
			7. 編集を D-06 で ChangePlan にする。`moves`、`creates`、`deletes`、`conflicts` は空。`warnings`: 探索した設定のうち標準の設定でないものごとに `{code: "TSCONFIG_NOT_SEARCHED", message: "References from <tsconfig> were not searched", path: <tsconfig>}`（D-04。並べた順）。
			   `leftover_patterns: [旧名]`（`Owner.member` なら member。R-04）。`engine: {name: "tsserver", version}`。
			"""
		satisfies: ["R-02", "R-04", "F-02", "F-06"]
	}
	"D-06": {
		title: "編集の変換と内容の一致（changes.ts、epic D-02・D-03）"
		text: """
			- 読み方 `readSource(root, rel)`: `fs.openSync(<root/rel>, O_RDONLY | O_NOFOLLOW)` で開き、`fstat` が通常のファイルであることを確かめ、全バイトを読む。シンボリックリンク・通常でない・読めないなら `UNSUPPORTED_TARGET`（`reason: "not_regular_file"`、`details.path`）。
			  `TextDecoder("utf-8", {fatal: true, ignoreBOM: true})` で読む（BOM を本文に残す）。読めなければ `UNSUPPORTED_TARGET`（`reason: "not_utf8"`）。同じ `rel` は1回だけ読み、そのバイト列を `open` の `fileContent`、編集、`base_hashes` に共通に使う。
			- BOM: 本文が `\\uFEFF` で始まるとき、tsserver の位置は BOM を除いた本文の上にあるので、位置の変換は BOM の後の本文で行い、結果の先頭に BOM を戻す（`open` の `fileContent` には BOM を除いた本文を渡す）。
			- 位置の変換 `toOffset(text, {line, offset})`: 行の始まりは TypeScript の `computeLineStarts` と同じく `\\r\\n`、`\\r`、`\\n`、`\\u2028`、`\\u2029` の後。`offset` は行の始まりからの UTF-16 の単位で1から。行・列が本文の外なら `ENGINE_ERROR`（`reason: "bad_location"`）。
			- 適用 `applyEdits(text, edits)`: 同じファイルの編集を開始の位置で並べ、完全に同じ範囲と文字の重複は1つにし、重なる範囲（隣接は可）があれば `ENGINE_ERROR`（`reason: "overlapping_edits"`）。後ろから当てる。結果が元と同じファイルは `edits` に入れない。
			- ChangePlan: `edits` はパスの順に `{path, new_content}`、`base_hashes[path] = "sha256:" + <読んだバイト列の SHA-256 の16進>`。
			- 内容の一致（F-04）: 応答を返す直前に、各前パスを `fs.lstatSync(p, {bigint: true})` で調べ、`mtimeNs >= started_at_ns` か `ctimeNs >= started_at_ns` なら `BACKEND_RACE`（`details.path`）。消えていても `BACKEND_RACE`。
			"""
		satisfies: ["R-02", "F-04"]
	}
	"D-07": {
		title: "TypeScript の doctor（doctor.ts）"
		text: """
			`checks` は次の順の4項目（各 `{id, status, message, hint?}`。`hint` は error と warning のときだけ）。tsserver は起動せず、対象に書かない。
			1. `node`: 主版が 20 以上なら ok（`message: "Node.js v<版>"`）、未満なら error（`hint: "Install Node.js 20 or later."`）。
			2. `tsserver`: D-03 の解決が通れば ok（`message: "<root からの相対の tsserver.js> (TypeScript <版>)"`。境界が Git の最上位で root の外なら最上位からの相対）。
			   `UNSUPPORTED_ENGINE` なら error（`message` に reason と見つかった版・場所、`hint`: not_found・outside_root は「Install typescript 5.1–6.x in the target project (e.g. `npm install -D typescript@6`).」、version・tsserver_missing は「Use typescript >=5.1 <7 (TypeScript 7 native builds do not ship lib/tsserver.js).」、node_version は「Install Node.js 20 or later.」）。
			3. `tsconfig`: 探索（D-04）の一覧が空でなければ ok（`message` に一覧を `, ` でつないだもの）、空なら warning（`hint: "Add a tsconfig.json or jsconfig.json to the target project."`）。
			4. `tsconfig_plugins`: `tsserver` が ok のときだけ D-04 で調べ、宣言も判定できない設定もなければ ok、宣言があれば warning（`message` に設定とプラグインの名前、`hint: "Commands stop on projects whose tsconfig declares compilerOptions.plugins."`）、判定できない設定だけなら warning（`message` に設定と tsc の出力の最初の行、`hint: "Fix the tsconfig so that `tsc --showConfig -p <tsconfig>` succeeds; commands stop until then."`）。`tsserver` が error なら warning（`message: "skipped: tsserver is not available"`）。調べる途中の例外も warning。
			Node.js の版の誤りでも、ほかの項目は続ける（doctor は常に `ok: true`）。
			"""
		satisfies: ["R-03"]
	}
	"D-08": {
		title: "テストの仕組み、fixture、テスト用の版（epic D-06）"
		text: """
			- vitest（`backends/typescript/test/`）: 要求の検証（鍵、型、`started_at_ns` の大きな整数）、枠の読み取り（分割・まとめ・多バイト）、位置の変換（CRLF、`\\r`、`\\u2028`、サロゲートの組、BOM）、編集の適用（並べ替え、重複、重なり）、識別子の判定、版の範囲、navtree からの選択と衝突（JSON の木を与える純粋な関数）。
			- テスト用の版: `backends/typescript/node_modules/typescript-5.1`、`typescript-5.9`、`typescript-6.0`（pnpm のシンボリックリンクを実パスに解決する）。
			  `tests/typescript_support.py` が、セッションに1回、各版を一時ディレクトリへ写し（`shutil.copytree(..., symlinks=False)`）、各テストでは fixture を一時ディレクトリに写した後、その版を `node_modules/typescript` に写す（同じファイルシステムならハードリンク、できなければ写し。シンボリックリンクは使わない）。
			- Node.js: `shutil.which("node")` の `node --version` が動いて 20 以上であること。Node.js かテスト用の版がないとき、環境変数 `CI` が空なら TypeScript のテストを `skip`（理由を書く）、空でなければ `pytest.fail`（R-05）。
			- 結合（`tests/test_typescript_backend.py`）: (a) `backend.mjs` を `[node, backend.mjs]` で直接起動し、要求の JSON を標準入力に渡して応答を読む（`started_at_ns` を自由に与えられる）、(b) `sem_refactor.cli.main([...])` で統合核から通す（`SEM_REFACTOR_STATE_DIR` は一時ディレクトリ、`--root` は fixture の写し）。
			- fixture（`tests/fixtures/typescript/`）: `rename/`（package.json、tsconfig.json（module `esnext`、moduleResolution `bundler`、target `es2022`、strict、noEmit、skipLibCheck、types `[]`）、`src/` の数ファイル。別ファイルの import、短縮のプロパティ、再エクスポート、同名のメソッドを持つ2つのクラス、文字列とコメントの中の旧名、`tsconfig.test.json`）と、
			  ケースごとの期待のファイル（`expected/<ケース>/` に、変わるファイルだけを置く）。TS 5.1.6・5.9.3・6.0.3 で期待が違えば版ごとの期待を持つ（epic の risks）。
			- テスト用の偽のエンジン（`tests/fixtures/typescript/engines/`。テストが `node_modules/typescript` に写す）: `version` だけを変えた package.json（`5.0.4`、`7.0.2`。`lib/tsserver.js` あり／なし）、起動してすぐ終わる `tsserver.js`、すべての要求に `Unrecognized JSON command` の失敗を返す `tsserver.js`。
			  本物の版を写した後に `lib/tsserver.js` を、環境変数 `SEM_REFACTOR_TEST_PIDFILE` のファイルに自分の pid を書いてから同じディレクトリの本物の本体（6.0.3 では `_tsserver.js`）を読み込む包みに替える仕組み（R-01 の停止の確認）。
			- 木の写し取り: `os.walk` で、隠しファイルを含む全ファイルの相対パスと内容のハッシュ（`node_modules/typescript` の下を含む）。前後で比べる。
			- プラグインの確認: 宣言されたプラグインのパッケージ（`node_modules/fake-plugin/index.js`）は、読み込まれたら環境変数のファイルに印を書く。止まった後に印がないことで、読み込まれていないことを確かめる。
			"""
		satisfies: ["R-01", "R-05"]
	}
}

compatibility: """
	統合核との契約（`sem-refactor.backend/v1`、`sem-refactor.changeplan/v1`、epic-00002 D-09 の code）は変えない。`backend.py` は同梱の場所をモジュールの変数にするだけで、振る舞いは変わらない。
	`backend.mjs` が入ることで、Node.js のある環境では `doctor` の TypeScript の項目が `BACKEND_START_FAILED` から実際の項目に変わる（既存のテストは D-01 のとおり直す）。
	iss-00012・iss-00013 は、D-03（エンジン、tsserver）、D-04（設定）、D-06（編集の変換、内容の一致）、D-08（テストの仕組み）をそのまま使い、`move-file`・`move-symbol` の `not_implemented` を置き換える。
	"""

risks: [
	"TS の版で `rename` の位置や `prefixText`・`suffixText` の出し方が違う（版ごとの期待で扱い、意味の確認は `tsc --noEmit`）",
	"`navtree` の種類の名前（`kind`）が版で違う可能性（5.1.6・5.9.3・6.0.3 の結合テストで確かめ、違えば対応表で吸収する）",
	"標準の設定の文脈1つでの改名は、ほかの tsconfig にだけ含まれるファイルの参照を見落とす（`TSCONFIG_NOT_SEARCHED` と `LEFTOVER_REFERENCE` の警告で示し、iss-00012 で網羅する）",
	"スクリプト（モジュールでないファイル）の大域の名前の衝突は、宣言のファイルの navtree だけでは見つからない（epic-00002 の risks のとおり、型検査で見つける）",
	"tsserver の起動とプロジェクトの読み込みに時間がかかる大きな対象では、統合核の既定の 120 秒を超えうる（`--timeout` で延ばす）",
]
