package spec

// 要件（Issue）。型 specdock/v1。

schema: "specdock/v1"

assurance: {
	level:  "standard"
	reason: "プレビューで確かめられ、誤りは apply 前の拒否か Git で戻せる"
}

purpose:    "TypeScript の move-symbol が作るファイルと書き換える元のファイルを、対象のプロジェクトの書式（字下げ、空行）に合わせる。epic-00026 の R-16 を満たす。"
background: "統括の手の確認（2026-12-05、epic-00026 の report.md の「R-14 の手の確認」と Residual Risks）で見つけた。空白2つの字下げの `src/lib/math.ts` から `mul` を新しい `src/lib/ops.ts` へ移すと、新しいファイルの先頭に空行が入り、字下げが空白4つになり、元のファイルの末尾に空行が残る。タスク担当が開始のコミット 0c2e6b1 の backend.mjs で再現した（2026-12-05）。原因は、`TsServer.start` の `configure` が `formatOptions` を渡さず tsserver の既定（字下げ4、空の波括弧の中に空白）で整形されること、新しいファイルの内容が tsserver の1つの挿入（先頭の空行、または import の後の空行2つ）のまま使われること、最後の宣言を消した後の元のファイルの末尾の空行がそのまま残ること。"

includes: [
	"move-symbol（TypeScript のバックエンド）が tsserver に渡す書式の設定（字下げの幅、タブか空白か、空の波括弧の中の空白）",
	"move-symbol の新しいファイルの先頭の空行と、import の並びの後の空行",
	"move-symbol の元のファイルの末尾の空行",
	"既存の move-symbol の期待のファイル（tests/fixtures/typescript/expected/move-symbol-*）を、正しい書式に直す",
]

excludes: [
	"rename-symbol と move-file の書式（今の動きを保つ）",
	"移動先が既存のファイルのときに tsserver が宣言の前の注釈と宣言の間に空行を入れる並び（epic-00026 R-16 の受け入れに含まれない。報告の Residual Risks に残す）",
	"改行の文字（LF/CRLF）、引用符、セミコロンの書式",
	"統合核（Python）の変更",
]

requirements: {
	"R-01": {
		title: "move-symbol が移した宣言を、プロジェクトの字下げで書く"
		text:  "tsserver に `configure` の `formatOptions`（`indentSize`、`tabSize`、`convertTabsToSpaces`）を渡す。値は、元のファイル（`from`）の字下げから推し、推せなければ移動先が既存のファイルならその字下げから推し、それでも推せなければ `.editorconfig` の `indent_style`・`indent_size`・`tab_width` から決め、どれからも決められなければ今の既定（tsserver の既定）のままにする。"
		acceptance: [
			"空白2つの字下げのプロジェクトで、新しいファイルへの移動（`src/lib/math.ts` の `mul` を `src/lib/ops.ts` へ）の結果が空白2つで字下げされる（TypeScript 5.5.4・5.9.3・6.0.3）",
			"タブで字下げしたファイルからの移動の結果がタブで字下げされる",
			"元のファイルにも移動先にも字下げした行がなく、`.editorconfig` が `indent_size = 2` を示すとき、結果が空白2つで字下げされる（字下げせずに複数行で書いたオブジェクトの初期化子を移す fixture）",
			"どれからも決められないとき（字下げした行がなく `.editorconfig` もない）、tsserver に字下げの `formatOptions` を渡さず、結果の字下げは開始のコミットと同じ（空行は R-03・R-04 の整えに従う）",
			"既存の move-symbol の期待のファイル（symbol の fixture は空白2つ）が、空白2つの字下げに直った内容で、プレビュー・apply・`tsc --noEmit` の既存のテストを通る",
		]
	}
	"R-02": {
		title: "move-symbol が空の波括弧の書き方を元のファイルに合わせる"
		text:  "元のファイルに `{}` があり `{ }` がないとき、tsserver が移した宣言の `{}` を `{ }` に変えない。"
		acceptance: ["symbol の fixture の `Circle`（`constructor(readonly radius: number) {}`）を新しいファイルへ移した結果が `{}` のまま"]
	}
	"R-03": {
		title: "move-symbol の新しいファイルの先頭に空行がなく、import の並びの後の空行は1行"
		acceptance: [
			"import の要らない宣言を新しいファイルへ移した結果が、空行でなく宣言（またはその注釈）で始まる",
			"import の要る宣言を新しいファイルへ移した結果で、import の並びと宣言の間の空行がちょうど1行",
			"先頭にディレクティブ（例: `\"use client\";`）のある元のファイルから import の要る宣言を新しいファイルへ移した結果で、ディレクティブはそのまま先頭に残り、import の並びと宣言の間の空行がちょうど1行",
			"移した宣言の中の空行（例: クラスのメンバーの間の空行）は変わらない",
		]
	}
	"R-04": {
		title: "move-symbol で最後の宣言を移したとき、元のファイルの末尾に余分な空行が残らない"
		text:  "元のファイルの書き換えの結果の末尾の空行の数を、元のファイルの末尾の空行の数を上限に減らす（元が改行1つで終わるなら改行1つ、空行を伴って終わるならその数まで、改行なしで終わるなら改行なし）。結果の末尾の空行が上限以下なら変えない。末尾以外の空行は変えない。"
		acceptance: [
			"改行1つで終わる元のファイルから最後の宣言を移した結果が、改行1つで終わる（`}\\n\\n` で終わらない）",
			"途中の宣言を移した結果の空行は、開始のコミットの結果と同じ",
			"空行1行を伴って終わる元のファイル（`}\\n\\n`）から最後の宣言を移した結果は、空行1行を伴って終わる（空行が増えない）",
		]
	}
}

failures: {
	"F-01": {
		title: "書式の推定や整えに失敗しても、計画の正しさと安全の検査は変わらない"
		text:  "`.editorconfig` が読めない・解釈できないときは、それを無視して次の手がかりに進み、誤りにしない。整えは空行と tsserver への設定だけに限り、宣言の中身・import の指定子・ほかのファイルの編集を変えない。既存の安全の検査（ハッシュ、ctime/mtime、境界、ロック、MOVE_BREAKS_BARREL の検証）を弱めない（epic-00026 F-03）。"
	}
	"F-02": {
		title: "対象の外を読まない・対象を汚さない"
		text:  "`.editorconfig` は対象の根（`root`）から元のファイルのディレクトリまでの間だけを読み、根より上を読まない。対象に何も書かない（AGENTS.md の非汚染）。"
	}
}

constraints: [
	"CLI の JSON の形、終了コード、誤りのコードを変えない（新しい誤りのコードを足さない）",
	"rename-symbol と move-file の tsserver の設定は変えない",
	"バックエンドは ChangePlan を作るだけで対象に書かない（AGENTS.md）",
]

decisions: [
	"字下げの手がかりの順は、元のファイル → 既存の移動先 → .editorconfig → 既定（タスク担当、2026-12-05。epic-00026 R-16 の『元のファイルの字下げか .editorconfig から決め』と design D-05 に従い、実際に見えるファイルの字下げを宣言より先にする）",
	"空の波括弧の設定（R-02）は、R-16 の題『プロジェクトの書式に合う』の範囲として含める（タスク担当、2026-12-05。再現で `{}` が `{ }` に変わることを確かめた）",
	"既存の期待のファイルの書き換えは、誤った書式を固定していたものを正す更新で、テストの緩めではない（タスク担当、2026-12-05）",
]
