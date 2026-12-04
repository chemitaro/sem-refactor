package spec

// 計画（Issue）。作業しながら、手順の status をここで更新する。

goal: "TypeScript のバックエンドの土台と rename-symbol・doctor を、TS 5.1.6・5.9.3・6.0.3 の fixture と、macOS・Linux の CI で確かめて main に入れる。"

// 各手順は TDD（tdd スキル）で、先にテストを書いて失敗を見てから実装する。各手順の終わりに、その時点の test_commands を通してコミットする。
// 開始のコミットは 7ae5784（main、iss-00007 のマージ）。手元で Homebrew の node が壊れている開発機では、PATH の先頭に Node.js 20 以上を置いて実行する（機械のパスはコミットしない）。
steps: {
	"S-01": {title: "土台: backends/typescript（package.json・pnpm-lock・tsconfig・biome・vitest・esbuild のビルド）、main.ts・request.ts・errors.ts（D-02。move-file・move-symbol は not_implemented、rename-symbol と doctor は仮に not_implemented）、ビルドした backend.mjs、backend.py の TYPESCRIPT_BACKEND と既存のテストの直し（D-01）、CI と README の開発の節、tests/typescript_support.py の Node.js と版の用意（D-08 の前半）。確かめ: T-01、T-02、T-03。完了: test_commands が通る。区切りのレビューなし", realizes: ["R-05", "F-07"], status: "done", session: "impl"}
	"S-02": {title: "エンジンの解決・境界・版（engine.ts）、設定の探索・標準の設定・プラグイン（tsconfig.ts）、TypeScript の doctor（doctor.ts）（D-03 の解決、D-04、D-07）。rename-symbol はまだ not_implemented。確かめ: T-04、T-05、T-06（doctor の直接の起動・CLI と、engine.ts・tsconfig.ts の関数の vitest）。完了: test_commands が通る。区切りのレビューなし", realizes: ["R-01", "R-03", "F-01", "F-05"], status: "done", after: ["S-01"], session: "impl"}
	"S-03": {title: "tsserver の起動・枠・対話・停止（tsserver.ts、D-03）、編集の変換・内容の一致（changes.ts、D-06）、rename-symbol（rename.ts、D-05）と、6.0.3 で動く最小の改名の fixture。確かめ: T-07、T-08、T-09、T-12、T-13、T-15。完了: test_commands が通る。区切りのレビュー CP-1（iss-00012・iss-00013 が使う部品と rename-symbol の契約の固定）", realizes: ["R-01", "R-02", "F-01", "F-02", "F-03", "F-04", "F-05", "F-06"], status: "done", after: ["S-02"], session: "impl"}
	"S-04": {title: "fixture と期待のファイルの拡充（D-08 の後半）、統合核から通したプレビュー→apply→tsc --noEmit と木の不変を TS 5.1.6・5.9.3・6.0.3 で、残りと警告。確かめ: T-10、T-11、T-14。完了: test_commands が通り、全受け入れの条件にテストがある", realizes: ["R-01", "R-02", "R-04"], status: "done", after: ["S-03"], session: "impl"}
}

tests: {
	"T-01": {title: "ビルド: pnpm run build の後に backend.mjs の git diff がない。backend.mjs の import・require・動的 import が node: の接頭辞の標準のモジュールだけ（pytest が出力の文字列を調べる）。uv build --wheel の結果に sem_refactor/backends/typescript/backend.mjs がある（test_commands と CI の手順）。tests/test_development.py が CI の Node.js・pnpm・check・build の差分の手順と README の TypeScript の開発の手順を確かめる", verifies: ["R-05"]}
	"T-02": {title: "要求の検証（vitest と backend.mjs の直接の起動）: 鍵の欠け・余分、protocol の違い、知らない operation、root が相対・実パスでない・ない、args の鍵の違い・空の文字列、options の知らない鍵・tsconfigs が文字列のリストでない、started_at_ns が数でない・負・小数・2回現れる、で INVALID_REQUEST（終了の状態1、応答の鍵がちょうど protocol・ok・error）。2^53 を超える started_at_ns が BigInt で正確に読める（vitest）。move-file と move-symbol は UNSUPPORTED_TARGET（reason not_implemented）。どれも tsserver を起動しない", verifies: ["F-07"]}
	"T-03": {title: "既存のテストの直し: TYPESCRIPT_BACKEND を存在しないパスに差し替えると typescript の起動が BACKEND_START_FAILED（not_installed）、node がなければ node_not_found。doctor の既定の登録のテストが、typescript の結果を差し替えた状態で今の期待を保つ。CI が空でない環境で Node.js かテスト用の版がないとき、TypeScript のテストが失敗になる（typescript_support の判定の単体）", verifies: ["R-05"]}
	"T-04": {title: "エンジンの解決（backend.mjs の doctor の直接の起動と、engine.ts の vitest）: fixture に 6.0.3 を写すと tsserver が ok で場所が node_modules/typescript/lib/tsserver.js、版 6.0.3。typescript がない → not_found、親のディレクトリにだけある → outside_root、Git の worktree の最上位にあり root がその下のディレクトリ → 解決できる、version 5.0.4・7.0.2 → version、lib/tsserver.js がない → tsserver_missing、Node.js の主版 19（vitest で版の判定の関数）→ node_version。どれも resolveEngine が UNSUPPORTED_ENGINE（reason）を投げる", verifies: ["R-01", "F-01"]}
	"T-05": {title: "設定とプラグイン（tsconfig.ts の関数を一時ディレクトリで呼ぶ vitest と、doctor の直接の起動）: 探索が node_modules・.git・リンクのディレクトリに入らず tsconfig*.json・jsconfig*.json を並べる。標準の設定が下のディレクトリの tsconfig.json を優先し、なければ jsconfig.json、どちらもなければ no_tsconfig。tsconfigs の指定に標準の設定がない → tsconfig_context_not_supported、外・.. を含む指定 → INVALID_REQUEST。compilerOptions.plugins を直接・extends 先・references 先で宣言した設定が verified: true で見つかる。--showConfig が失敗する設定（入力のない TS18003、未知の compiler option の TS5023、単一引用符の TS1327）は、本文に関わらず verified: false（探索の名前に合わない base.json を extends し、標準の設定が TS5023 か TS1327 で失敗し base.json にだけプラグインがある場合を含む）。どの場合も偽のプラグインの印のファイルがない（tsc --showConfig が読み込まない）", verifies: ["F-05", "F-02"]}
	"T-06": {title: "doctor（CLI の sem-refactor doctor --root <fixture> --language typescript と直接の起動）: node・tsserver・tsconfig・tsconfig_plugins の順で ok と message。typescript なし・外・版 5.0.4／7.0.2・tsserver.js なしで tsserver が error と hint、tsconfig なしで warning、プラグインの宣言と判定できない設定で warning（印のファイルなし）。doctor の前後で対象の木が変わらない。封筒は ok: true、終了コード0", verifies: ["R-03"]}
	"T-07": {title: "枠と対話（vitest）: Content-Length の電文が1バイトずつ・2つまとめて・多バイト文字の途中で分かれて届いても正しく読める。見出しの誤りで ENGINE_ERROR。request_seq の対応、event を捨てる、success が偽で Unrecognized JSON command なら UNSUPPORTED_ENGINE、ほかは ENGINE_ERROR、子の終了で待っている要求が ENGINE_ERROR（exited）", verifies: ["F-01", "F-03"]}
	"T-08": {title: "tsserver の停止と誤り（直接の rename-symbol の起動、偽のエンジン）: 起動してすぐ終わる tsserver → ENGINE_ERROR（exited）、すべてに Unrecognized JSON command を返す tsserver → UNSUPPORTED_ENGINE（unsupported_command）、configure の後に応答しない tsserver → 短くした時間切れで ENGINE_ERROR（no_response。vitest の TsServer の単体）。pid を書く包みの tsserver（6.0.3）で、成功の rename-symbol と誤り（SYMBOL_NOT_FOUND）の応答の後に、その pid のプロセスがない。tsserver に渡す環境に TSS_LOG がない（包みが環境を書く）", verifies: ["R-01", "F-03"]}
	"T-09": {title: "編集の変換と内容の一致: 位置の変換と適用の単体（vitest。CRLF、単独の \\r、\\u2028、サロゲートの組の後の列、BOM の付いたファイル、重複の除去、重なりで ENGINE_ERROR、本文の外の位置で ENGINE_ERROR）。直接の rename-symbol の起動で、started_at_ns の後に、改名で編集されるファイルの内容を mtime を保ったまま書き換える（os.utime で戻す）と BACKEND_RACE、started_at_ns を今より後にすれば成功する。args.file がシンボリックリンク・ないとき INVALID_REQUEST、改名で編集される別ファイルが UTF-8 でないとき UNSUPPORTED_TARGET（not_utf8）", verifies: ["F-04", "R-02"]}
	"T-10": {title: "rename-symbol の端から端（統合核から、TS 5.1.6・5.9.3・6.0.3）: トップレベルの関数とクラスの改名で、別ファイルの import・参照・短縮のプロパティ（import したクラスの値の `{ Old }` が補正で `{ Old: New }` になる場合を含む）・再エクスポートが変わり、プレビュー→apply の後のソースが期待のファイルと一致し、tsc --noEmit が通る。文字列とコメントの中の旧名は変わらない。plan.json の engine と base_hashes。前後の木の写し取りで、編集したファイルの内容以外の違いがない（tsc の実行の前に比べる）", verifies: ["R-01", "R-02"]}
	"T-11": {title: "同名のメソッド（統合核から、3つの版）: 2つのクラスが同名のメソッドを持つ fixture で Owner.member を指定すると、そのクラスのメソッドと呼び出しだけが変わり、もう一方は変わらず、tsc --noEmit が通る。getter と setter の組の改名が1つにまとまる", verifies: ["R-02"]}
	"T-12": {title: "シンボルの指定の誤りと改名の文字の検証: 短縮のプロパティの補正と unexpected_rename_text の停止を、rename の応答の JSON を与える純粋な関数の vitest で（補正の条件の各1つが欠ける場合は補正しない・止まる、Owner.member では補正しない）。直接の起動、6.0.3 で: ない名前 → SYMBOL_NOT_FOUND、Owner がない → SYMBOL_NOT_FOUND、static と通常の同名のメソッド → SYMBOL_AMBIGUOUS（candidates の kind と line）、import の別名だけ → UNSUPPORTED_TARGET（alias）、constructor → UNSUPPORTED_TARGET、node_modules の型への改名 → UNSUPPORTED_TARGET（cannot_rename か outside_project）、標準の設定がない → UNSUPPORTED_TARGET（no_tsconfig）", verifies: ["F-02"]}
	"T-13": {title: "新しい名前（直接の起動、6.0.3）: トップレベルの既存の関数名・import した名前と、同じクラスの既存のメンバー名で NAME_CONFLICT（details.existing）。別のクラスのメンバー名とは衝突しない。識別子でない（1abc、a-b、空白）・予約語（class、await）・旧名と同じで INVALID_REQUEST。どれも plans/ が増えない（統合核から1つ）", verifies: ["F-06"]}
	"T-14": {title: "残りと警告（統合核から、6.0.3）: 文字列の中に旧名を含む fixture のプレビューの warnings に LEFTOVER_REFERENCE が出て、応答の leftover_patterns が旧名だけ。tsconfig.test.json がある fixture で TSCONFIG_NOT_SEARCHED の警告に path が出る", verifies: ["R-04"]}
	"T-15": {title: "rename-symbol の事前の停止（直接の起動）: T-04 のエンジンの誤りの各場合で UNSUPPORTED_ENGINE、プラグインの宣言（直接・extends 先・references 先）で UNSUPPORTED_TARGET（language_service_plugins、details.configs）、判定できない設定（T-05 の TS5023 と base.json の場合）で UNSUPPORTED_TARGET（tsconfig_unverifiable）、標準の設定がない → no_tsconfig。どれも tsserver を起動しない（pid を書く包みの pid のファイルがない）、偽のプラグインの印のファイルがない", verifies: ["F-01", "F-05", "F-02"]}
}

verification: """
	各手順で test_commands を通してからコミットする。CP-1（S-03 の後）で code-reviewer が、tsserver の対話・停止、編集の変換、内容の一致、rename-symbol の契約を確かめる。
	最後に final-quality-gate を開始のコミット 7ae5784 から1回行い、PR の CI（ubuntu-latest と macos-latest、Python 3.11 と 3.14、Node.js 24）の合格を確かめる。
	"""

rollback: "新しいバックエンドを足す PR なので、マージのコミットを revert すれば元に戻る（`backend.mjs` がなくなり、TypeScript は BACKEND_START_FAILED に戻る）。利用者はまだいない。"

exit: "PR の CI が合格し、最終品質ゲートの closure.md が合格のコミットを指し、統括がマージした。"

gates: {
	checkpoints: {
		"CP-1": {
			last_step: "S-03"
			range:     "開始のコミット 7ae5784 から S-03 の終わりのコミットまで"
			reviewers: ["code-reviewer（Claude）opus / medium"]
			reason:    "tsserver の起動・対話・停止と、編集の変換・内容の一致は iss-00012・iss-00013 がそのまま使う部品で、rename-symbol の応答の契約とともに、3つの版での fixture の拡充（S-04）の前に固める"
		}
	}
	final_quality_gate: {
		scope:          "開始のコミット 7ae5784 から S-04 の終わりまでの全変更"
		perspectives:   ["requirements-closure", "test-adequacy", "process-safety（tsserver の起動・停止、子孫を残さない）", "target-non-pollution（init-00001 R-01）", "public-oss-boundary", "ci-portability（macOS と Linux、ビルドの再現）"]
		test_commands: [
			"uv sync --locked",
			"cd backends/typescript && pnpm install --frozen-lockfile && pnpm run check",
			"cd backends/typescript && pnpm run build && cd ../.. && git diff --exit-code -- src/sem_refactor/backends/typescript/backend.mjs",
			"uv run ruff check",
			"uv run ruff format --check",
			"uv run pyright",
			"CI=1 uv run pytest",
			"uv build --wheel --out-dir <一時ディレクトリ> && python3 -c 'import sys, zipfile, glob; n = zipfile.ZipFile(glob.glob(sys.argv[1] + \"/*.whl\")[0]).namelist(); sys.exit(0 if \"sem_refactor/backends/typescript/backend.mjs\" in n else 1)' <一時ディレクトリ>",
			"git diff --check 7ae5784",
		]
		record_paths:   []
		second_opinion: "none"
		reviewer:       "quality-gate-reviewer opus / medium"
	}
	merge:            "agent"
	merge_permission: "本人の言葉『このMVPの作成についてはプルリクエストのマージ許可を統括あなた自身に付与します。ユーザーはプルリクエストを確認しないし、マージ可否の判断もしません。あなた自身で自己診断して進めてください。』（2026-12-04、統括セッションの会話。統括の依頼書）。マージは統括が行う"
}

// record_paths が空なのは、報告（report.md）と仕様が SpecDock のカタログ（別のブランチ、自動の保存）にあり、PR のブランチに記録だけのコミットが要らないため。
// test_commands は Node.js 20 以上が PATH の先頭にある端末で実行する（CI=1 で TypeScript のテストを飛ばさない）。

execution: {
	sessions: {
		spec: {task: "仕様化と、区切りのレビュー・最終品質ゲート・PR（タスク担当）", model: "opus", effort: "medium", rationale: "統括（Opus 5.5 / medium、run_ba7f3dbc9ec4）が起動。方針 §2 のタスク担当 × standard"}
		impl: {task: "S-01〜S-04 の実装（implement に従う。Orca の worker、provider codex）", model: "gpt-6.2-sol", effort: "medium", rationale: "方針 §2 の実装担当（テストで確かめられる実装）× standard。本人の言葉（2026-12-04、統括の依頼書）:『コーディングについては基本的にGPT-6.2ソルを活用するようにしてください。』。手順が4つでタスク担当と別の提供元なので、別のセッションにする"}
	}
	reviews: {
		spec: {role: "仕様のレビュー（spec-reviewer）", after: "S-01", model: "opus", effort: "medium"}
		code: {role: "区切りのレビュー CP-1（code-reviewer）", after: "S-03", model: "opus", effort: "medium"}
		gate: {role: "最終品質ゲート（quality-gate-reviewer）", after: "S-04", model: "opus", effort: "medium"}
	}
}

// 仕様のレビューは実装の前に行う。CUE の reviews.after は手順を指す必要があるので S-01 と書くが、実際の時機は S-01 の前。
