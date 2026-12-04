package spec

// 計画（Issue）。作業しながら、手順の status をここで更新する。

goal: "TypeScript の move-symbol の結果を対象のプロジェクトの書式（字下げ、空の波括弧、空行）に合わせ、失敗を再現するテストを先に書いて直し、最終品質ゲートと PR の CI に合格する。"

// 各手順は TDD（tdd スキル）で、先にテストを書いて失敗を見てから実装する。各手順の終わりに test_commands を通し、backend.mjs をビルドし直してコミットする。
// 開始のコミットは main の 0c2e6b1（ブランチ chemitaro/iss-00036）。Node.js 20 以上を PATH の先頭に置いて実行する（機械のパスはコミットしない）。
// テストは一時ディレクトリの中だけで対象と状態ディレクトリ（SEM_REFACTOR_STATE_DIR）を作る。CLI を子プロセスで起動するテストを足すときは、iss-00015 の e2e と同じく許可した環境変数だけを渡し、出力に環境変数の値を出さない。
steps: {
	"S-01": {title: "書式の推定と受け渡し（D-01、D-02、D-03、D-05）: 新しい backends/typescript/src/format.ts の inferFormatOptions と .editorconfig の読み取り、TsServer.start と runInContexts の formatOptions、movesymbol.ts からの受け渡し、新しい fixture（tests/fixtures/typescript/format/）、既存の期待のファイル expected/move-symbol-*（字下げと {} の部分だけ）の更新。確かめ: T-01、T-02、T-03、T-06。完了: test_commands が通り、backend.mjs がビルドと一致する。区切りのレビューなし", realizes: ["R-01", "R-02", "F-01", "F-02"], status: "done", session: "impl"}
	"S-02": {title: "空行の整え（D-04、D-05）: format.ts の normalizeCreatedFile と normalizeSourceEnding、movesymbol.ts からの呼び出し（BOM、conflicts、残る参照の検証に渡す内容）、既存の期待のファイル（空行の部分）の更新。確かめ: T-04、T-05、T-06。完了: test_commands が通り、backend.mjs がビルドと一致する。区切りのレビューなし", realizes: ["R-03", "R-04", "F-01"], status: "done", after: ["S-01"], session: "impl"}
}

tests: {
	"T-01": {title: "書式の推定（vitest、format.test.ts）: 空白2つ・空白4つ・タブの本文、ブロックの注釈の続きの行（` *`）を除く、揃えの空白だけ（最小が1や9以上）では推せない、元のファイルで推せず既存の移動先で推せる、どちらでも推せず .editorconfig（[*]、[*.ts]、[*.{ts,tsx}]、[src/**.ts]、近いファイルが勝つ、root = true で止まる、根より上の .editorconfig を読まない、indent_size = tab と tab_width、解釈できない行・節の無視）、どれでも決まらなければ undefined。{} だけの本文で insertSpaceAfterOpeningAndBeforeClosingEmptyBraces が false、{ } があれば入れない", verifies: ["R-01", "R-02", "F-01", "F-02"]}
	"T-02": {title: "受け渡し（vitest、tsserver.test.ts の偽の tsserver）: formatOptions を渡した TsServer.start の configure の引数に formatOptions があり、渡さないときの configure の引数は開始のコミットと同じ（preferences だけ）", verifies: ["R-01"]}
	"T-03": {title: "字下げの結果（pytest、バックエンドの直接の起動、TypeScript 5.5.4・5.9.3・6.0.3）: 空白2つの math.ts の mul（入れ子の if を持つ）を新しい src/lib/ops.ts へ移すと空白2つ、タブの元のファイルからはタブ、字下げした行のない元のファイル（字下げせずに複数行で書いたオブジェクトの初期化子 `export const cfg = {\\nx: 1,\\ny: [\\n2,\\n],\\n};` を移す。tsserver が字下げを書き直すことをタスク担当が 2026-12-05 に実測した）と .editorconfig の indent_size = 2 で空白2つ、手がかりのない fixture で字下げが開始のコミットと同じ（比べるのは字下げ。fixture は既存の移動先への途中の宣言の移動にすると内容全体も開始のコミットと同じになり、S-02 の後も変わらない）。rename-symbol と move-file の既存のテストの結果が変わらない", verifies: ["R-01", "F-01"]}
	"T-04": {title: "空行の整え（vitest、format.test.ts）: 先頭の空行を落とす、import の後の空行2つを1つにする、先頭のディレクティブ（\"use client\"; と 'use strict'）の後の import の後の空行2つを1つにしディレクティブを保つ、import のないときは最初の空行の並びを変えない、宣言の中の空行を変えない、元のファイルの末尾の `}\\n\\n` を `}\\n` に、空行1行を伴って終わる元のファイルでは空行1行まで（増えない・それ以下は変えない）、改行なしで終わる元のファイルでは改行なしに、CRLF の保持、BOM の保持、整えた後に元の内容と同じなら編集を落とす", verifies: ["R-03", "R-04", "F-01"]}
	"T-05": {title: "空行の結果（pytest、バックエンドの直接の起動、5.5.4・5.9.3・6.0.3）: math.ts の最後の宣言 mul を新しいファイルへ移すと ops.ts は空行で始まらず、math.ts は `}\\n` で終わる。import の要る宣言の移動で import の後の空行が1行。先頭に `\"use client\";` のある元のファイルから import の要る関数を新しいファイルへ移すと、ディレクティブが先頭に残り import の後の空行が1行（実装担当が 2026-12-05 に3版で `\"use client\";\\nimport …;\\n\\n\\nexport function …` を実測、.workbench/implement/iss-00036/s-02.md）。途中の宣言の移動の元のファイルの空行は開始のコミットの結果と同じ。conflicts のある計画（既存の context_mismatch のテスト）がそのまま通る", verifies: ["R-03", "R-04", "F-01"]}
	"T-06": {title: "統合核からの回帰（pytest）: test_move_symbol_preview_apply_and_typecheck（existing・new・new-dir × 5.5.4・5.9.3・6.0.3）が、正しい書式に直した期待のファイルでプレビュー・apply・tsc --noEmit を通す。new と new-dir の期待は空白2つ・{}・import の後の空行1行、existing の期待は移した宣言の本文が空白2つ。ほかの既存のテスト（ハッシュ、BACKEND_RACE、MOVE_BREAKS_BARREL、文脈の分離、tsserver の件数）を消さず緩めずに通す", verifies: ["R-01", "R-02", "R-03", "F-01"]}
}

verification: """
	各手順で test_commands を通してからコミットする。区切りのレビューは置かない（2手順で、各手順は独立したテストで固まり、最終品質ゲートが全体を見るため）。
	最後に final-quality-gate を開始のコミット 0c2e6b1 から1回行い、PR の CI（Linux・macOS × Python 3.11・3.14 の checks と Linux・macOS の e2e の6つ）の合格を確かめる。
	"""

rollback: "PR のマージのコミットを revert すれば元に戻る（move-symbol の書式が tsserver の既定に戻る）。"

exit: "PR の CI が合格し、最終品質ゲートの closure.md が合格のコミットを指し、統括に報告した（マージは統括）。"

gates: {
	checkpoints: {}
	final_quality_gate: {
		scope:        "開始のコミット 0c2e6b1 から S-02 の終わりまでの全変更"
		perspectives: ["requirements-closure", "test-adequacy", "correctness（字下げの推定、.editorconfig の照合、空行の整えが宣言の中身を変えないこと）", "scope（rename-symbol・move-file の動きを変えない、統合核を変えない）", "target-non-pollution と境界（対象の根より上を読まない、対象に書かない）", "public-oss-boundary（機械固有のパスを入れない）", "ci-portability（macOS と Linux、ビルドの再現）"]
		test_commands: [
			"uv sync --locked",
			"cd backends/typescript && pnpm install --frozen-lockfile && pnpm run check",
			"cd backends/typescript && pnpm run build && cd ../.. && git diff --exit-code -- src/sem_refactor/backends/typescript/backend.mjs",
			"uv run ruff check",
			"uv run ruff format --check",
			"uv run pyright",
			"CI=1 uv run pytest",
			"uv build --wheel --out-dir <一時ディレクトリ> && python3 -c 'import sys, zipfile, glob; n = zipfile.ZipFile(glob.glob(sys.argv[1] + \"/*.whl\")[0]).namelist(); sys.exit(0 if \"sem_refactor/backends/typescript/backend.mjs\" in n else 1)' <一時ディレクトリ>",
			"git diff --check 0c2e6b1",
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
		impl: {task: "S-01〜S-02 の実装（implement に従う。Orca の worker、provider codex）", model: "gpt-6.2-sol", effort: "medium", rationale: "方針 §2 の実装担当（テストで確かめられる実装）× standard。本人の言葉（2026-12-04、統括の依頼書）:『コーディングについては基本的にGPT-6.2ソルを活用するようにしてください。』。タスク担当と別の提供元なので、2手順でも別のセッションにする"}
	}
	reviews: {
		spec: {role: "仕様のレビュー（spec-reviewer）", after: "S-01", model: "opus", effort: "medium"}
		gate: {role: "最終品質ゲート（quality-gate-reviewer）", after: "S-02", model: "opus", effort: "medium"}
	}
}

// 仕様のレビューは実装の前に行う。CUE の reviews.after は手順を指す必要があるので S-01 と書くが、実際の時機は S-01 の前。
