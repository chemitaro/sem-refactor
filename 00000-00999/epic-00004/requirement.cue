package spec

// 要件（Epic）。対象の tsserver による TypeScript バックエンド。init-00001 から R-01、R-03、R-05、F-03、F-05、F-06 を任された。
// バックエンドは epic-00002 の design.cue の D-02（ChangePlan）、D-03（呼び出しの契約）、D-09（誤りの code）に従う。

schema: "specdock/v1"

assurance: {
	level:  "standard"
	reason: "副作用のない ChangePlan を返すだけで、適用前に安全核が検証し、誤りは利用者がプレビューで却下でき PR を戻せば元に戻る"
}

purpose: "TypeScript と JavaScript の対象プロジェクトで、ファイルの移動、シンボルの移動、改名を、対象自身の TypeScript の版の tsserver で ChangePlan にする。"

includes: [
	"`backends/typescript/` の TypeScript のソース、開発の品質ゲート（`tsc --noEmit`、biome、vitest）、単一の `backend.mjs` へのビルド",
	"ビルド済みの `src/sem_refactor/backends/typescript/backend.mjs` の同梱と、ソースとの一致を CI で確かめること",
	"対象の tsserver の解決・起動・protocol での対話、`rename-symbol`、`move-file`、`move-symbol`、TypeScript の `doctor` の項目",
	"TypeScript の fixture（`tests/fixtures/typescript/`）と回帰テスト",
]

excludes: [
	"TypeScript 7 以上（npm の `typescript@7` は `lib/tsserver.js` を含まないネイティブ版）のアダプター、TS 6 互換の明示的なフォールバック（Phase 2）",
	"TypeScript 5.0 以下（`Move to file` の移動先の指定 `interactiveRefactorArguments` が 5.1 から）",
	"move-symbol の TypeScript 5.1〜5.4（`Move to file` の不具合で壊れたコードを出す。`UNSUPPORTED_ENGINE` で止める。design D-06）",
	"`package.json` の `exports`、Next.js のファイルの道筋による経路の書き換え（警告と Skill で扱う）",
]

requirements: {
	"R-01": {
		title: "対象プロジェクトの tsserver を、境界を確かめて解決し、副作用なしに起動できる"
		text: """
			`createRequire(resolve(root, "package.json")).resolve("typescript/lib/tsserver.js")` で解決し、実パスが `--root`（Git の worktree なら、その最上位）の中にあることを確かめる。
			`node <tsserver.js> --disableAutomaticTypingAcquisition` で起動し、ログを出させない（`TSS_LOG` を消して起動する）。バックエンドの実行時の依存は Node.js の標準だけにする。
			"""
		acceptance: [
			"fixture で3つの操作のプランを作った後、対象に新しいファイル（ログ、キャッシュ、`tsconfig.tsbuildinfo` など）が増えない",
			"対象の外（親のディレクトリや大域）にある typescript には解決されず、誤りで止まる",
		]
	}
	"R-02": {
		title: "`rename-symbol` で、シンボルを参照ごと改名できる"
		text:  "`--symbol` は `Name` か `ClassName.member`。tsserver の `navtree` の結果で定義の位置を探し、`rename` 要求に変える。"
		acceptance: [
			"別ファイルの import と参照も書き換わる",
			"同名の別クラスのメソッドを、指定したほうだけ改名できる",
			"文字列とコメントの中は書き換えない",
		]
	}
	"R-03": {
		title: "`move-file` で、ファイルとディレクトリを移動し、import を更新できる"
		text:  "`getEditsForFileRename` の結果を `edits` に、移動を `moves` にする。"
		acceptance: [
			"相対 import と `@/*` のパス別名の import が更新される",
			"テスト用の別の tsconfig（例: `tsconfig.test.json`。`--tsconfig` で指定、または design.cue D-04 の探索で見つかったもの）に含まれるファイルからの参照も更新される",
			"barrel の `index.ts` の再エクスポートが更新される",
		]
	}
	"R-04": {
		title: "`move-symbol` で、トップレベルのクラス・関数を、既存または新しいファイルへ移動できる"
		text:  "`getApplicableRefactors` と `getEditsForRefactor` の `Move to file`（`interactiveRefactorArguments: {targetFile}`）を使う。"
		acceptance: [
			"移動元、移動先、利用側の import が更新され、fixture の `tsc --noEmit` が通る",
			"移動先のファイルがなければ `creates` で作る",
		]
	}
	"R-05": {
		title: "TypeScript の `doctor` の項目を返す"
		acceptance: [
			"Node.js の版、対象の tsserver の場所と TypeScript の版、見つかった tsconfig の一覧を返し、版が 5.1 未満か 7 以上、tsserver がない、Node.js が 20 未満のときは error と直し方を返す",
		]
	}
	"R-06": {
		title: "旧パスと旧名を、`leftover_patterns` として統合核に渡す"
		acceptance: [
			"`vi.mock(\"./old/path\")` や動的 `import(\"./old/path\")` を含む fixture で、統合核の警告に `LEFTOVER_REFERENCE` が出る",
		]
	}
}

failures: {
	"F-01": {
		title: "`lib/tsserver.js` が実在しない、protocol の応答が操作に要る要求を受け付けない、TypeScript の版が 5.1 未満か 7 以上、Node.js が 20 未満のときは、別のエンジンに切り替えずに止まる（`UNSUPPORTED_ENGINE`）"
	}
	"F-02": {
		title: "シンボルが見つからない、候補が複数ある、`Move to file` がそのシンボルに使えないときは、理由を示して止まる（`SYMBOL_NOT_FOUND`、`SYMBOL_AMBIGUOUS`、`UNSUPPORTED_TARGET`）"
	}
	"F-03": {
		title: "移動先がすでにあるとき（move-file、epic-00002 D-02 の規則）は止まる（`DESTINATION_EXISTS`）"
	}
	"F-04": {
		title: "tsserver が落ちた、応答しない、誤りを返したときは、tsserver を終わらせ、部分的なプランを返さない（`ENGINE_ERROR`）"
	}
	"F-05": {
		title: "move-symbol の移動先のファイルに、同じ名前のトップレベルの宣言があるときは止まる（`DESTINATION_EXISTS`）"
	}
	"F-06": {
		title: "計算の途中で、前パスのファイルが変わったときは止まる（`BACKEND_RACE`、epic-00002 D-03）"
	}
	"F-08": {
		title: "複数の tsconfig の文脈で、同じファイルへの結果（最終の内容、移動、作成）が食い違うときは、どちらかを選ばずに止まる（`conflicts` を返し、統合核が `PLAN_CONFLICT`。プランを保存しない）"
	}
	"F-09": {
		title: "rename-symbol の新しい名前が、宣言の場所（モジュールのトップレベル、またはクラスのメンバー）ですでに使われているときは止まる（`NAME_CONFLICT`）"
	}
	"F-07": {
		title: "tsconfig が言語サービスのプラグイン（`compilerOptions.plugins`）を宣言し、読み込ませない方法が確かめられていないときは、計算せずに止まる（`UNSUPPORTED_TARGET`）"
	}
}

constraints: [
	"開発の依存（typescript、esbuild、vitest、biome）は `backends/typescript/package.json` だけに置く。利用者の環境と対象には入らない",
	"protocol の型は、開発の依存の typescript（6.x）の `typescript.d.ts` にある `ts.server.protocol` 名前空間から、型だけを使う（`lib/protocol.d.ts` は 5.0 で npm のパッケージから消えた）。実行時には typescript を読み込まない",
]
