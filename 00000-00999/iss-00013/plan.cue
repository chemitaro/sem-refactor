package spec

// 計画（Issue）。作業しながら、手順の status をここで更新する。

goal: "TypeScript の move-symbol（既存・新しいファイル、TS 5.5 以上）と、複数の tsconfig の文脈による rename-symbol、どの操作でも文脈が混ざらないことの確かめを、fixture と macOS・Linux の CI で確かめて main に入れる。"

// 各手順は TDD（tdd スキル）で、先にテストを書いて失敗を見てから実装する。各手順の終わりに、その時点の test_commands を通し、backend.mjs をビルドし直してコミットする。
// 開始のコミットは 1e7732b（main、iss-00012 のマージ）。手元で Node.js 20 以上が PATH の先頭にない開発機では、先頭に置いて実行する（機械のパスはコミットしない）。
steps: {
	"S-01": {title: "部品: tsserver.ts の要求の型（D-01）、contexts.ts の contextContains・runInContexts の文脈の分離の確かめ・mergeContextEdits の newFiles と creates（D-02）、typescript-5.5 の devDependencies とテストの仕組みの版の一覧（D-05）、偽のエンジン engines/contexts.js の synchronizeProjectList と needFileNameList の応答（move-file のテストが通るため）。rename と move-symbol はまだ変えない。確かめ: T-01、T-02、T-05 の move-file の回帰。完了: test_commands が通る。区切りのレビューなし", realizes: ["R-05", "F-03", "F-08"], status: "done", session: "impl"}
	"S-02": {title: "rename-symbol の置き換え（rename.ts、D-03）: 文脈の部品で計算し open しない、file_not_in_context、警告の改め。symbol の fixture の rename-contexts の期待と、統合核からの3つの版の結合、--tsconfig の指定、偽のエンジンによる rename の食い違い、iss-00011 のテストの改め。backend.mjs のビルド。確かめ: T-03、T-04、T-05、T-06 の rename の部分。完了: test_commands が通る。区切りのレビュー CP-1（文脈の部品の拡張と rename の置き換えの固定）", realizes: ["R-02", "R-03", "R-04", "R-05", "F-03", "F-05", "F-06", "F-08"], status: "done", after: ["S-01"], session: "impl"}
	"S-03": {title: "move-symbol（movesymbol.ts、D-04）と main.ts の振り分け、backend.mjs のビルド。要求の検証、版の条件、シンボルと範囲の選び方、移動先の同名、文脈ごとの計算、creates、incomplete_move を、vitest と直接の起動で固める。test_move_symbol_is_not_implemented の置き換え。確かめ: T-07、T-08、T-09、T-10。完了: test_commands が通る。区切りのレビューなし", realizes: ["R-01", "R-03", "F-01", "F-02", "F-04", "F-05", "F-06", "F-07", "F-08"], status: "doing", after: ["S-02"], session: "impl"}
	"S-04": {title: "move-symbol の fixture の期待（D-05）と、統合核から通した3つのケースのプレビュー→apply→期待→tsc --noEmit と木の不変を 5.5.4・5.9.3・6.0.3 で、5.1.6 の拒否を統合核から、偽のエンジンによる move-symbol の食い違い。README の TypeScript の段落（D-06）。確かめ: T-06 の move-symbol の部分、T-09 の統合核の部分、T-11。完了: test_commands が通り、全受け入れの条件にテストがある", realizes: ["R-01", "R-03", "R-04", "R-05", "F-03", "F-04"], status: "todo", after: ["S-03"], session: "impl"}
}

tests: {
	"T-01": {title: "mergeContextEdits の newFiles（vitest）: 2つの文脈が同じ新しいファイルの全文を出すと creates が1つで base_hashes に入らない、違う全文なら conflicts（context_mismatch、tsconfigs と sha256）でそのパスは creates にない、空の全文は編集なし、newFiles にないないファイルへの編集は UNSUPPORTED_TARGET、既存のファイルの統合は iss-00012 のまま", verifies: ["F-03", "R-01"]}
	"T-02": {title: "文脈の分離: vitest の純粋な判定（文脈のプロジェクト・外部プロジェクトの名前・推移的な references の先は許し、推論のプロジェクトとほかの構成済みのプロジェクトは context_mixed、showConfig の失敗は許さない）と、実際の tsserver（typescript 6.0.3）で runInContexts の compute が tsconfig.json の下のファイルを open すると ENGINE_ERROR（context_mixed、details.projects に tsconfig.json）。偽のエンジンが余分なプロジェクトを返すと、統合核から ENGINE_ERROR（context_mixed）で plans/ が増えない", verifies: ["R-05", "F-08"]}
	"T-03": {title: "複数の文脈の rename の端から端（統合核から、TS 5.1.6・5.9.3・6.0.3）: symbol の fixture の src/shapes.ts の area → surface で、src と test/ の参照と barrel の import（import { surface as barrelArea }。外に出る別名と export { barrelArea, Circle } は保つ）が変わり Circle の area は変わらず、プレビュー→apply の後のソースが期待と一致し、tsc --noEmit -p tsconfig.test.json が通る。プレビューの前後の木の写し取りが同じ、TMPDIR の下に sem-refactor-ts- が残らない、pid を書く包みの tsserver の pid がない、文脈の確かめが通る（tsconfig.test.json の文脈で context_mixed にならない）。leftover_patterns が [\"area\"]", verifies: ["R-02", "R-03", "R-04", "R-05"]}
	"T-04": {title: "rename の文脈の選び方（統合核から、6.0.3）: --tsconfig tsconfig.json だけで test/ が変わらず TSCONFIG_NOT_SEARCHED の警告に tsconfig.test.json。--tsconfig なしで TSCONFIG_NOT_SEARCHED が出ない", verifies: ["R-02"]}
	"T-05": {title: "回帰と境界: iss-00011 の rename-symbol のテスト（期待のソース、文字列・コメント、同名の別クラス、NAME_CONFLICT、BACKEND_RACE、プラグインの事前の停止、tsserver の停止）が、R-02 の受け入れの3つ目の3つの改め（TSCONFIG_NOT_SEARCHED が出ない、事前の停止の missing が file_not_in_context で設定のない場合の no_tsconfig を足す、linked_standard が成功しプラグインの印がない）以外は変えずに通る。iss-00012 の move-file のテストがそのまま通る。どの文脈にも入らないファイル（tsconfig の include の外）の rename が UNSUPPORTED_TARGET（file_not_in_context）", verifies: ["R-02", "F-05", "F-06", "F-08"]}
	"T-06": {title: "食い違い（統合核から、偽のエンジン engines/contexts.js）: 2つの文脈が同じファイルに違う rename の結果、または同じ新しいファイルに違う move-symbol の全文を返すと PLAN_CONFLICT（details.conflicts[].backend.reason が context_mismatch、contexts に2つの tsconfig）で、plans/ が増えない", verifies: ["F-03"]}
	"T-07": {title: "move-symbol の要求の検証（vitest と直接の起動、6.0.3）: from・to の絶対・.. ・空の成分、node_modules（outside_project）、拡張子の誤りと .d.ts、symbol の . と識別子でない名前、from がない・リンク、to が from と同じ・同じファイル・リンク・ディレクトリ・大文字小文字だけ違う別名で既存のファイルに当たる、で INVALID_REQUEST か UNSUPPORTED_TARGET。to の途中がファイルで DESTINATION_EXISTS。どれも tsserver を起動しない（pid を書く包みの pid のファイルがない）", verifies: ["F-07"]}
	"T-08": {title: "move-symbol のシンボルと移動先（直接の起動、6.0.3。範囲の選び方は vitest も）: ない名前で SYMBOL_NOT_FOUND、import の別名で UNSUPPORTED_TARGET（alias）、export default で default_export（kindModifiers でなく宣言の頭の本文で判定。コメントの中の default では止まらない）、直接の再エクスポート src/reexport.ts がある状態の area の移動で reference_not_updated（path src/reexport.ts）、同じファイルに書き換わる import と書き換わらない直接の再エクスポートがある場合も reference_not_updated、export const unit = 1, double = 2 の unit で multiple_declarations、移動先に同名の宣言、または同名の import の別名があると DESTINATION_EXISTS（path、existing）。範囲の選び方（vitest）: selectionRange の連鎖のファイル全体のすぐ内側、JSDoc を含む範囲、連鎖が短いと unsupported_declaration", verifies: ["F-01", "F-02"]}
	"T-09": {title: "版の条件: vitest で 5.4.5 は拒否、5.5.0・5.5.4・6.0.3 は許す。直接の起動で 5.1.6 の対象は UNSUPPORTED_ENGINE（move_symbol_version、minimum 5.5.0、version 5.1.6）で tsserver を起動しない。統合核から 5.1.6 の対象で UNSUPPORTED_ENGINE で plans/ が増えない。同じ 5.1.6 の対象で rename-symbol は成功する", verifies: ["F-04"]}
	"T-10": {title: "内容の一致と文脈の境界（直接の起動、6.0.3）: started_at_ns の後に移動元の内容を mtime を保って書き換えると BACKEND_RACE、started_at_ns を今より後にすれば成功する。プラグインの宣言で UNSUPPORTED_TARGET（tsserver を起動しない）。移動先が test/ の既存のファイルで、tsconfig.json の文脈が移動元を含み移動先を含まないと UNSUPPORTED_TARGET（target_not_in_context）。どの文脈にも入らない移動元で file_not_in_context。偽のエンジンが既存のファイルに isNewFile を付けると ENGINE_ERROR（unexpected_new_file）、移動元の編集を返さないと ENGINE_ERROR（incomplete_move）", verifies: ["F-05", "F-06", "F-08"]}
	"T-11": {title: "move-symbol の端から端（統合核から、TS 5.5.4・5.9.3・6.0.3）: area → src/geometry.ts（既存）、Circle → src/circle.ts（新しい、同じディレクトリ）、Circle → src/models/circle.ts（新しい、別のディレクトリ）で、移動元・移動先・src/app.ts の相対と @/ の import・barrel・test/ の import が変わり、新しいファイルは creates に入り、プレビュー→apply の後のソースが期待と一致し、tsc --noEmit -p tsconfig.test.json が通る。プレビューの前後の木の写し取りが同じ（移動先の新しいファイルが増えない）、TMPDIR の後片付け、tsserver の pid がない。base_hashes が編集の全前パス、engine が tsserver と版、leftover_patterns が空でプレビューに LEFTOVER_REFERENCE がない", verifies: ["R-01", "R-03", "R-04", "R-05"]}
}

verification: """
	各手順で test_commands を通してからコミットする。CP-1（S-02 の後）で code-reviewer が、文脈の部品の拡張（分離の確かめ、含むかの確かめ、creates の突き合わせ）と rename の置き換え（open しない、文脈の選び方、誤りの変化）を確かめる。
	最後に final-quality-gate を開始のコミット 1e7732b から1回行い、PR の CI（ubuntu-latest と macos-latest、Python 3.11 と 3.14、Node.js 24）の合格を確かめる。
	"""

rollback: "move-symbol と rename の置き換えを足す PR なので、マージのコミットを revert すれば元に戻る（TypeScript の move-symbol は not_implemented、rename-symbol は単一の文脈に戻る）。"

exit: "PR の CI が合格し、最終品質ゲートの closure.md が合格のコミットを指し、統括がマージした。"

gates: {
	checkpoints: {
		"CP-1": {
			last_step: "S-02"
			range:     "開始のコミット 1e7732b から S-02 の終わりのコミットまで"
			reviewers: ["code-reviewer（Claude）opus / medium"]
			reason:    "文脈の分離の確かめと creates の突き合わせは move-symbol（S-03・S-04）の土台で、rename の置き換えは既存の振る舞いを変えるので、move-symbol を積む前に固める"
		}
	}
	final_quality_gate: {
		scope:        "開始のコミット 1e7732b から S-04 の終わりまでの全変更"
		perspectives: ["requirements-closure", "test-adequacy", "process-safety（tsserver の起動・停止、子孫と一時ディレクトリを残さない）", "context-isolation（open しないこと、分離の確かめ）", "target-non-pollution（init-00001 R-01）", "public-oss-boundary", "ci-portability（macOS と Linux、ビルドの再現）"]
		test_commands: [
			"uv sync --locked",
			"cd backends/typescript && pnpm install --frozen-lockfile && pnpm run check",
			"cd backends/typescript && pnpm run build && cd ../.. && git diff --exit-code -- src/sem_refactor/backends/typescript/backend.mjs",
			"uv run ruff check",
			"uv run ruff format --check",
			"uv run pyright",
			"CI=1 uv run pytest",
			"uv build --wheel --out-dir <一時ディレクトリ> && python3 -c 'import sys, zipfile, glob; n = zipfile.ZipFile(glob.glob(sys.argv[1] + \"/*.whl\")[0]).namelist(); sys.exit(0 if \"sem_refactor/backends/typescript/backend.mjs\" in n else 1)' <一時ディレクトリ>",
			"git diff --check 1e7732b",
		]
		record_paths:   []
		second_opinion: "none"
		reviewer:       "quality-gate-reviewer opus / medium"
	}
	merge:            "agent"
	merge_permission: "本人の言葉『このMVPの作成についてはプルリクエストのマージ許可を統括あなた自身に付与します。ユーザーはプルリクエストを確認しないし、マージ可否の判断もしません。あなた自身で自己診断して進めてください。』（2026-12-04、統括セッションの会話。統括の依頼書）。マージは統括が行う"
}

// record_paths が空なのは、報告（report.md）と仕様が SpecDock のカタログ（別のブランチ、自動の保存）にあり、PR のブランチに記録だけのコミットが要らないため。
// test_commands は Node.js 20 以上が PATH の先頭にある端末で実行する（CI=1 で TypeScript のテストを飛ばさない）。CI の行列は変えず、版の回帰は pytest の中で回す（ci.yml は変えない見込み。変えるなら最小にする）。
// main が先に進んだら、PR の前に `git merge origin/main` で取り込み、test_commands を通し直す（force push と rebase の公開はしない）。

execution: {
	sessions: {
		spec: {task: "仕様化と、区切りのレビュー・最終品質ゲート・PR（タスク担当）", model: "opus", effort: "medium", rationale: "統括（Opus 5.5 / medium、run_ba7f3dbc9ec4）が起動。方針 §2 のタスク担当 × standard"}
		impl: {task: "S-01〜S-04 の実装（implement に従う。Orca の worker、provider codex）", model: "gpt-6.2-sol", effort: "medium", rationale: "方針 §2 の実装担当（テストで確かめられる実装）× standard。本人の言葉（2026-12-04、統括の依頼書）:『コーディングについては基本的にGPT-6.2ソルを活用するようにしてください。』。手順が4つでタスク担当と別の提供元なので、別のセッションにする"}
	}
	reviews: {
		spec: {role: "仕様のレビュー（spec-reviewer）", after: "S-01", model: "opus", effort: "medium"}
		code: {role: "区切りのレビュー CP-1（code-reviewer）", after: "S-02", model: "opus", effort: "medium"}
		gate: {role: "最終品質ゲート（quality-gate-reviewer）", after: "S-04", model: "opus", effort: "medium"}
	}
}

// 仕様のレビューは実装の前に行う。CUE の reviews.after は手順を指す必要があるので S-01 と書くが、実際の時機は S-01 の前。
