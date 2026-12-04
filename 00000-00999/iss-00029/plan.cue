package spec

// 計画（Issue）。作業しながら、手順の status をここで更新する。

goal: "TypeScript のバックエンドの3つの弱い点（残る参照の黙った破損、複数行の import の検査、固定の 100 秒）を、失敗を再現するテストを先に書いて直し、最終品質ゲートと PR の CI に合格する。"

// 各手順は TDD（tdd スキル）で、先にテストを書いて失敗を見てから実装する。各手順の終わりに test_commands を通し、backend.mjs をビルドし直してコミットする。
// 開始のコミットは main の 20faa5c（ブランチ chemitaro/iss-00029）。Node.js 20 以上を PATH の先頭に置いて実行する（機械のパスはコミットしない）。
// 統合核から CLI を子プロセスで起動する新しいテストは、iss-00015 の e2e と同じく、許可した環境変数だけを渡し、出力に環境変数の値を出さない。対象と状態ディレクトリ（SEM_REFACTOR_STATE_DIR）は一時ディレクトリの中に作る。
steps: {
	"S-01": {title: "要求ごとの時間（D-03、D-06 の応答しない偽の tsserver）: backend.py が SEM_REFACTOR_BACKEND_TIMEOUT_MS を渡す、TS の締め切りの部品と TsServer の要求ごとの時間、engineEnvironment で除く。確かめ: T-01、T-02、T-03。完了: test_commands が通り、backend.mjs がビルドと一致する。区切りのレビューなし", realizes: ["R-03", "F-02"], status: "done", session: "impl"}
	"S-02": {title: "バンドルの指定子の検査（D-04）: vitest の構文木の収集の部品とテスト。確かめ: T-04。完了: test_commands が通る。区切りのレビューなし", realizes: ["R-02"], status: "done", after: ["S-01"], session: "impl"}
	"S-03": {title: "残る参照の検出（D-01、D-02、D-06 の barrel の fixture と診断を拒む mode）と、誤り・警告の表と文書（D-05）: movesymbol.ts、検証の部品、tsserver.ts の要求の型、errors.py と backend.py の HINTS、docs/reference.md、README の既知の制限。確かめ: T-05、T-06、T-07、T-08。完了: test_commands が通り、すべての受け入れの条件にテストがある。区切りのレビューなし", realizes: ["R-01", "R-04", "F-01", "F-02", "F-03"], status: "done", after: ["S-02"], session: "impl"}
}

tests: {
	"T-01": {title: "締め切りの部品（vitest）: SEM_REFACTOR_BACKEND_TIMEOUT_MS がない・空・0・負・小数・数字以外・先頭の 0 で要求ごとの時間が 100_000、1500 なら残り＋1000 以下で 100_000 未満、200_000 なら 100_000 を超える、2^31-1 を超えない。TsServer が要求ごとにこの値で時計を張る（偽の時計か短い値で、no_response になることを確かめる）", verifies: ["R-03"]}
	"T-02": {title: "直接の起動（pytest、node と偽のエンジン）: 応答しない偽の tsserver の対象で SEM_REFACTOR_BACKEND_TIMEOUT_MS=1500 の rename-symbol（または move-symbol）が数秒（例 15 秒の上限）で ENGINE_ERROR（no_response）で終わり、tsserver の pid が残らない。tsserver の子の環境にこの変数がない（偽の tsserver が環境を書き出す mode で確かめる）", verifies: ["R-03", "F-02"]}
	"T-03": {title: "統合核（pytest）: Python の偽のバックエンドが受け取った SEM_REFACTOR_BACKEND_TIMEOUT_MS が --timeout 以下の正の整数（値そのものは出力しない比較）。統合核から --timeout 2 で、応答しない偽の tsserver の TypeScript の操作が BACKEND_TIMEOUT（終了コード4、details.timeout が 2）、plans/ が増えない、tsserver の pid が残らない", verifies: ["R-03", "F-02"]}
	"T-04": {title: "バンドルの指定子（vitest）: 1行と複数行の import { a, b } from \"fs\" で同じ [\"fs\"]、export … from・import()・require() も集める、backend.mjs の指定子が空でなくすべて node: で始まり、複数行の import の指定子を含む。Python の既存のテストも通る", verifies: ["R-02"]}
	"T-05": {title: "barrel の拒否（統合核から、TypeScript 5.5.4・5.9.3・6.0.3）: export * の barrel から移す名前を import するファイル（複数行の import）がある fixture の move-symbol が MOVE_BREAKS_BARREL（終了コード3、details の path・line・code）で、plans/ が増えず、対象の木が変わらず、TMPDIR に sem-refactor-ts- が残らず、tsserver の pid が残らない。名前空間の import（import * as all）で使うファイルだけがある場合も同じく止まる", verifies: ["R-01", "F-02", "F-03"]}
	"T-06": {title: "壊れない場合と回帰（統合核から、5.5.4・5.9.3・6.0.3）: barrel が移動先も export * していて残る参照が解決できる fixture で、プレビューが成功し MOVE_BREAKS_BARREL も BARREL_NOT_VERIFIED もなく、apply の後に tsc --noEmit が通る。移動の前から型の誤りがある残る参照のファイルでは止まらない（差だけを見る）。iss-00013 の move-symbol の既存のテスト（期待のソース、警告、creates、BACKEND_RACE、文脈の分離）がそのまま通り、symbol の fixture の移動（既存のファイル、新しいファイル、新しいディレクトリの下の新しいファイル）で MOVE_BREAKS_BARREL も BARREL_NOT_VERIFIED も出ない。symbol の fixture は `src/index.ts` の名前付きの再エクスポートを通る参照（D-01 の (b)）を持ち、検証の tsserver が文脈ごとに1つ増えるので、既存の move-symbol のテストの `assert_tsservers_stopped` の件数だけは新しい数（各文脈の計算と検証の合計）に合わせる（すべてが止まっていることの確かめは保つ。緩めではなく、起動の数の期待の更新）。利用側が移動元を直接 import するだけの移動（barrel の fixture で barrel のファイルと利用を消した写し）では検証の tsserver を起動しない（pid を書く包みで起動の数を数える）", verifies: ["R-01", "F-02"]}
	"T-07": {title: "確かめられない場合（偽のエンジン、統合核から）: 残る参照があり、偽の tsserver が semanticDiagnosticsSync を拒む（または知らない命令と答える）と、プレビューが成功し、警告に BARREL_NOT_VERIFIED（そのファイルの path）が1つずつ出る。検証の session の tsserver の pid が残らない", verifies: ["F-01", "F-03"]}
	"T-08": {title: "表と文書（pytest）: test_reference_matches_cli_help_and_errors が MOVE_BREAKS_BARREL（3）を含めて通る、docs/reference.md の警告の表に BARREL_NOT_VERIFIED がある、README の既知の制限に 100 秒・barrel が黙って壊れる・複数行の import の検査の文がなく、MOVE_BREAKS_BARREL と --timeout の文がある、README の e2e のテスト（test_docs、test_readme_e2e_support）が通る", verifies: ["R-04"]}
}

verification: """
	各手順で test_commands を通してからコミットする。区切りのレビューは置かない（3手順で、各手順は独立したテストで固まり、最終品質ゲートが全体を見るため）。
	最後に final-quality-gate を開始のコミット 20faa5c から1回行い、PR の CI（Linux・macOS × Python 3.11・3.14 の checks と Linux・macOS の e2e の6つ）の合格を確かめる。
	"""

rollback: "PR のマージのコミットを revert すれば元に戻る（barrel の検証、締め切りの受け渡し、新しいコード、文書の文がなくなる）。"

exit: "PR の CI が合格し、最終品質ゲートの closure.md が合格のコミットを指し、統括に報告した（マージは統括）。"

gates: {
	checkpoints: {}
	final_quality_gate: {
		scope:        "開始のコミット 20faa5c から S-03 の終わりまでの全変更"
		perspectives: ["requirements-closure", "test-adequacy", "process-safety（検証の tsserver の起動・停止、子孫と一時ディレクトリを残さない、時間切れの経路）", "context-isolation（検証の session の内容を計画に混ぜない、updateOpen が対象に書かない）", "target-non-pollution（init-00001 R-01）", "public-oss-boundary（環境変数の値を出力しない、機械固有のパスを入れない）", "ci-portability（macOS と Linux、ビルドの再現）"]
		test_commands: [
			"uv sync --locked",
			"cd backends/typescript && pnpm install --frozen-lockfile && pnpm run check",
			"cd backends/typescript && pnpm run build && cd ../.. && git diff --exit-code -- src/sem_refactor/backends/typescript/backend.mjs",
			"uv run ruff check",
			"uv run ruff format --check",
			"uv run pyright",
			"CI=1 uv run pytest",
			"uv build --wheel --out-dir <一時ディレクトリ> && python3 -c 'import sys, zipfile, glob; n = zipfile.ZipFile(glob.glob(sys.argv[1] + \"/*.whl\")[0]).namelist(); sys.exit(0 if \"sem_refactor/backends/typescript/backend.mjs\" in n else 1)' <一時ディレクトリ>",
			"git diff --check 20faa5c",
		]
		record_paths:   []
		second_opinion: "none"
		reviewer:       "quality-gate-reviewer opus / medium"
	}
	merge:            "agent"
	merge_permission: "本人の言葉『このMVPの作成についてはプルリクエストのマージ許可を統括あなた自身に付与します。ユーザーはプルリクエストを確認しないし、マージ可否の判断もしません。あなた自身で自己診断して進めてください。』（2026-12-04、統括セッションの会話。統括の依頼書）。マージは統括が行う"
}

// record_paths が空なのは、報告（report.md）と仕様が SpecDock のカタログ（自動の保存）にあり、PR のブランチに記録だけのコミットが要らないため。
// test_commands は Node.js 20 以上が PATH の先頭にある端末で実行する（CI=1 で TypeScript のテストを飛ばさない）。TypeScript の版の行列（5.1.6・5.5.4・5.9.3・6.0.3）は pytest の中で回る。e2e のジョブ（tests/e2e）は CI=1 uv run pytest に含まれる。
// main が先に進んだら、PR の前に `git merge origin/main` で取り込み、test_commands を通し直す（force push と rebase の公開はしない）。

execution: {
	sessions: {
		spec: {task: "仕様化と、最終品質ゲート・PR（タスク担当）", model: "opus", effort: "medium", rationale: "統括（Opus 5.5、run_ba7f3dbc9ec4）が起動。方針 §2 のタスク担当 × standard"}
		impl: {task: "S-01〜S-03 の実装（implement に従う。Orca の worker、provider codex）", model: "gpt-6.2-sol", effort: "medium", rationale: "方針 §2 の実装担当（テストで確かめられる実装）× standard。本人の言葉（2026-12-04、統括の依頼書）:『コーディングについては基本的にGPT-6.2ソルを活用するようにしてください。』。手順が3つでタスク担当と別の提供元なので、別のセッションにする"}
	}
	reviews: {
		spec: {role: "仕様のレビュー（spec-reviewer）", after: "S-01", model: "opus", effort: "medium"}
		gate: {role: "最終品質ゲート（quality-gate-reviewer）", after: "S-03", model: "opus", effort: "medium"}
	}
}

// 仕様のレビューは実装の前に行う。CUE の reviews.after は手順を指す必要があるので S-01 と書くが、実際の時機は S-01 の前。
