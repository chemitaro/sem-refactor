package spec

// 設計（Issue）。型 specdock/v1。

goals: ["epic-00026 design D-05 に従い、ChangePlan を作るバックエンド（backends/typescript）の中だけで直す。統合核は変えない。"]

current: "`TsServer.start` の `configure` は `preferences` だけを渡す。move-symbol は tsserver の `getEditsForRefactor` の編集を `mergeContextEdits` でそのまま内容にする。新しいファイルは 0:0 の1つの挿入で、その文字列が `import …;\\n\\n\\n宣言` または `\\n宣言` の形になる。"

target: "move-symbol だけが、元のファイルから推した書式の設定を tsserver に渡し、`mergeContextEdits` の後の内容のうち、新しいファイルの先頭・import の後の空行と、元のファイルの末尾の空行を整える。"

design: {
	"D-01": {
		title: "書式の推定（新しい部品 `format.ts`）"
		text: """
			`inferFormatOptions(root, from, to, existing)` が `server.protocol.FormatCodeSettings` の一部（`indentSize`、`tabSize`、`convertTabsToSpaces`、`insertSpaceAfterOpeningAndBeforeClosingEmptyBraces`）か `undefined` を返す純粋に近い部品（読むだけ）。

			字下げ:
			1. 元のファイルの本文から推す。字下げした行（先頭が空白またはタブで、空白だけでない行）のうち、空白を除いた最初の文字が `*` の行（ブロックの注釈の続き）を除く。残りの行の過半がタブで始まればタブ（`convertTabsToSpaces: false`。`indentSize`・`tabSize` は .editorconfig の値があればそれ、なければ 4）。そうでなければ空白で、字下げの幅は、空白で始まる行の先頭の空白の数のうち最小の正の値（1 より大きく 8 以下のときだけ採用）。採用できなければ推せないとする。
			2. 推せなければ、移動先が既存のファイルなら同じ方法でその本文から推す。
			3. 推せなければ `.editorconfig` を読む（D-02）。
			4. どれでも決まらなければ字下げの項目を入れない（tsserver の既定のまま）。

			空の波括弧: 元のファイルの本文に `{}` があり `{ }` がないときだけ `insertSpaceAfterOpeningAndBeforeClosingEmptyBraces: false` を入れる。それ以外は入れない。

			何の項目も決まらなければ `undefined` を返す。読めない・文字コードを解けないときは例外にせず推せないとする（F-01）。本文は既存の `SourceFiles`（BOM を除いた text）から読む。
			"""
		satisfies: ["R-01", "R-02", "F-01"]
	}
	"D-02": {
		title: "`.editorconfig` の読み取り（`format.ts` の中）"
		text: """
			元のファイルのディレクトリから対象の根（`root`）まで上へ、各ディレクトリの `.editorconfig` を読む（根より上は読まない。F-02）。`root = true`（前文）のファイルで止まる。近いファイルの値が遠いファイルの値に勝ち、同じファイルの中では後の節が勝つ（EditorConfig の規則）。

			使うキーは `indent_style`（`space`・`tab`）、`indent_size`（正の整数、または `tab`）、`tab_width`（正の整数）だけ。節の照合は、元のファイルの `.editorconfig` からの相対パスに対して、EditorConfig のグロブの部分集合（`*`、`**`、`?`、`{a,b}`、`[...]`。`/` を含まない型は任意の深さの名前に合う）で行う。解釈できない節・値・行は無視し、ファイルが読めなければそのファイルを無視する（F-01）。

			`indent_style = tab` → `convertTabsToSpaces: false`、`indent_size`（`tab` なら `tab_width`）→ `indentSize`、`tab_width`（なければ `indent_size`）→ `tabSize`。`indent_style = space` で `indent_size` がなければ字下げの幅は決めない。
			"""
		satisfies: ["R-01", "F-01", "F-02"]
	}
	"D-03": {
		title: "tsserver への受け渡し（tsserver.ts、contexts.ts、movesymbol.ts）"
		text: """
			`TsServer.start(engine, root, requestTimeoutMs?, formatOptions?)` が、`formatOptions` があるときだけ `configure` の引数に `formatOptions` を足す（ないときの要求は今と同じ）。`runInContexts` に省略できる `formatOptions` の引数を足して `TsServer.start` に渡す。move-symbol だけが `inferFormatOptions` の結果を渡す。rename-symbol、move-file、残る参照の検証（verifyreferences.ts）は渡さない。
			"""
		satisfies: ["R-01", "R-02"]
	}
	"D-04": {
		title: "空行の整え（`format.ts` の `normalizeCreatedFile`、`normalizeSourceEnding`、movesymbol.ts から呼ぶ）"
		text: """
			move-symbol の `mergeContextEdits` の後、計画を返す前に:

			- 新しいファイル（`creates` のうち `to`）: 先頭の空行（空白だけの行）を落とす。そのうえで、先頭から続くディレクティブの行（引用符の文字列だけの文、例 `\"use client\";`、`'use strict';`）を飛ばした次の行が `import` で始まるとき、その後の最初の空行の並び（tsserver が足した import の並びの直後）を空行1行にする。ディレクティブの行とその位置は変えない。それより後の空行は変えない（R-03）。ディレクティブと import の間に空行があるなど、この形に合わないときは先頭の空行を落とすだけにする。
			- 元のファイル（`edits` のうち `from`）: 元のファイルの末尾の空行（最後の空白でない行の後の、空白だけの行）の数を N とする（改行1つで終わるなら 0）。結果の末尾の空行が N より多ければ N まで減らし、N 以下なら変えない。元のファイルが改行で終わらず、結果の末尾が空行か改行なら、末尾の空行と最後の改行を落とす。改行は結果で使われている形（`\\r\\n` か `\\n`）を保つ。末尾以外は変えない（R-04）。
			- 既存の移動先（`edits` のうち `to`）は変えない。

			整えは BOM の後の文字列に対して行い、BOM を保つ（`mergeContextEdits` が付けた BOM を外して整えてから付け直す）。整えの後に内容が元の内容と同じになったら、その編集を落とす（`mergeContextEdits` と同じ扱い）。`conflicts` があるときは整えない（衝突の sha256 を変えないため）。整えは `base_hashes` を変えない。残る参照の検証（MOVE_BREAKS_BARREL）に渡す内容は、整えた後の内容にする（空行だけの違いなので診断は同じだが、計画と検証の内容を一致させる）。
			"""
		satisfies: ["R-03", "R-04", "F-01"]
	}
	"D-05": {
		title: "テストの継ぎ目"
		text: """
			- vitest（backends/typescript/test/format.test.ts）: `inferFormatOptions` と `.editorconfig` の照合、`normalizeCreatedFile`・`normalizeSourceEnding` を、一時ディレクトリの小さなファイルと文字列で確かめる。`TsServer.start` の `configure` の引数を、既存の偽の tsserver（tsserver.test.ts）で確かめる。
			- pytest（バックエンドの直接の起動、tests/test_typescript_symbol.py か新しい tests/test_typescript_format.py）: 一時ディレクトリに写した新しい fixture（tests/fixtures/typescript/format/）で、TypeScript 5.5.4・5.9.3・6.0.3 の move-symbol の creates・edits の内容を比べる。
			- 既存の統合核からのテスト（test_move_symbol_preview_apply_and_typecheck）: 期待のファイル（expected/move-symbol-*）を正しい書式に直し、プレビュー・apply・tsc の確かめをそのまま通す。
			"""
		satisfies: ["R-01", "R-02", "R-03", "R-04"]
	}
}

compatibility: "CLI の JSON の形、終了コード、誤りのコードは変えない。move-symbol の計画の内容（字下げ、空行）だけが変わる。rename-symbol と move-file の結果は変わらない。"

risks: [
	"字下げの推定の誤り（例: 揃えのための空白）: 最小の正の値を使い、1 と 9 以上は採用しない。推せなければ既定に戻る",
	"空行の整えが移した宣言の中身を変える: 整えは先頭・最初の空行の並び・末尾に限り、テストで宣言の中の空行が変わらないことを確かめる",
	"tsserver の版で整形の結果が違う: 5.5.4・5.9.3・6.0.3 の行列で確かめる",
]
