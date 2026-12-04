package spec

// 計画（Issue）。作業しながら、手順の status をここで更新する。

goal: "TypeScript の move-file（ファイル・ディレクトリ、相対 import・別名・barrel・別の tsconfig）と、操作に依存しない tsconfig の文脈の仕組みを、TS 5.1.6・5.9.3・6.0.3 の fixture と macOS・Linux の CI で確かめて main に入れる。"

// 各手順は TDD（tdd スキル）で、先にテストを書いて失敗を見てから実装する。各手順の終わりに、その時点の test_commands を通し、backend.mjs をビルドし直してコミットする。
// 開始のコミットは b38d721（main、iss-00011 のマージ）。手元で Homebrew の node が壊れている開発機では、PATH の先頭に Node.js 20 以上を置いて実行する（機械のパスはコミットしない）。
steps: {
	"S-01": {title: "部品: tsserver.ts に openExternalProject（本文のない応答を許す）と getEditsForFileRename、changes.ts に hashFile と tsserver のファイル名から root の相対への共通の変換（rename.ts もそれを使う）、paths.ts（D-01）、contexts.ts（D-02 の選択・事前の停止・一時ディレクトリ・包み・同値の確認、D-03 の runInContexts と mergeContextEdits。tsconfig.ts の showConfig を JSON を返す形で共有）。move-file はまだ not_implemented。確かめ: T-01、T-02、T-03、T-14 の rename の回帰。完了: test_commands が通る。区切りのレビューなし", realizes: ["F-01", "F-02", "F-05", "F-06"], status: "done", session: "impl"}
	"S-02": {title: "move-file（movefile.ts、D-04）と main.ts の振り分け、leftover_patterns（D-05）、backend.mjs のビルド。直接の起動で、包みによる tsconfig.test.json の文脈の読み込みを3つの版で確かめ、誤りの場合を固める。確かめ: T-04、T-05、T-10、T-11、T-12、T-14。完了: test_commands が通る。区切りのレビュー CP-1（文脈の部品と move-file の契約の固定）", realizes: ["R-01", "R-02", "R-03", "R-04", "F-01", "F-03", "F-04", "F-05", "F-06"], status: "done", after: ["S-01"], session: "impl"}
	"S-03": {title: "fixture と期待のファイル（D-06）、統合核から通したファイルとディレクトリの移動のプレビュー→apply→期待→tsc --noEmit と木の不変を TS 5.1.6・5.9.3・6.0.3 で、文脈の選び方、残り、偽のエンジンによる PLAN_CONFLICT。最初に、CP-1 の P2 から足した既定の include の補い（D-02）と包みのファイルへの編集を捨てること（D-03 の 0）を実装する。確かめ: T-06、T-07、T-08、T-09、T-13、T-11 の既定の include の補いの部分。完了: test_commands が通り、全受け入れの条件にテストがある", realizes: ["R-01", "R-02", "R-03", "R-04", "F-02", "F-06"], status: "doing", after: ["S-02"], session: "impl"}
}

tests: {
	"T-01": {title: "paths.ts（vitest、一時ディレクトリ）: 絶対・.. を含む・from と to が同じ・to が from の下で INVALID_REQUEST、node_modules の成分で UNSUPPORTED_TARGET（outside_project）、from がない・リンク・FIFO で INVALID_REQUEST（field from）、ディレクトリの列挙がリンクをたどらずパスの順で、リンクを含めば not_regular_file、ファイルなしで empty_directory、空の下位のディレクトリの警告。存在の規則: 先がファイル・ディレクトリ・リンク（壊れたリンクを含む）で存在、途中がファイルで存在、途中がない・ディレクトリで存在しない、同じファイルの大文字・小文字だけの改名（大文字・小文字を区別しないファイルシステムだけで確かめ、ほかでは飛ばす）は存在しない、ディレクトリの大文字・小文字だけの改名で case_only_directory_rename", verifies: ["F-01", "F-05"]}
	"T-02": {title: "包みの同値の比べ方（vitest、--showConfig の JSON を与える純粋な関数）: 相対と絶対で同じ場所を指す files・include・exclude・references・baseUrl・outDir などは同じ、paths の値の違い・compilerOptions の鍵の違い・絶対にして違う場所は tsconfig_context_mismatch（details.key）。包みの内容（extends の絶対パス、references の絶対パス、references がなければ鍵なし）", verifies: ["F-06"]}
	"T-03": {title: "突き合わせ（vitest、mergeContextEdits）: 2つの文脈が同じ最終の内容を出すと edits は1つ（同じ編集を重ねない）、違う内容なら conflicts（reason context_mismatch、contexts の tsconfigs と sha256、最初に出た順）でそのファイルは edits にない、編集のない文脈は食い違いでない、元と同じになる編集は編集なし、root の外・node_modules のファイル名で UNSUPPORTED_TARGET（outside_project）、ないファイルへの編集で UNSUPPORTED_TARGET", verifies: ["F-02", "R-02", "F-06"]}
	"T-04": {title: "leftover の語（vitest、pathPatterns と差し引き）: src/util.ts → src/lib/util.ts で src/util.ts・src/util が入る、src/old/path.ts → lib/old/path.ts で old/path が入らない、index のファイルで親のディレクトリの語、成分が1つの語に / が付く、ディレクトリの移動の語", verifies: ["R-03"]}
	"T-05": {title: "文脈の読み込み（backend.mjs の直接の起動、3つの版）: tsconfig.json（src だけ）と tsconfig.test.json（src と test）の fixture で move-file の応答の edits に test/ のファイルが入る（包みが標準の名前でない設定を読ませる）。options.tsconfigs に tsconfig.json だけを与えると test/ が入らず TSCONFIG_NOT_SEARCHED の警告に tsconfig.test.json。応答の後に TMPDIR の下に sem-refactor-ts- で始まるものがない", verifies: ["R-02", "R-04"]}
	"T-06": {title: "ファイルの移動の端から端（統合核から、TS 5.1.6・5.9.3・6.0.3）: src/util.ts → src/lib/util.ts で、相対 import・@/ の別名・barrel の再エクスポート・自身の相対 import・test/ からの import が変わり、プレビュー→apply の後のソースと配置が期待と一致し、tsc --noEmit -p tsconfig.test.json が通る。プレビューの前後の木の写し取りが同じ（tsc の前に比べる）。plan.json の base_hashes が全前パスを持ち、engine が tsserver と版", verifies: ["R-01", "R-04"]}
	"T-07": {title: "ディレクトリの移動の端から端（統合核から、3つの版）: src/feature → src/components/feature で、./feature の import と barrel が変わり、logo.bin（UTF-8 でない）を含む全ファイルが移り、base_hashes に logo.bin がある、元の src/feature が残らない、期待と一致し tsc --noEmit が通る。木の不変と、TMPDIR の後片付け、pid を書く包みの tsserver の pid がない。別のケース（6.0.3）: 写した後に空の src/feature/empty/ を作ると、プレビューの警告に EMPTY_DIRECTORY_NOT_MOVED（path src/feature/empty）が出て、apply の後に src/feature/empty だけが残り、ほかのファイルは移る", verifies: ["R-01", "R-04"]}
	"T-08": {title: "文脈の選び方（統合核から、6.0.3）: --tsconfig なしと --tsconfig tsconfig.json --tsconfig tsconfig.test.json で test/ が更新され、src/app.ts の編集が1つにまとまる（2つの文脈が同じ内容を出す）。--tsconfig tsconfig.json だけで test/ が更新されず TSCONFIG_NOT_SEARCHED の警告", verifies: ["R-02"]}
	"T-09": {title: "残り（統合核から、6.0.3）: test/util.test.ts の vi.mock(\"../src/util\") の行がプレビューの LEFTOVER_REFERENCE に出て、更新された import の行は出ない", verifies: ["R-03"]}
	"T-10": {title: "要求と移動先の誤り（直接の起動、6.0.3）: to がファイル・ディレクトリとしてある、to の途中がファイル、で DESTINATION_EXISTS。from がない・リンク、to が from の下で INVALID_REQUEST、空のディレクトリで UNSUPPORTED_TARGET。どれも tsserver を起動しない（pid を書く包みの pid のファイルがない）。統合核から1つ（DESTINATION_EXISTS）で plans/ が増えない", verifies: ["F-01", "F-05"]}
	"T-11": {title: "事前の停止と包みの不一致（直接の起動）: どれかの設定がプラグインを宣言すれば language_service_plugins、判定できない設定で tsconfig_unverifiable（6.0.3。どちらも tsserver を起動しない、偽のプラグインの印がない）。標準の名前でない設定が ${configDir} を paths か include で使うと tsconfig_context_mismatch（5.9.3・6.0.3。5.1.6 は ${configDir} を持たないので飛ばす）。どの失敗でも TMPDIR の下に sem-refactor-ts- が残らず、tsserver の pid がない。読み込みの確認: 偽のエンジン（engines/contexts.js の projectInfo が違う configFileName、または languageServiceDisabled を返す型）で ENGINE_ERROR（unexpected_project、language_service_disabled）。tsconfig.test.json が include を持つ fixture で TSCONFIG_NOT_UPDATED の警告が出る。既定の include の補い（3つの版）: compilerOptions だけの tsconfig.base.json が root にある fixture で、--tsconfig なしの move-file が止まらずに成功し、tsconfig.base.json の文脈も計算され（包みの files）、包みのファイルへの編集が応答に入らない。vitest で、補いの条件（include の鍵がなく files がある）だけで書き直すこと", verifies: ["F-03", "F-06", "R-04", "R-02"]}
	"T-12": {title: "内容の一致（直接の起動、6.0.3）: started_at_ns の後に、移動だけのファイル（編集なし）の内容を mtime を保って書き換えると BACKEND_RACE、編集するファイルでも BACKEND_RACE、started_at_ns を今より後にすれば成功する", verifies: ["F-04"]}
	"T-13": {title: "食い違い（統合核から、偽のエンジン engines/contexts.js）: 2つの文脈が同じファイルに違う編集を返すと PLAN_CONFLICT（details.conflicts[].backend.reason が context_mismatch、contexts に2つの tsconfig）で、plans/ が増えない", verifies: ["F-02"]}
	"T-14": {title: "回帰: iss-00011 の rename-symbol と doctor のテストがそのまま通る（showConfig の共有と外のパスの判定の共通化の後）。move-symbol は引き続き UNSUPPORTED_TARGET（not_implemented）、move-file は not_implemented を返さない（既存の test_moves_are_not_implemented を直す）", verifies: ["R-01"]}
}

verification: """
	各手順で test_commands を通してからコミットする。CP-1（S-02 の後）で code-reviewer が、文脈の部品（包み、同値の確認、文脈ごとの tsserver、突き合わせ）と move-file の契約（移動先の規則、ハッシュ、内容の一致、後片付け）を確かめる。
	最後に final-quality-gate を開始のコミット b38d721 から1回行い、PR の CI（ubuntu-latest と macos-latest、Python 3.11 と 3.14、Node.js 24）の合格を確かめる。
	"""

rollback: "move-file を足す PR なので、マージのコミットを revert すれば元に戻る（TypeScript の move-file は not_implemented に戻る）。"

exit: "PR の CI が合格し、最終品質ゲートの closure.md が合格のコミットを指し、統括がマージした。"

gates: {
	checkpoints: {
		"CP-1": {
			last_step: "S-02"
			range:     "開始のコミット b38d721 から S-02 の終わりのコミットまで"
			reviewers: ["code-reviewer（Claude）opus / medium"]
			reason:    "文脈の部品は iss-00013 が rename-symbol と move-symbol に流用し、move-file の契約（移動先の規則、移動だけのファイルのハッシュ、後片付け）は fixture の拡充（S-03）の前に固める"
		}
	}
	final_quality_gate: {
		scope:        "開始のコミット b38d721 から S-03 の終わりまでの全変更"
		perspectives: ["requirements-closure", "test-adequacy", "process-safety（tsserver の起動・停止、子孫と一時ディレクトリを残さない）", "target-non-pollution（init-00001 R-01）", "public-oss-boundary", "ci-portability（macOS と Linux、ビルドの再現）", "reusability（文脈の部品が操作に依存しない）"]
		test_commands: [
			"uv sync --locked",
			"cd backends/typescript && pnpm install --frozen-lockfile && pnpm run check",
			"cd backends/typescript && pnpm run build && cd ../.. && git diff --exit-code -- src/sem_refactor/backends/typescript/backend.mjs",
			"uv run ruff check",
			"uv run ruff format --check",
			"uv run pyright",
			"CI=1 uv run pytest",
			"uv build --wheel --out-dir <一時ディレクトリ> && python3 -c 'import sys, zipfile, glob; n = zipfile.ZipFile(glob.glob(sys.argv[1] + \"/*.whl\")[0]).namelist(); sys.exit(0 if \"sem_refactor/backends/typescript/backend.mjs\" in n else 1)' <一時ディレクトリ>",
			"git diff --check b38d721",
		]
		record_paths:   []
		second_opinion: "none"
		reviewer:       "quality-gate-reviewer opus / medium"
	}
	merge:            "agent"
	merge_permission: "本人の言葉『このMVPの作成についてはプルリクエストのマージ許可を統括あなた自身に付与します。ユーザーはプルリクエストを確認しないし、マージ可否の判断もしません。あなた自身で自己診断して進めてください。』（2026-12-04、統括セッションの会話。統括の依頼書）。マージは統括が行う"
}

// record_paths が空なのは、報告（report.md）と仕様が SpecDock のカタログ（別のブランチ、自動の保存）にあり、PR のブランチに記録だけのコミットが要らないため。
// test_commands は Node.js 20 以上が PATH の先頭にある端末で実行する（CI=1 で TypeScript のテストを飛ばさない）。CI の行列は iss-00011 のままで、版の回帰は pytest の中で3つの版を回す。

execution: {
	sessions: {
		spec: {task: "仕様化と、区切りのレビュー・最終品質ゲート・PR（タスク担当）", model: "opus", effort: "medium", rationale: "統括（Opus 5.5 / medium、run_ba7f3dbc9ec4）が起動。方針 §2 のタスク担当 × standard"}
		impl: {task: "S-01〜S-03 の実装（implement に従う。Orca の worker、provider codex）", model: "gpt-6.2-sol", effort: "medium", rationale: "方針 §2 の実装担当（テストで確かめられる実装）× standard。本人の言葉（2026-12-04、統括の依頼書）:『コーディングについては基本的にGPT-6.2ソルを活用するようにしてください。』。手順が3つでタスク担当と別の提供元なので、別のセッションにする"}
	}
	reviews: {
		spec: {role: "仕様のレビュー（spec-reviewer）", after: "S-01", model: "opus", effort: "medium"}
		code: {role: "区切りのレビュー CP-1（code-reviewer）", after: "S-02", model: "opus", effort: "medium"}
		gate: {role: "最終品質ゲート（quality-gate-reviewer）", after: "S-03", model: "opus", effort: "medium"}
	}
}

// 仕様のレビューは実装の前に行う。CUE の reviews.after は手順を指す必要があるので S-01 と書くが、実際の時機は S-01 の前。
