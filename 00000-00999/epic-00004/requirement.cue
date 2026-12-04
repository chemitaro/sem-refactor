package spec

// 要件（Epic）。対象の tsserver による TypeScript バックエンド。init-00001 から R-01、R-03、R-05、F-03、F-05、F-06 を任された。
// バックエンドは epic-00002 の design.cue の D-02（ChangePlan）と D-03（呼び出しの契約）に従う。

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
	"TypeScript 7 のネイティブ LSP アダプター、TS 6 互換の明示的なフォールバック（Phase 2）",
	"`package.json` の `exports`、Next.js のファイルの道筋による経路の書き換え（警告と Skill で扱う）",
]

requirements: {
	"R-01": {
		title: "対象プロジェクトの tsserver を、境界を確かめて解決し、副作用なしに起動できる"
		text: """
			`createRequire(resolve(root, "package.json")).resolve("typescript/lib/tsserver.js")` で解決し、実パスが `--root`（Git の worktree なら、その最上位）の中にあることを確かめる。
			`node <tsserver.js> --disableAutomaticTypingAcquisition` で起動し、ログを出させない。バックエンドの実行時の依存は Node.js の標準だけにする。
			"""
		acceptance: [
			"fixture で3つの操作のプランを作った後、対象に新しいファイル（ログ、キャッシュ、`tsconfig.tsbuildinfo` など）が増えない",
			"対象の外（親のディレクトリや大域）にある typescript には解決されず、誤りで止まる",
		]
	}
	"R-02": {
		title: "`rename-symbol` で、シンボルを参照ごと改名できる"
		text:  "`--symbol` は `Name` か `ClassName.member`。TypeScript の構文木（対象の typescript の API ではなく、tsserver の `navtree` など protocol の結果）で定義の位置を探し、`rename` 要求に変える。"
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
			"テスト用の別の tsconfig（例: `tsconfig.test.json`）に含まれるファイルからの参照も更新される",
			"barrel の `index.ts` の再エクスポートが更新される",
		]
	}
	"R-04": {
		title: "`move-symbol` で、トップレベルのクラス・関数を、既存または新しいファイルへ移動できる"
		text:  "`getApplicableRefactors` と `getEditsForRefactor` の `Move to file`（引数 `targetFile`）を使う。"
		acceptance: [
			"移動元、移動先、利用側の import が更新され、fixture の `tsc --noEmit` が通る",
			"移動先のファイルがなければ `creates` で作る",
		]
	}
	"R-05": {
		title: "TypeScript の `doctor` の項目を返す"
		acceptance: [
			"Node.js の版、対象の tsserver の場所と TypeScript の版、tsconfig の有無を返し、TypeScript 7 以上や tsserver がないときは error と直し方を返す",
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
		title: "TypeScript の版が 5 未満か 7 以上、tsserver が見つからない、Node.js が 20 未満のときは、別のエンジンに切り替えずに止まる（`UNSUPPORTED_ENGINE`）"
	}
	"F-02": {
		title: "シンボルが見つからない、候補が複数ある、`Move to file` がそのシンボルに使えないときは、理由を示して止まる"
	}
	"F-03": {
		title: "移動先がすでにあるとき（move-file）は止まる（`DESTINATION_EXISTS`）"
	}
	"F-04": {
		title: "tsserver が落ちた、応答しない、誤りを返したときは、tsserver を終わらせ、部分的なプランを返さない（`ENGINE_ERROR`）"
	}
}

constraints: [
	"開発の依存（typescript の型、esbuild、vitest、biome）は `backends/typescript/package.json` だけに置く。利用者の環境と対象には入らない",
	"protocol の型は公式の `typescript/lib/protocol.d.ts` から型だけを import する",
]
