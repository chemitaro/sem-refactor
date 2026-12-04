package spec

// 要件（Issue）。epic-00004 の plan.cue の slices."iss-00013" から、epic の R-04、R-06、F-02、F-05、F-08 と、
// 「iss-00012 の複数の tsconfig の文脈の仕組みを rename-symbol にも適用する」（2026-12-04 統括の判断）を任された。
// 番号の対応: この Issue の R-01 = epic R-04（move-symbol）、R-02 = 統括の判断（rename-symbol の複数の文脈）、R-03 = epic R-06（move-symbol と rename-symbol の部分。epic D-05）、
// R-04 = epic R-01（対象の非汚染。この Issue の操作の部分）、R-05 = 文脈の分離（tsserver が既定のプロジェクトを自動で読み込まないこと。iss-00012 の残り）。
// F-01 = epic F-05、F-02 = epic F-02（move-symbol の部分）、F-03 = epic F-08、F-04 = epic F-01（move-symbol の版。epic D-06）、F-05 = epic F-06、F-06 = epic F-07。F-07、F-08 はこの Issue の入力と文脈の境界。
// 契約は epic-00002 の design.cue の D-02（ChangePlan と「存在」の規則）、D-03（呼び出しの契約。2026-12-04 の options とバックエンドの義務の版）、D-09（誤りの code）と、
// epic-00004 の design.cue の D-02〜D-06 に従う。iss-00011 と iss-00012 の部品（engine、tsserver、changes、tsconfig、contexts、paths、テストの仕組み）を作り直さずに使う。

schema: "specdock/v1"

assurance: {
	level:  "standard"
	reason: "副作用のない ChangePlan を返すだけで、適用は安全核が検証し、誤りはプレビューで却下でき PR を戻せば元に戻る"
}

purpose: """
	TypeScript と JavaScript の対象プロジェクトで、トップレベルのシンボル（クラス、関数、インターフェース、型、列挙、変数の宣言など）を、既存のファイルか新しいファイルへ、
	対象自身の tsserver の `Move to file` で移す ChangePlan を作る。あわせて、rename-symbol を iss-00012 の複数の tsconfig の文脈の部品で計算するように置き換え、
	テスト用の別の tsconfig に含まれるファイルの参照も改名し、文脈ごとの結果の食い違いを止める。どの操作でも、1つの tsserver に1つの文脈だけを読ませる。
	"""

background: """
	main（1e7732b）には、統合核（iss-00006）、バックエンドの呼び出し・プレビュー・doctor（iss-00007）、TypeScript の土台と rename-symbol（iss-00011）、
	TypeScript の move-file と操作に依存しない文脈の部品 `contexts.ts`（iss-00012）が入っている。TypeScript のバックエンドは move-symbol に `UNSUPPORTED_TARGET`（`not_implemented`）を返す。
	統合核は move-symbol の `--from`・`--symbol`・`--to` を受け付け、`from`・`to` を root からの相対に正規化し、プランの `creates` の存在の規則を確かめる（Python の move-symbol と共通）。
	rename-symbol は、ファイルを `open` し、標準の設定の文脈1つで計算し、ほかの設定を `TSCONFIG_NOT_SEARCHED` の警告にしている。
	タスク担当が typescript 5.1.6・5.9.3・6.0.3（一部は 5.2.2〜5.8.3）の tsserver で確かめた事実（2026-12-04）:
	- ファイルを `open` すると、tsserver はそのファイルに最も近い `tsconfig.json` の構成済みのプロジェクトを自動で読み込む（`projectRootPath` を外の一時ディレクトリにしても同じ）。`open` しなければ、`navtree`、`rename`、`selectionRange`、`getApplicableRefactors`、`getEditsForRefactor` は `projectFileName` の指定で文脈のプロジェクトだけを使って動き、ほかのプロジェクトを読み込まない。
	- `synchronizeProjectList`（`knownProjects: []`）は、tsserver が読み込んだプロジェクトの一覧（`info.projectName`、`info.isInferred`）を返す。
	- `projectInfo`（`projectFileName` と `needFileNameList: true`）の `fileNames` が、文脈のプログラムに入るファイルの一覧になる。`navtree` は、プログラムに入らないファイルでも構文だけで答える。
	- `rename` は、読み込まれたすべてのプロジェクトの位置をまとめて返す（`projectFileName` を指定しても）。`getEditsForRefactor` は指定したプロジェクト1つで計算する。
	- 5.1 の `Move to file` は、名前の位置や `navtree` の宣言の範囲ではなく、文の全体の範囲（`selectionRange` の連鎖で、ファイル全体の1つ内側）を求める。5.9・6.0 は名前の位置でも動く。
	- `export const a = 1, b = 2;` の `a` を移すと、文ごと `b` も移る（3つの版とも）。移動先に同じ名前の宣言があっても、tsserver は止めずに重複したコードを出す。
	- 移動先が存在しないとき、編集の `isNewFile` は付かず、範囲 0:0 の挿入として新しいファイルの全文が返る。移動先が存在して文脈のプログラムに入らないと、tsserver は `Debug Failure` を返す。
	- 5.1〜5.4 は、別のディレクトリの新しいファイルへ移すと、移した import の相対パスを移動元のディレクトリのまま書く（5.5.4 から正しい）。5.1〜5.3 は、移動先の宣言を使うシンボルを移すと、移動先に自分自身への import を足す（5.4.5 から正しい）。
	- 2つの文脈（`tsconfig.json` と、包みで読む `tsconfig.test.json`）で同じ移動を計算すると、共通のファイルへの編集は同じになり、テストのファイルの編集は後者だけが出す。
	"""

includes: [
	"`backends/typescript/` の move-symbol（`movesymbol.ts`）と、`main.ts` の振り分けの置き換え",
	"rename-symbol の、`contexts.ts` の文脈（選択、包み、文脈ごとの tsserver、突き合わせ）による計算への置き換え（ファイルを `open` しない）",
	"`contexts.ts` の拡張: 文脈がファイルを含むかの確かめ、読み込まれたプロジェクトの確かめ（文脈の分離）、新しいファイルの内容の突き合わせ（`creates`）",
	"`tsserver.ts` への要求の型の追加（`selectionRange`、`getApplicableRefactors`、`getEditsForRefactor`、`synchronizeProjectList`）",
	"TypeScript の fixture（`tests/fixtures/typescript/symbol/` と期待のファイル）と、統合核から通したプレビュー→`apply`→期待のソース→`tsc --noEmit` の回帰テスト（move-symbol は 5.5.4・5.9.3・6.0.3 と 5.1.6 の拒否、rename-symbol は 5.1.6・5.9.3・6.0.3）",
	"テスト用の typescript 5.5.4（`typescript-5.5`）の devDependencies への追加と、テストの仕組みの版の一覧の更新",
	"README の、TypeScript の move-symbol と rename-symbol の説明と制限（move-symbol の版の条件を含む）の段落",
]

excludes: [
	"統合核（`src/sem_refactor/` の Python）の契約と振る舞いの変更（`backend.py` も変えない。統合核は move-symbol をすでに受け付ける）",
	"`--symbol` の `ClassName.member` の形の move-symbol（メンバーの移動）、`export default` の宣言の移動、1つの文で複数の名前を宣言する文の移動（F-02 で止める）",
	"TypeScript 5.1〜5.4 での move-symbol（F-04 で止める。rename-symbol と move-file は引き続き 5.1 以上。epic-00004 の requirement の excludes と D-06）",
	"`package.json` の `exports`、Next.js のファイルの道筋による経路の書き換え、TypeScript 7 以上（epic の excludes）",
	"移動元のファイルが空になったときの削除（編集として残りの内容を返すだけ）",
]

requirements: {
	"R-01": {
		title: "`move-symbol` で、トップレベルのシンボルを、既存または新しいファイルへ移し、移動元・移動先・利用側の import を更新したプランを返す（epic R-04）"
		text: """
			要求の `args.from`（移動元のファイル）、`args.symbol`（トップレベルの名前）、`args.to`（移動先のファイル）から、tsserver の `getApplicableRefactors` と
			`getEditsForRefactor` の `Move to file`（`interactiveRefactorArguments: {targetFile}`）で編集を得る。移動先が存在しなければ、その全文を `creates` にする。
			複数の tsconfig の文脈で計算し、結果を突き合わせる（iss-00012 の部品）。
			"""
		acceptance: [
			"既存のファイルへの移動で、移動元の宣言が消え、移動先に宣言と必要な import が入り、相対 import・`paths` の別名（`@/*`）・barrel の再エクスポートの利用側が移動先を指すように更新され、統合核から通したプレビュー→`apply` の後のソースが期待と一致し、`tsc --noEmit -p tsconfig.test.json` が通る（TS 5.5.4・5.9.3・6.0.3）",
			"存在しないファイル（同じディレクトリと、まだない別のディレクトリ）への移動で、プランの `creates` に移動先の全文が入り、apply の後に同じく期待と一致し `tsc --noEmit` が通る（3つの版）",
			"テスト用の別の tsconfig（`tsconfig.test.json`）にだけ含まれるファイルからの import も更新される（`--tsconfig` なしの探索）",
			"プランの `base_hashes` が、編集するすべての前パスを持ち、`engine` が `tsserver` と対象の版",
		]
	}
	"R-02": {
		title: "`rename-symbol` を複数の tsconfig の文脈で計算し、別の tsconfig にだけ含まれるファイルの参照も改名する（2026-12-04 統括の判断）"
		text: """
			文脈の選び方は move-file と同じ（`options.tsconfigs` があればその設定だけ、なければ探索したすべて）。各文脈を別々の tsserver で読み、宣言のファイルを含む文脈だけで計算し、
			結果を突き合わせて1つのプランにする。iss-00011 の標準の設定の文脈1つと、ほかの設定への `TSCONFIG_NOT_SEARCHED` の警告を、この仕組みに置き換える。
			"""
		acceptance: [
			"`tsconfig.json`（`src` だけ）と `tsconfig.test.json`（`src` と `test`）を持つ fixture で、`src` のシンボルの改名が `test/` のファイルの参照も書き換え、統合核から通したプレビュー→`apply` の後のソースが期待と一致し、`tsc --noEmit -p tsconfig.test.json` が通る（TS 5.1.6・5.9.3・6.0.3）",
			"`--tsconfig tsconfig.json` だけを指定すると `test/` は書き換わらず、`TSCONFIG_NOT_SEARCHED` の警告に `tsconfig.test.json` が出る",
			"iss-00011 の rename-symbol の fixture のテスト（関数、クラス、メソッド、アクセサー、別名の再エクスポート、文字列・コメントを書き換えない、同名の別クラス、NAME_CONFLICT など）が、期待のソースを変えずに通る（改める期待は次の3つだけ: `TSCONFIG_NOT_SEARCHED` の警告を確かめる部分は、探索した設定がすべて文脈になったので警告が出ないことに改める。事前の停止の `missing`（`tsconfig.json` を消す）は、残る `tsconfig.test.json` が文脈になり宣言のファイルを含まないので `file_not_in_context` に改め、設定が1つもない場合の `no_tsconfig` を別の場合として足す。事前の停止の `linked_standard`（シンボリックリンクの `src/tsconfig.json` がプラグインを宣言する）は、リンクの設定は探索で文脈にならず、ファイルを open しないので tsserver もそれを読み込まないため、改名が成功し、プラグインの印が作られないことに改める）",
		]
	}
	"R-03": {
		title: "`leftover_patterns` を、操作の意味に合わせて統合核に渡す（epic R-06 の move-symbol と rename-symbol の部分、epic D-05）"
		acceptance: [
			"rename-symbol は旧名を `leftover_patterns` に入れ（iss-00011 のまま）、文字列の中の旧名がプレビューの `LEFTOVER_REFERENCE` に出る",
			"move-symbol は `leftover_patterns` を空にし、正しく更新された import の行がプレビューの `LEFTOVER_REFERENCE` に出ない",
		]
	}
	"R-04": {
		title: "move-symbol と rename-symbol の計算は、対象に何も残さない（epic R-01、init-00001 R-01）"
		acceptance: [
			"プレビューの前後で、対象の木（隠しファイル、`node_modules/typescript` を含む）が変わらない（ログ、`tsconfig.tsbuildinfo`、包みの設定、移動先の新しいファイルが増えない）",
			"包みを置いた一時ディレクトリは、成功・失敗とも応答の前に消え、起動した tsserver のプロセスが残らない",
		]
	}
	"R-05": {
		title: "1つの tsserver には1つの文脈のプロジェクトだけを読ませ、混ざったら止める（iss-00012 の残り、epic D-04 の fail-closed）"
		text: """
			どの操作もファイルを `open` しない（tsserver が開いたファイルの既定のプロジェクトを自動で読み込むため）。各文脈の計算の後に、tsserver が読み込んだプロジェクトの一覧を確かめ、
			文脈の設定とその `references` の先のほかに、プロジェクト（推論のプロジェクトを含む）が読み込まれていれば、結果を使わずに止める。
			"""
		acceptance: [
			"実際の tsserver（rename-symbol は 3つの版、move-symbol は 5.5.4・5.9.3・6.0.3）で、`tsconfig.json` の下のファイルを、包みで読む `tsconfig.test.json` の文脈で改名・移動しても、文脈の確かめが通る（`tsconfig.json` のプロジェクトが読み込まれない）",
			"計算の途中でファイルを `open` させると（テストの差し替え）、`tsconfig.json` のプロジェクトが読み込まれ、`ENGINE_ERROR`（`reason: \"context_mixed\"`）で止まる",
		]
	}
}

failures: {
	"F-01": {
		title: "move-symbol の移動先のファイルに、同じ名前のトップレベルの宣言（import の別名を含む）があるときは、tsserver の計算の前に止まる（`DESTINATION_EXISTS`、epic F-05）"
	}
	"F-02": {
		title: "シンボルが移動元のトップレベルにない、候補が複数ある、`Move to file` が使えない（import の別名、`export default`、1つの文で複数の名前を宣言する、tsserver が action を返さない、tsserver が書き換えない参照（直接の再エクスポートなど）が残る）ときは、理由を示して止まる（`SYMBOL_NOT_FOUND`、`SYMBOL_AMBIGUOUS`、`UNSUPPORTED_TARGET`、epic F-02）"
	}
	"F-03": {
		title: "複数の文脈で、同じファイルへの最終の内容、または同じ新しいファイルの内容が食い違うときは、どちらかを選ばずに `conflicts` を返す（統合核が `PLAN_CONFLICT`。プランを保存しない。epic F-08。rename-symbol と move-symbol の両方）"
	}
	"F-04": {
		title: "対象の TypeScript が 5.5 より前のとき、move-symbol は tsserver を起動せずに止まる（`UNSUPPORTED_ENGINE`、`details.reason: \"move_symbol_version\"`、`details.minimum: \"5.5.0\"`、`details.version`。5.1〜5.4 の Move to file は正しくない import を出すため。epic F-01 の版の条件の、この操作での具体化。epic D-06）"
	}
	"F-05": {
		title: "計算の途中で、前パス（編集するファイル）が変わったときは止まる（`BACKEND_RACE`。mtime と ctime、epic F-06）"
	}
	"F-06": {
		title: "文脈のどれかの設定（探索した設定を含む）が言語サービスのプラグインを宣言する、または判定できないときは、tsserver を起動せずに止まる（`UNSUPPORTED_TARGET`、epic F-07。iss-00011・iss-00012 と同じ判定）"
	}
	"F-07": {
		title: "move-symbol の要求が成り立たないとき（`from` がない・リンク・通常のファイルでない・TypeScript と JavaScript の拡張子でない、`to` が `from` と同じ・TypeScript と JavaScript の拡張子でない・リンクか通常のファイルでないものとしてある、`symbol` が識別子でない・`.` を含む、どちらかが `node_modules` の下、`to` の途中の階層がディレクトリでない）は、tsserver を起動せずに止まる（`INVALID_REQUEST`、`UNSUPPORTED_TARGET`、`DESTINATION_EXISTS`）"
	}
	"F-08": {
		title: "どの文脈も宣言のファイルを含まない、移動先が既存で移動元を含む文脈がそれを含まない、tsserver が対象の外・`node_modules` を編集する、移動先でない新しいファイルを作る、既存のファイルに `isNewFile` を付ける、文脈が混ざったときは、続けずに止まる（`UNSUPPORTED_TARGET` か `ENGINE_ERROR`。fail-closed）"
	}
}

constraints: [
	"統合核の契約（`sem-refactor.backend/v1`、`sem-refactor.changeplan/v1`、epic-00002 D-09 の code）を変えない。バックエンドが返す code は D-09 のバックエンドの行だけ",
	"バックエンドの実行時の依存は Node.js の標準だけ。typescript をバックエンドのプロセスに読み込まない（epic-00004 の constraints）",
	"対象の中にファイルを作らない。包みの設定は iss-00012 のとおり `os.tmpdir()` の下の新しいディレクトリに置く",
	"iss-00012 の move-file の振る舞いは、文脈の分離の確かめ（R-05）が加わること以外、変えない（move-file のテストがそのまま通る）",
]

decisions: [
	"rename-symbol に複数の文脈の仕組みを適用し、iss-00011 の単一の文脈と、指定がないときの `TSCONFIG_NOT_SEARCHED` の警告を置き換える（統括の判断、2026-12-04、epic-00004 の plan.cue の slices.iss-00013）",
	"move-symbol は TypeScript 5.5 以上を求め、5.1〜5.4 では tsserver を起動せずに `UNSUPPORTED_ENGINE` で止める。回帰テストは 5.5.4・5.9.3・6.0.3 で回し、5.1.6 では拒否を確かめる。rename-symbol と move-file は 5.1 以上のまま（統括の判断、2026-12-04、Orca の返答 msg_19a8556c7183。根拠は epic-00004 の design.cue の D-06 と requirement の excludes。統括が追記済み）",
	"move-symbol の `leftover_patterns` は空にする（統括の判断、2026-12-04、同じ返答。根拠は epic-00004 の design.cue の D-05。統括が追記済み）",
	"どの操作もファイルを `open` せず、要求に `projectFileName` を付けて文脈のプロジェクトだけで計算する。tsserver はディスクから内容を読み、バックエンドは `started_at_ns` の後に読んだ内容に編集を当て、応答の前の `assertUnchanged` で前パスの変化を見つける（iss-00012 の move-file と同じ保証。タスク担当、2026-12-04。開くと既定のプロジェクトが自動で読み込まれることを実機で確かめたため）",
	"文脈の分離は、各文脈の計算の後の `synchronizeProjectList` で確かめ、文脈の設定と、その `references` の先（推移的）のほかの構成済みのプロジェクト、または推論のプロジェクトがあれば `ENGINE_ERROR`（`context_mixed`）にする。この確かめは `runInContexts` に入れ、move-file にも効く（タスク担当、2026-12-04）",
	"宣言のファイルを含まない文脈（`projectInfo` の `fileNames` にない）は計算せず、編集なしとみなす。宣言のファイルを含まなければ、その文脈のどのファイルも宣言を参照できない（import はファイルをプログラムに入れるため）。どの文脈も含まなければ `UNSUPPORTED_TARGET`（`file_not_in_context`）（タスク担当、2026-12-04）",
	"move-symbol は、名前の位置の `selectionRange` の連鎖で、ファイル全体の範囲のすぐ内側の範囲（宣言の文の全体。JSDoc を含む）を移動の範囲にする（5.1 の Move to file が文の全体を求めることを確かめた。どの版でも同じ範囲で計算する。タスク担当、2026-12-04）",
	"move-symbol の移動先の同名の判定（F-01）は、移動先の `navtree` のトップレベルの項目の名前で行い、import の別名も同名とみなす（移動先が移すシンボルを import している場合の tsserver の結果が版で違い、5.1〜5.3 では壊れることを確かめたので、止める側に倒す。タスク担当、2026-12-04）",
	"新しいファイルは、移動先のパスがディスクにないことで判定する（tsserver は `isNewFile` を付けないため）。新しいファイルの編集は、空の内容に当てた全文を `creates[].content` にし、文脈どうしで全文を比べる（タスク担当、2026-12-04）",
]
