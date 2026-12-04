package spec

// 計画（Issue）。作業しながら、手順の status をここで更新する。

goal: "本物の Python のバックエンドが rename-symbol と doctor を返し、統合核の CLI からプレビュー → apply → 期待のソースまでを、macOS と Linux の CI で確かめた状態で main に入れる。"

// 各手順は TDD（tdd スキル）で、先にテストを書いて失敗を見てから実装する。各手順の終わりに、その時点の test_commands を通してコミットする。
// 開始のコミットは 7ae5784（main、iss-00007 のマージ）。
steps: {
	"S-01": {title: "バックエンドの入口と要求・応答（D-01、D-02）、環境の解決（D-03）、doctor（D-08）。pyproject.toml に rope と fixture の除外を足し、uv.lock を更新し、test_backend の not_installed の場合と test_development の依存の検査を直す。確かめ: T-01〜T-06。完了: test_commands が通る。区切りのレビューなし", realizes: ["R-01", "R-05", "F-03", "F-04", "F-06"], status: "doing", session: "impl"}
	"S-02": {title: "影の作業コピーと ChangePlan への変換、BACKEND_RACE（D-04）と、Rope の Project の開き方（D-06 の Project の部分）。確かめ: T-07、T-08。完了: test_commands が通る。区切りのレビュー CP-1（iss-00009・iss-00010 の土台の固定）", realizes: ["R-02", "R-03", "F-06"], status: "todo", after: ["S-01"], session: "impl"}
	"S-03": {title: "シンボルの解決と衝突の検査（D-05）、Rope の改名と例外の写し（D-06）、rename-symbol の流れと leftover_patterns（D-07）。確かめ: T-09〜T-11、T-15。完了: test_commands が通る。区切りのレビューなし", realizes: ["R-04", "R-06", "F-01", "F-02", "F-04", "F-05"], status: "todo", after: ["S-02"], session: "impl"}
	"S-04": {title: "fixture（tests/fixtures/python/）と統合核の CLI からの通しのテスト（D-09）、README の開発の節の追記（Rope の依存、Python のバックエンドの選択肢 --source-root と --python-venv、fixture のテスト）。確かめ: T-12〜T-14。完了: test_commands が通り、全受け入れの条件にテストがある", realizes: ["R-02", "R-04", "R-06"], status: "todo", after: ["S-03"], session: "impl"}
}

tests: {
	"T-01": {title: "要求の検証: JSON でない、protocol の違い、未知の操作、鍵の過不足・型の誤り（args、options、started_at_ns が bool）、root が相対・存在しない、cwd が root の中、move-file・move-symbol（operation_not_implemented）が、それぞれ INVALID_REQUEST の誤りの応答（終了の状態 1）になり、iss-00007 の backend._decode_response が SemRefactorError に写す。成功の応答は終了の状態 0", verifies: ["R-01", "F-06"]}
	"T-02": {title: "操作の途中で部品が標準出力に書いても、標準出力の全体は応答の JSON 1つだけ（書いたものは標準エラーへ）。予期しない例外は ENGINE_ERROR（details.exception、details.message）で、traceback が標準エラーに出る", verifies: ["R-01", "F-04"]}
	"T-03": {title: "src/sem_refactor/backends の下の全モジュールの import 文を ast で調べ、標準ライブラリ（sys.stdlib_module_names）、rope（engine.py だけ）、sem_refactor.backends の下以外がないこと", verifies: ["R-01"]}
	"T-04": {title: "統合核の run_backend が、LAUNCHERS を差し替えずに本物の Python のバックエンドを起動し、doctor の応答を受け取る。test_backend の not_installed の場合は find_spec を差し替えて確かめる", verifies: ["R-01"]}
	"T-05": {title: "環境の解決: source folders の既定（\".\" と src）と指定（相対・root の中の絶対・root の外・存在しない）、python_venv の既定と指定と存在しない、site-packages の glob、.pth を読まない、pyvenv.cfg の version_info と version、requires-python の下限、対象の版が新しいと UNSUPPORTED_ENGINE、rope の版が範囲外と rope が見つからない（importlib の差し替え）と UNSUPPORTED_ENGINE。rope が見つからないとき、子プロセスのバックエンドの rename-symbol が UNSUPPORTED_ENGINE の応答を書く（engine.py を先に import しない）", verifies: ["R-02", "F-03", "F-06"]}
	"T-06": {title: "sem-refactor doctor --language python（統合核の CLI）の result.checks に rope、cli_python、target_venv、target_python、source_folders が language python で返る。対象の版が新しいと target_python が error で hint あり、.venv がないと target_venv が warning、source_roots が正しくないと source_folders が error で、ほかの項目も返る。rope が見つからない（子プロセスに差し替えを渡せないので、doctor.py の関数を直接呼んで importlib を差し替える）と rope の項目が error", verifies: ["R-05", "F-03"]}
	"T-07": {title: "影の変換: 影に rope.base.change の変更（ChangeContents、MoveResource のファイル・フォルダー、CreateFile、RemoveResource）を適用した結果が、edits・moves・creates・deletes・base_hashes になり、統合核の changeplan の検証（D-02 の条件1〜3）を通る。base_hashes は写したバイト列の SHA-256、CRLF を保つ、UTF-8 で表せない結果は UNSUPPORTED_TARGET、Git の一覧（無視されたファイルを写さない）と歩く一覧（既知の除外）、`.git` があるのに git の一覧が取れない（PATH から git を外す）と UNSUPPORTED_ENGINE、シンボリックリンクを写さない、応答の後に影が残らない", verifies: ["R-03", "F-06"]}
	"T-08": {title: "BACKEND_RACE: 計算の途中（変更の適用の後、変換の前に差し込む関数）で前パスの元のファイルを書き換えると BACKEND_RACE が返り、プランは返らない。書き換えなければ成功する", verifies: ["R-03"]}
	"T-09": {title: "シンボルの解決: Name と ClassName.member、A.run と B.run の区別、if・try の中の定義、同じスコープの複数の束縛（再代入）は最初の定義、property（@property と @x.setter）と import だけは UNSUPPORTED_TARGET、見つからないときの candidates（最大 50 件）、クラスの文が2つで SYMBOL_AMBIGUOUS、A.B.c や空の部分は INVALID_REQUEST、名前の前に多バイトの文字がある行と CRLF のファイルで offset が名前の位置を指す", verifies: ["R-04", "F-01", "F-06"]}
	"T-10": {title: "新しい名前: 識別子でない、キーワード、今の名前と同じは INVALID_REQUEST（details.field は new_name）。モジュールのスコープとクラスの本体で、定義・import と衝突すると NAME_CONFLICT（details に line）", verifies: ["F-05"]}
	"T-11": {title: "構文と例外: args.file の構文の誤りは UNSUPPORTED_SYNTAX（path、line）、参照する別のファイルの構文の誤り（Rope の ModuleSyntaxError）も UNSUPPORTED_SYNTAX（path）、Rope の RefactoringError と予期しない例外（差し替え）は ENGINE_ERROR で plan を持たない。args.file がない（INVALID_REQUEST）・.py でない・シンボリックリンク・Git で無視されている（UNSUPPORTED_TARGET）場合", verifies: ["F-02", "F-04", "F-06"]}
	"T-12": {title: "通し（トップレベルの関数）: src レイアウトと外部 .venv の依存を import する fixture の Git リポジトリで、統合核の CLI の rename-symbol --language python（compute → calculate）のプレビューで対象の木が変わらず、apply の後に期待の木とバイト列で一致し（別ファイルの from import と core.compute() を含む）、git status --porcelain --ignored が変わったファイルと .venv/ だけ（.ropeproject/、__pycache__/ がない）。要約の警告に mock.patch の行の LEFTOVER_REFERENCE が出る", verifies: ["R-02", "R-04", "R-06"]}
	"T-13": {title: "通し（クラスのメンバー）: A.run → execute で A のメソッドと A().run() だけが変わり、B.run と b.run() は変わらない。注釈だけで型が決まる a.run() は変わらず、要約の警告に UNSURE_REFERENCE が出る。apply の後に期待の木と一致する", verifies: ["R-04"]}
	"T-14": {title: ".venv の site-packages に対象の root（と src）を指す .pth を置いても、プランの edits・base_hashes の前パスは root からの相対パスだけで、.pth がないときのプランと同じ", verifies: ["R-02"]}
	"T-15": {title: "旧修飾名: src レイアウトの pkg/core.py の Name は pkg.core.Name、ClassName.member は pkg.core.ClassName.member、pkg/__init__.py は pkg.Name、どの source folder にも入らないファイルは root からの相対で作る", verifies: ["R-06"]}
}

verification: """
	各手順で test_commands を通してからコミットする。CP-1（S-02 の後）で code-reviewer が、影の作業コピーと ChangePlan への変換の契約（iss-00009・iss-00010 の土台）を確かめる。
	最後に final-quality-gate を開始のコミット 7ae5784 から1回行い、PR の CI（ubuntu-latest と macos-latest、Python 3.11 と 3.14）の合格を確かめる。
	"""

rollback: "新しいバックエンドと依存を足す PR なので、マージのコミットを revert すれば元に戻る（Python の起動は not_installed に戻る）。"

exit: "PR の CI が合格し、最終品質ゲートの closure.md が合格のコミットを指し、統括がマージした。"

gates: {
	checkpoints: {
		"CP-1": {
			last_step: "S-02"
			range:     "開始のコミット 7ae5784 から S-02 の終わりのコミットまで"
			reviewers: ["code-reviewer（Claude）opus / medium"]
			reason:    "バックエンドの入口の契約と、影の作業コピー・ChangePlan への変換は、iss-00009・iss-00010 がそのまま使う土台として固まる境界"
		}
	}
	final_quality_gate: {
		scope:          "開始のコミット 7ae5784 から S-04 の終わりまでの全変更"
		perspectives:   ["requirements-closure", "test-adequacy", "target-non-pollution（対象への書き込み・作成がないこと、影の後始末）", "public-oss-boundary", "ci-portability（macOS と Linux、Python 3.11 と 3.14）"]
		test_commands:  ["uv sync --locked", "uv run ruff check", "uv run ruff format --check", "uv run pyright", "uv run pytest", "git diff --check 7ae5784"]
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
		spec: {task: "仕様化と、区切りのレビュー・最終品質ゲート・PR（タスク担当）", model: "opus", effort: "medium", rationale: "統括（Opus 5.5 / medium、run_ba7f3dbc9ec4）が起動。方針 §2 のタスク担当 × standard"}
		impl: {task: "S-01〜S-04 の実装（implement に従う。Orca の worker、provider codex）", model: "gpt-6.2-sol", effort: "medium", rationale: "方針 §2 の実装担当（テストで確かめられる実装。バックエンド）× standard。本人の言葉（2026-12-04、統括の依頼書）:『コーディングについては基本的にGPT-6.2ソルを活用するようにしてください。』。手順が4つでタスク担当と別の提供元なので、別のセッションにする"}
	}
	reviews: {
		spec: {role: "仕様のレビュー（spec-reviewer）", after: "S-01", model: "opus", effort: "medium"}
		code: {role: "区切りのレビュー CP-1（code-reviewer）", after: "S-02", model: "opus", effort: "medium"}
		gate: {role: "最終品質ゲート（quality-gate-reviewer）", after: "S-04", model: "opus", effort: "medium"}
	}
}

// 仕様のレビューは実装の前に行う。CUE の reviews.after は手順を指す必要があるので S-01 と書くが、実際の時機は S-01 の前。
