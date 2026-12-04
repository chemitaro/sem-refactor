package spec

// 要件（Issue）。epic-00004 の plan.cue の slices."iss-00012" から、epic の R-03、R-06、F-03、F-08 を任された。
// 番号の対応: この Issue の R-01 = epic R-03（move-file）、R-02 = epic R-03 の「別の tsconfig」と epic D-04 の文脈（複数の tsconfig の網羅の方法の確定）、
// R-03 = epic R-06（leftover_patterns。move-file の部分）、R-04 = epic R-01（対象の非汚染。move-file の部分）。
// F-01 = epic F-03、F-02 = epic F-08、F-03 = epic F-07（move-file の部分）、F-04 = epic F-06（move-file の部分）。F-05、F-06 はこの Issue の入力と文脈の境界。
// 契約は epic-00002 の design.cue の D-02（ChangePlan と「存在」の規則）、D-03（呼び出しの契約。2026-12-04 の options とバックエンドの義務の版）、D-09（誤りの code）と、
// epic-00004 の design.cue の D-02〜D-06 に従う。iss-00011 の部品（engine、tsserver、changes、tsconfig、テストの仕組み）を作り直さずに使う。

schema: "specdock/v1"

assurance: {
	level:  "standard"
	reason: "副作用のない ChangePlan を返すだけで、適用は安全核が検証し、誤りはプレビューで却下でき PR を戻せば元に戻る"
}

purpose: """
	TypeScript と JavaScript の対象プロジェクトで、ファイルとディレクトリの移動を、対象自身の tsserver の `getEditsForFileRename` で ChangePlan にする。
	相対 import、`paths` の別名、barrel の `index.ts` の再エクスポート、テスト用の別の tsconfig に含まれるファイルからの参照を更新し、
	複数の tsconfig の文脈の結果を突き合わせて、食い違えば止める。文脈の仕組みは、iss-00013 が rename-symbol と move-symbol に流用できる、操作に依存しない部品にする。
	"""

background: """
	main（b38d721）には、統合核（iss-00006）、バックエンドの呼び出し・プレビュー・doctor（iss-00007）、TypeScript のバックエンドの土台と rename-symbol（iss-00011）が入っている。
	TypeScript のバックエンドは `move-file` に `UNSUPPORTED_TARGET`（`details.reason: "not_implemented"`）を返す。統合核は move-file の `--from`・`--to` の正規化、境界、
	`request.to` の存在の確認（epic-00002 D-02 の規則）、ディレクトリの移動の言語の判定、適用（移動、空になった元のディレクトリの削除）をすでに持つ。
	tsserver は、名前が `tsconfig.json`・`jsconfig.json` の設定だけを構成済みのプロジェクトとして読む（`openExternalProject` も同じ。typescript 6.0.3 の `getBaseConfigFileName` で確かめた）。
	`tsc --showConfig` の出力は、別のディレクトリの extends 先で定義した `paths` の値を基準のディレクトリなしで出すので、外部プロジェクトの設定の材料にできない（6.0.3 で確かめた）。
	tsserver の `getEditsForFileRename` は、読み込んだすべてのプロジェクトの結果を、ファイルごとに最初のものを採って黙ってまとめる（食い違いを示さない）。
	"""

includes: [
	"`backends/typescript/` の move-file（ファイルとディレクトリ。`getEditsForFileRename`）と、`main.ts` の振り分けの置き換え",
	"操作に依存しない tsconfig の文脈の部品（文脈の選び方、標準の名前でない設定を対象の外の一時ディレクトリの extends の包みで tsserver に読ませる方法、文脈ごとの tsserver、結果の突き合わせと `conflicts`）",
	"移動先の存在の確認（epic-00002 D-02 の規則）、移動だけのファイルのハッシュと内容の一致の確認",
	"move-file の `leftover_patterns`",
	"TypeScript の fixture（`tests/fixtures/typescript/move/` と期待のファイル）と、TS 5.1.6・5.9.3・6.0.3 で統合核から通したプレビュー→`apply`→期待のソースと配置→`tsc --noEmit` の回帰テスト",
]

excludes: [
	"move-symbol（iss-00013）。この Issue のバックエンドは move-symbol に引き続き `UNSUPPORTED_TARGET`（`not_implemented`）を返す",
	"rename-symbol の複数の文脈への拡張（iss-00013。統括の決定）。rename-symbol は iss-00011 の振る舞い（標準の設定の文脈1つと `TSCONFIG_NOT_SEARCHED`）を変えない",
	"統合核（`src/sem_refactor/` の Python）の契約と振る舞いの変更（`backend.py` も変えない）",
	"`package.json` の `exports`、Next.js のファイルの道筋による経路の書き換え（epic の excludes）",
	"TypeScript 7 以上、5.0 以下（epic の excludes）",
]

requirements: {
	"R-01": {
		title: "`move-file` で、ファイルとディレクトリを移動し、import を更新したプランを返す（epic R-03）"
		text: """
			要求の `args.from` がファイルなら1つの移動、ディレクトリなら、その下のすべての通常のファイルの移動（ファイルごとの `moves`）にし、
			tsserver の `getEditsForFileRename`（ディレクトリも可）の結果を `edits` にする。移動するファイル自身の import の更新は、前パスの編集として返す（epic-00002 D-02 の「編集してから移動」）。
			"""
		acceptance: [
			"ファイルの移動で、相対 import（`./`・`../`）、`paths` の別名（`@/*`）の import、barrel の `index.ts` の再エクスポート、移動するファイル自身の相対 import が更新され、統合核から通したプレビュー→`apply` の後のソースとファイルの配置が期待と一致し、`tsc --noEmit` が通る（TS 5.1.6・5.9.3・6.0.3）",
			"ディレクトリの移動（`index.ts` を持ち、ディレクトリ名で import される場合を含む）で、同じく一致し、`tsc --noEmit` が通り、元のディレクトリが残らない（空の下位ディレクトリを持たない場合。持つ場合は `EMPTY_DIRECTORY_NOT_MOVED` の警告が出て、apply の後に元の場所に空のディレクトリだけが残る。統合核の `remove_empty_directories` は移動元の親だけを消すため）",
			"プランの `base_hashes` が、編集するファイルと移動するファイル（UTF-8 でないファイルを含む）のすべての前パスを持つ",
		]
	}
	"R-02": {
		title: "複数の tsconfig の文脈で参照を集め、標準の名前でない設定（`tsconfig.test.json` など）に含まれるファイルからの参照も更新する（epic R-03・D-04）"
		text: """
			文脈は、`options.tsconfigs`（`--tsconfig`）があればその設定だけ、なければ `root` の下で探索した設定のすべて（iss-00011 の `discoverConfigs`）。
			各文脈を別々の tsserver で読み、結果を突き合わせて1つのプランにする。標準の名前でない設定は、対象の外の一時ディレクトリに置いた、その設定を `extends` する `tsconfig.json`（包み）で読ませる。
			"""
		acceptance: [
			"`tsconfig.json`（`src` だけ）と `tsconfig.test.json`（`src` と `test`）を持つ fixture で、`test/` のファイルからの相対 import と別名の import も更新される（`--tsconfig` なしの探索と、`--tsconfig tsconfig.json --tsconfig tsconfig.test.json` の両方）",
			"`--tsconfig tsconfig.json` だけを指定すると `test/` は更新されず、`TSCONFIG_NOT_SEARCHED` の警告に `tsconfig.test.json` が出る",
			"同じファイルに複数の文脈が同じ最終の内容を出すとき、編集は1つにまとまる（重ねない）",
		]
	}
	"R-03": {
		title: "旧パスを `leftover_patterns` として統合核に渡す（epic R-06）"
		acceptance: [
			"`vi.mock(\"./<旧パス>\")` の文字列を含む fixture で、プレビューの警告に `LEFTOVER_REFERENCE` が出る",
			"移動先のパスに含まれる語は `leftover_patterns` に入らない（正しく更新された import で `LEFTOVER_REFERENCE` が出ない）",
		]
	}
	"R-04": {
		title: "move-file の計算は、対象に何も残さない（epic R-01、init-00001 R-01）"
		acceptance: [
			"プレビューの前後で、対象の木（隠しファイル、`node_modules/typescript` を含む）が変わらない（ログ、`tsconfig.tsbuildinfo`、包みの設定などが増えない）",
			"包みを置いた一時ディレクトリは、成功・失敗とも応答の前に消え、起動した tsserver のプロセスが残らない",
		]
	}
}

failures: {
	"F-01": {
		title: "移動先がすでにあるとき（epic-00002 D-02 の規則）は、tsserver を起動せずに止まる（`DESTINATION_EXISTS`、epic F-03）"
	}
	"F-02": {
		title: "複数の文脈で、同じファイルへの最終の内容が食い違うときは、どちらかを選ばずに `conflicts` を返す（統合核が `PLAN_CONFLICT`。プランを保存しない。epic F-08）"
	}
	"F-03": {
		title: "文脈のどれかの設定（探索した設定を含む）が言語サービスのプラグインを宣言する、または判定できないときは、tsserver を起動せずに止まる（`UNSUPPORTED_TARGET`、epic F-07。iss-00011 と同じ判定）"
	}
	"F-04": {
		title: "計算の途中で、前パス（編集するファイルと移動するファイル）が変わったときは止まる（`BACKEND_RACE`。mtime と ctime、epic F-06）"
	}
	"F-05": {
		title: "移動の要求が成り立たないとき（`from` がない・シンボリックリンク・通常のファイルでもディレクトリでもない・`node_modules` の下、`to` が `from` と同じか `from` の下、ディレクトリの下に通常でないものがある、ファイルが1つもないディレクトリ）は、tsserver を起動せずに止まる（`INVALID_REQUEST` か `UNSUPPORTED_TARGET`）"
	}
	"F-06": {
		title: "包みが元の設定と同じプロジェクトにならない（`${configDir}` などで、ファイルの一覧か設定の値が違う）、tsserver が文脈の設定を期待のプロジェクトとして読み込まない（名前が違う、言語サービスが無効）、tsserver の結果が対象の外や `node_modules` を編集する、新しいファイルを作るときは、続けずに止まる（`UNSUPPORTED_TARGET` か `ENGINE_ERROR`。fail-closed）"
	}
}

constraints: [
	"統合核の契約（`sem-refactor.backend/v1`、`sem-refactor.changeplan/v1`、epic-00002 D-09 の code）を変えない。バックエンドが返す code は D-09 のバックエンドの行だけ",
	"バックエンドの実行時の依存は Node.js の標準だけ。typescript をバックエンドのプロセスに読み込まない（epic-00004 の constraints）",
	"対象の中にファイルを作らない。包みの設定は `os.tmpdir()` の下の新しいディレクトリに置き、その実パスが `root` と Git の最上位の外であることを確かめる",
]

decisions: [
	"rename-symbol の複数の文脈への拡張は、この Issue に入れず iss-00013 に割り当てる（統括の決定、2026-12-04、Orca の返答 msg_33a3b1c6e04d。epic-00004 の slices.iss-00013 に追記済み）。文脈の仕組みは操作に依存しない部品として作り、rename へ適用するときの注意を report.md に残す",
	"標準の名前でない設定は、対象の外の一時ディレクトリの `tsconfig.json` で `extends` して読ませる（タスク担当、2026-12-04。`openExternalProject` は標準の名前だけを構成済みのプロジェクトにし、`--showConfig` の `paths` は基準を失うため。epic D-04 が iss-00012 に任せた確かめの結果として Epic に返す）",
	"文脈の結果の突き合わせは、同じファイルに編集を出した文脈どうしの最終の内容で比べる。ある文脈が編集を出さないことは食い違いとみなさない（タスク担当、2026-12-04。`tsconfig.base.json` のように別名を持たない基底の設定の文脈が、別名の import を解決できずに編集を出さないだけで止まるのを避ける）",
	"ディレクトリの移動は、その下の通常のファイル（隠しファイル、TypeScript でないファイルを含む）をすべて移動する。空の下位ディレクトリは移動せず、`EMPTY_DIRECTORY_NOT_MOVED` の警告にする（タスク担当、2026-12-04。ChangePlan はファイルだけを指し、統合核は変えないため。apply の後、元の場所に空のディレクトリが残る）",
	"`files`・`include` を連鎖のどこにも持たない標準の名前でない設定（`compilerOptions` だけの `tsconfig.base.json` など）は、包みに元の設定の `files` の一覧を絶対パスで書いて読ませる（タスク担当、2026-12-04、区切りのレビュー CP-1 の P2 から。包みのディレクトリで既定の include が解かれて入力なしになり、既定の探索の move-file 全体が止まるのを避ける）",
	"包みで読む文脈では、TypeScript が最上位の設定の `files`・`include`・`exclude` に出す更新が元の設定に届かない。元の設定のファイルの本文にこれらの鍵があれば、`TSCONFIG_NOT_UPDATED` の警告（`path` は元の設定）を出す（タスク担当、2026-12-04、仕様レビュー round 1 の P2 から）",
]
