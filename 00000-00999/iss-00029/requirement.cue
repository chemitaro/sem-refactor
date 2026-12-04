package spec

// 要件（Issue）。型 specdock/v1。親は epic-00026（plan.cue の slices."iss-00029"、design.cue の D-03）。

// 型の版。消さない。
schema: "specdock/v1"

assurance: {
	level:  "standard"
	reason: "プレビューで確かめられ、誤りは apply 前の拒否か再実行で戻せる"
}

purpose: "TypeScript のバックエンドに Phase 1 で残った3つの弱い点（`export *` の barrel を通る参照の黙った破損、バンドルの import の検査が複数行の import を見ないこと、tsserver の要求ごとの固定の 100 秒）を直し、プレビューが壊れたコードの計画を黙って出さず、利用者の `--timeout` が効くようにする。"

background: """
	- iss-00013 の report.md の既知の制限: move-symbol で、`export * from` の barrel を通して移す名前を import しているファイルは、tsserver の「Move to file」が書き換えず、プレビューは成功するが apply の後に型の検査が失敗する。2026-12-04 にタスク担当が symbol の fixture に `src/all.ts`（`export * from "./shapes";`）と `src/viaall.ts`（`import { area } from "./all";`）を足し、`area` を `src/geometry.ts` へ移すと、計画は成功し `src/viaall.ts` は編集に入らないことを typescript 6.0.3 で再現した。
	- iss-00011 の FQG-001（P3）: `tests/test_typescript_backend.py` の `test_backend_bundle_only_imports_node_builtins` の正規表現は `[^;\\n]` のため改行を越えられず、esbuild が出す複数行の `import { … } from` を照合しない。
	- iss-00013 の残るリスク: `TsServer.start` の要求ごとの時間が固定の 100 秒で、CLI の `--timeout` を 100 秒より長くしても、1つの要求が 100 秒で `ENGINE_ERROR`（`no_response`）になる。README にもその旨の文がある。
	"""

includes: [
	"move-symbol の後の、移した名前への参照のうち編集が及ばないもの（`export *` の barrel を通る import、その barrel の名前空間の import の利用など）の破損の検出と、`MOVE_BREAKS_BARREL` の誤り・`BARREL_NOT_VERIFIED` の警告",
	"バンドル（`backend.mjs`）の import の検査を TypeScript の構文木で行うテスト",
	"tsserver の要求ごとの時間を CLI の `--timeout` の残り時間から決めること（統合核から環境変数で渡す）",
	"新しい誤りと警告の、`errors.py`、`backend.py` の HINTS、`docs/reference.md` の表への追加と、README の古くなる既知の制限の文の最小の書き換え",
]

excludes: [
	"rename-symbol と move-file の振る舞いの変更",
	"barrel そのものの書き換え（移した名前を barrel から出し直す修正の提案や自動の編集）",
	"Python のバックエンドと統合核の apply・保存の変更（iss-00027、iss-00028）",
	"要求の JSON、起動の argv、`sem-refactor.backend/v1` の版の変更",
]

requirements: {
	"R-01": {
		title: "move-symbol が、移した名前への参照を壊す計画を、プレビューで拒む"
		text: """
			move-symbol の計画で、移した名前への参照のうち、移動元と移動先の外にあり tsserver の編集が及ばないもの（以下、残る参照。tsserver が一切編集しないファイルの参照と、編集の及ばない import・export の宣言の中の参照。厳密な定義は design D-01）を持つファイルについて、移動の後の内容で新しい型の誤りが出るなら、計画を出さずに `MOVE_BREAKS_BARREL`（終了コード3）で止まる。
			典型は `export * from "./<移動元>"` の barrel から名前を import しているファイルと、その barrel を名前空間で import して名前を使うファイル。barrel が移動先も `export *` しているなど、移動の後も解決できるときは止まらない。
			誤りの `details` は、壊れるファイルのパス（root からの相対、`/` 区切り）、行、TypeScript の診断の番号を含む。
			"""
		acceptance: [
			"`export * from` の barrel を通して移す名前を import しているファイルがある fixture で、TypeScript 5.5.4・5.9.3・6.0.3 のそれぞれで、統合核からのプレビューが `MOVE_BREAKS_BARREL`（終了コード3）になり、`details` に壊れるファイルのパスと行があり、状態ディレクトリの `plans/` に計画が増えない",
			"同じ barrel を名前空間の import（`import * as all from`）で使い、移す名前を参照するファイルでも同じく止まる",
			"barrel が移動先も `export *` していて、残る参照が移動の後も解決できる fixture では、プレビューが成功し、`MOVE_BREAKS_BARREL` も `BARREL_NOT_VERIFIED` も出ない",
			"既存の move-symbol の fixture（iss-00013 の symbol の fixture）の結果（編集、creates、警告）は変わらず、`MOVE_BREAKS_BARREL` も `BARREL_NOT_VERIFIED` も出ない",
			"利用側が移動元を直接 import するだけ（barrel を通る参照がない）の移動では、検証の tsserver を起動しない",
		]
	}
	"R-02": {
		title: "バンドルの import の検査が、複数行の import を1行と同じに読む"
		text:  "`backend.mjs` が `node:` の接頭辞の標準モジュールだけを読み込むことの検査を、正規表現ではなく TypeScript の構文木（`ts.createSourceFile`）で行う。静的な import、`export … from`、動的な `import()`、`require()` の指定子を集める。"
		acceptance: [
			"複数行にわたる `import { … } from \"fs\"` と同じ内容の1行の import を与えたとき、集めた指定子が同じで、どちらも `node:` でないものとして検出される",
			"今の `backend.mjs` の指定子をすべて集め、すべて `node:` で始まり、esbuild が出した複数行の import の指定子も含まれる",
		]
	}
	"R-03": {
		title: "tsserver の要求ごとの時間が、CLI の `--timeout` に従う"
		text: """
			統合核は、バックエンドを起動するときに、`--timeout` の残り時間（ミリ秒の整数）を環境変数 `SEM_REFACTOR_BACKEND_TIMEOUT_MS` で子プロセスに渡す。TypeScript のバックエンドは、起動の時点からその時間を締め切りとし、tsserver への各要求の時間を「締め切りまでの残り＋1秒」にする（固定の 100 秒をやめる）。CLI の締め切りが先に来るので、時間切れは統合核の `BACKEND_TIMEOUT` になる。
			変数がない、または正の10進の整数でないときは、今の 100 秒のままにする（直接の起動とテストの互換）。
			"""
		acceptance: [
			"`SEM_REFACTOR_BACKEND_TIMEOUT_MS` を 1500 にして、応答しない偽の tsserver でバックエンドを直接起動すると、100 秒を待たずに（数秒で）`ENGINE_ERROR`（`no_response`）で終わる。変数がない・不正なときの要求ごとの時間は 100 秒（単体のテスト）",
			"`--timeout` が 100 を超えるとき、要求ごとの時間が 100 秒を超える（単体のテストで、残り時間から計算した値を確かめる）",
			"統合核から `--timeout 2` で、応答しない偽の tsserver を使う TypeScript の操作が `BACKEND_TIMEOUT`（終了コード4、`details.timeout` が 2）になる",
			"統合核が子プロセスに `SEM_REFACTOR_BACKEND_TIMEOUT_MS` を渡し、その値が `--timeout` 以下の正の整数である（Python の偽のバックエンドで確かめる）",
		]
	}
	"R-04": {
		title: "新しい誤りと警告が、表と文書に載る"
		acceptance: [
			"`MOVE_BREAKS_BARREL` が `ERROR_EXIT_CODES`（3）、バックエンドの HINTS、`docs/reference.md` の誤りの表にあり、`test_reference_matches_cli_help_and_errors` が通る",
			"`BARREL_NOT_VERIFIED` が `docs/reference.md` の警告の表にある",
			"README の既知の制限から、barrel の参照が黙って壊れうる文と、要求が 100 秒で切れる文と、複数行の import の検査の文が、今の動きに合う文に替わり、e2e の印の付いた囲みは変わらない",
		]
	}
}

failures: {
	"F-01": {
		title: "残る参照の破損を確かめられないときは、警告を出してプレビューに残す"
		text:  "検証の tsserver が診断の要求を拒む・知らない・不正な応答を返す・終わるなど、残る参照の型の誤りを確かめられないときは、計画を止めずに、確かめられなかったファイルごとに `BARREL_NOT_VERIFIED` の警告（`path` 付き）を出す（epic-00026 F-02）。CLI の締め切りによる `BACKEND_TIMEOUT` と `BACKEND_RACE` は、警告にせずそのまま誤りにする。"
	}
	"F-02": {
		title: "既存の安全の検査を弱めない"
		text:  "内容のハッシュ、`started_at_ns` に対する mtime・ctime の確かめ（`BACKEND_RACE`）、文脈の分離（`context_mixed`）、プラグインの事前の停止、境界、対象に書かないこと、tsserver と一時ディレクトリを残さないことは、今のまま保つ。既存のテストを消したり緩めたりしない（epic-00026 F-03）。"
	}
	"F-03": {
		title: "検証のために対象を汚さない"
		text:  "移動の後の内容は tsserver の記憶の中（`updateOpen` の内容）でだけ使い、対象にも対象の中の一時の場所にも書かない。検証の tsserver は応答の前に止める。"
	}
}

constraints: [
	"CLI の JSON の形、終了コード、既存の誤りのコードの意味を変えない（epic-00026 constraints）。新しいコードは `MOVE_BREAKS_BARREL`（誤り）と `BARREL_NOT_VERIFIED`（警告）だけ",
	"要求の JSON、起動の argv、`sem-refactor.backend/v1` の版を変えない。`SEM_REFACTOR_BACKEND_TIMEOUT_MS` は epic-00002 D-03 への追加として iss-00029 の design に記録し、epic-00002 は書き換えない",
	"backend.mjs は `pnpm run build` の結果と一致させる（CI のビルドの一致の検査）",
	"テストは一時ディレクトリの中だけで対象と状態ディレクトリを作り、子プロセスの環境は許可した変数だけを渡し、実行の出力に環境変数の値を出さない（iss-00015 の e2e と同じ）",
]

decisions: [
	"`--timeout` の渡し方は環境変数 `SEM_REFACTOR_BACKEND_TIMEOUT_MS`（起動の時の残り時間）、要求ごとの時間は「残り＋1秒」、変数がない・不正なら 100 秒（統括の回答、2026-12-04、msg_6f7890a86869）",
	"epic-00026 R-10 の受け入れの「`TIMEOUT` の誤り」は `BACKEND_TIMEOUT` と読む（同じ回答）",
	"`errors.py` への `MOVE_BREAKS_BARREL` の追加、`backend.py` の HINTS への追加、警告 `BARREL_NOT_VERIFIED`、README の既知の制限の文の最小の書き換えを iss-00029 で行う（同じ回答）",
	"検出の対象は `export *` の barrel に限らず、移した名前への残る参照の全体とし、移動の前後の診断の差で判定する（barrel の判定だけに頼らない方が漏れが少なく、移動先も出す barrel の誤検出もない。タスク担当、2026-12-04）",
	"バンドルの import の検査は vitest の新しいテストに置き、Python の既存の正規表現のテストは消さずに残す（タスク担当、2026-12-04）",
]
