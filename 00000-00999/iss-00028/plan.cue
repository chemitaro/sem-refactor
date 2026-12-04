package spec

// 計画（Issue）。作業しながら、手順の status をここで更新する。

goal: "Python のバックエンドで、NUL バイトのファイルを版に依らず UNSUPPORTED_SYNTAX で拒み、UTF-8 BOM のファイルを BOM を保って扱い、最終品質ゲートと PR の CI に合格する。"

// 各手順は TDD（tdd スキル）で、先に失敗を再現するテストを書いて失敗を見てから実装する。各手順の終わりに test_commands を通してコミットする。
// 開始のコミットは 20faa5c（main、PR #25 のマージ）。
steps: {
	"S-01": {title: "NUL バイト（D-01、D-04 の前半）: 先に T-01・T-02・T-03 を書いて、T-01 と T-02 が今のコードで失敗する（ENGINE_ERROR か ast.parse の呼び出し）のを見てから、`backends/python/source.py` を作り、6か所の `ast.parse` を置き換える。確かめ: T-01〜T-03、T-07。完了: test_commands が通る。区切りのレビューなし", realizes: ["R-01", "F-02", "F-03"], status: "todo", session: "impl"}
	"S-02": {title: "UTF-8 BOM（D-02、D-03、D-04 の後半）: 先に T-04〜T-06 を書いて、今のコードで失敗する（UNSUPPORTED_TARGET、LEFTOVER_REFERENCE、BOM の欠け）のを見てから、`workspace._copy_sources` と `_changes` に BOM の外しと付け直しを入れる。T-06 は今のコードでも通る回帰の守り。続けて README の2文（D-05）を直す。確かめ: T-04〜T-08。完了: test_commands が通る。区切りのレビューなし", realizes: ["R-02", "R-03", "F-01", "F-03"], status: "todo", after: ["S-01"], session: "impl"}
}

tests: {
	"T-01": {title: "source.py の単体: NUL バイトを含む内容で `parse_module` が `ast.parse` を呼ばずに UNSUPPORTED_SYNTAX（details の path と、最初の NUL の行の line。1行目と3行目の例）を投げ、`try_parse_module` が None を返す。`ast.parse` を ValueError を投げる関数に差し替えても同じ。NUL のない構文の誤りは今のとおり UNSUPPORTED_SYNTAX（parse_module）と None（try_parse_module）。`backends/python/` の中で `ast.parse(` を書くのが source.py だけであること（ソースの grep）", verifies: ["R-01", "F-02"]}
	"T-02": {title: "3.11.0〜3.11.3 を模したバックエンド: `ast.parse` を、NUL バイトを含む入力に ValueError を投げる関数に差し替え（`ast.parse` そのものを差し替え、Rope が呼ぶものにも効かせる。本物の 3.11.0〜3.11.3 と同じ）、同じプロセスで (a) args.file に NUL のある rename-symbol が UNSUPPORTED_SYNTAX（path が args.file、line が NUL の行）、(b) 移動元を名前で import する別のファイルに NUL のある move-symbol、(c) 移すモジュールを import する別のファイルに NUL のある move-file が、ENGINE_ERROR にならず UNSUPPORTED_SYNTAX になる。加えて、Rope より後に呼ばれる読み飛ばしの経路（`movesymbol._parsed_modules`、`movefile._imports`／`check_imports`）を、NUL のファイルと差し替えた `ast.parse` で直接呼び、例外にならず読み飛ばすことを確かめる", verifies: ["R-01", "F-02"]}
	"T-03": {title: "本物の版の CLI: T-02 の3つの入力を CLI（cli.main か、許可した環境変数だけを渡す子プロセス）で preview し、`ok: false`、code UNSUPPORTED_SYNTAX、終了コードが errors の表の値、状態ディレクトリにプランがなく、対象のバイト列が前と同じ。計画に関わらないファイル（移す名前もモジュール名も含まない）に NUL があっても rename-symbol が成功する", verifies: ["R-01"]}
	"T-04": {title: "BOM と前処理: 移動元の名前を `from pkg.a import foo` で import する BOM 付きの利用側がある move-symbol のプレビューが成功し、その利用側の new_content が U+FEFF で始まり、U+FEFF を除いた部分が BOM のない同じ fixture の new_content と同じ。BOM 付きの既存の移動先と、BOM 付きの移動元（1行目に移す定義）でも同じ", verifies: ["R-02"]}
	"T-05": {title: "BOM と Rope: 定義のファイルと、1行目が `from … import …` または `import …` の利用側に BOM のある fixture と、BOM のない同じ fixture で、rename-symbol、move-file、move-symbol のプレビューを比べ、edits（new_content から先頭の U+FEFF を除いたもの）、moves、creates、deletes、警告の code とパスが同じで、BOM のファイルの new_content が U+FEFF で始まり、creates には BOM がない。1つ（rename-symbol）を apply し、書き換えたファイルの先頭の3バイトが EF BB BF で、`python -m compileall -q` が通る", verifies: ["R-02"]}
	"T-06": {title: "BOM の書き換えないファイル: 計画が書き換えない BOM 付きのファイルが edits に出ない。move-file で BOM 付きのファイルを中身を変えずに移すときは moves だけに出る。base_hashes が BOM を含む元のバイト列の sha256 である", verifies: ["F-01", "F-03"]}
	"T-08": {title: "README: `ENGINE_ERROR` on Python 3.11 と『strip a UTF-8 BOM』の記述がなく、NUL の `UNSUPPORTED_SYNTAX` と BOM を保つ記述がある（tests/test_docs.py に足す）。既存の test_docs の検査が変えずに通る", verifies: ["R-03"]}
	"T-07": {title: "既存の回帰: test_commands の全テストが、消したり緩めたりせずに通る（ハッシュ、ctime/mtime、境界、ロックの検査を含む）", verifies: ["F-03"]}
}

verification: """
	各手順で test_commands を通してからコミットする。S-01 の後、タスク担当が手元の CPython 3.11.3（`uv run --python 3.11.3`）で R-01 の再現の入力を CLI で実行し、UNSUPPORTED_SYNTAX になることを確かめて report.md に記録する（CI の 3.11 は 3.11.4 以上で、この版を模すのは T-02 だけのため）。
	区切りのレビューは置かず、最後に final-quality-gate を開始のコミット 20faa5c から1回行い、PR の CI（checks の4ジョブと e2e の2ジョブ）の合格を確かめる。
	"""

rollback: "Python のバックエンドとテストだけを変える PR なので、マージのコミットを revert すれば元に戻る。"

exit: "PR の CI が合格し、最終品質ゲートの closure.md が合格のコミットを指し、統括に報告した（マージは統括）。"

gates: {
	checkpoints: {}
	checkpoints_reason: "standard で手順が2つと小さく、Python のバックエンドの中に閉じるため、区切りのレビューを置かず、最終品質ゲートで全体を見る"
	final_quality_gate: {
		scope:          "開始のコミット 20faa5c から S-02 の終わりまでの全変更"
		perspectives:   ["requirements-closure（epic-00026 R-06・R-07・F-03）", "functional-correctness（BOM の付け直しと base_hashes、NUL の判定の全経路）", "test-adequacy（版の違いの模し方、BOM のありなしの比較）", "safety-regression（ハッシュ、ctime/mtime、境界、ロック）", "public-oss-boundary（機械固有の絶対パス、秘密、テストの子プロセスの環境）"]
		test_commands:  ["uv sync --locked", "uv run ruff check", "uv run ruff format --check", "uv run pyright", "uv run pytest", "git diff --check 20faa5c"]
		record_paths:   []
		second_opinion: "none"
		reviewer:       "quality-gate-reviewer opus / medium"
	}
	merge:            "agent"
	merge_permission: "本人の言葉『このMVPの作成についてはプルリクエストのマージ許可を統括あなた自身に付与します。ユーザーはプルリクエストを確認しないし、マージ可否の判断もしません。あなた自身で自己診断して進めてください。』（2026-12-04、統括セッションの会話。統括の依頼書）。マージは統括が行う"
}

// record_paths が空なのは、報告（report.md）と仕様が SpecDock のカタログ（別のブランチ、自動の保存）にあり、PR のブランチに記録だけのコミットが要らないため。

execution: {
	sessions: {
		spec: {task: "仕様化と、最終品質ゲート・PR（タスク担当）", model: "opus", effort: "medium", rationale: "統括（Opus 5.5、run_ba7f3dbc9ec4）が起動。方針 §2 のタスク担当 × standard"}
		impl: {task: "S-01〜S-02 の実装（implement に従う。Orca の worker、provider codex）", model: "gpt-6.2-sol", effort: "medium", rationale: "方針 §2 の実装担当（テストで確かめられる実装。バックエンド）× standard。本人の言葉（2026-12-04、統括の依頼書）:『コーディングについては基本的にGPT-6.2ソルを活用するようにしてください。』。手順は2つだが、本人の指示により同じセッションの例外は使わない"}
	}
	reviews: {
		spec: {role: "仕様のレビュー（spec-reviewer）", after: "S-01", model: "opus", effort: "medium"}
		gate: {role: "最終品質ゲート（quality-gate-reviewer）", after: "S-02", model: "opus", effort: "medium"}
	}
}

// 仕様のレビューは S-01 の前に行う。CUE の reviews.after は手順を指す必要があるので S-01 と書くが、実際の時機は S-01 の前。
