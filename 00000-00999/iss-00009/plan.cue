package spec

// 計画（Issue）。作業しながら、手順の status をここで更新する。

goal: "Python のバックエンドが move-file（モジュールとパッケージの移動・改名）の ChangePlan を返し、統合核の CLI からプレビュー → apply → 期待の木までを、macOS と Linux の CI で確かめた状態で main に入れる。"

// 各手順は TDD（tdd スキル）で、先にテストを書いて失敗を見てから実装する。各手順の終わりに、その時点の test_commands を通してコミットする。
// 開始のコミットは ab48c55（main、iss-00008 のマージ）。
steps: {
	"S-01": {title: "move-file の要求の受け付け（D-02）、パスとモジュール名の規則・存在・手順の順（D-03）、leftover_patterns（D-04）、モジュール（.py）の改名・移動・組み合わせと __init__.py の作成（D-05 のファイルの部分、D-01 の engine.py・operations.py の追加）。iss-00008 の T-01 の move-file の operation_not_implemented の場合を move-symbol だけに直す。確かめ: T-01〜T-05。完了: test_commands が通る。区切りのレビューなし", realizes: ["R-01", "R-02", "R-04", "F-01", "F-02", "F-03"], status: "done", session: "impl"}
	"S-02": {title: "パッケージ（ディレクトリ）の改名・移動・組み合わせ（D-05 のディレクトリの部分。外を指す相対 import の絶対 import への書き換え）、影に写す集合を広げる引数と symlink_in_package、IGNORED_FILES_NOT_MOVED（D-06）、移動の後の import の事後の検査（D-08。モジュールとパッケージの両方の移動・改名に当てる）。確かめ: T-06〜T-08、T-12。完了: test_commands が通る。区切りのレビューなし", realizes: ["R-03", "F-02", "F-03", "F-04"], status: "doing", after: ["S-01"], session: "impl"}
	"S-03": {title: "fixture（tests/fixtures/python/move_module、move_package）と統合核の CLI からの通しのテスト（D-07）、README の開発の節の追記（Python の move-file の対象と制限: `to` は移動先のパスそのもの、名前空間パッケージと .pyi は対象外、新しいディレクトリへの __init__.py の作成、source folder の直下への移動と __init__.py のない途中のディレクトリをまたぐ移動は UNSUPPORTED_TARGET、Rope が書き換えない位置の import が壊れる移動は F-04 で止まる）。確かめ: T-09〜T-11。完了: test_commands が通り、全受け入れの条件にテストがある", realizes: ["R-02", "R-03", "R-04", "R-05"], status: "todo", after: ["S-02"], session: "impl"}
}

tests: {
	"T-01": {title: "要求: move-file の args の鍵の過不足・空の値・型の誤りが INVALID_REQUEST（details.field は args）。move-symbol は INVALID_REQUEST（operation_not_implemented）のまま。子プロセスのバックエンドに move-file を送った成功の応答が、iss-00007 の backend._decode_response と統合核の changeplan の検証（D-02 の条件1〜4）を通る", verifies: ["R-01"]}
	"T-02": {title: "パスの規則（F-02）: source_not_found、same_path、destination_inside_source、not_a_module_path（.py で終わらない、識別子でない部分、キーワード）が INVALID_REQUEST。シンボリックリンク・.pyi・.txt の not_a_module、init_module（from と、to の名前が __init__.py）、namespace_package、source_folder、not_in_listing（Git で無視された .py）、outside_source_folders（from と to の両方。source_roots を指定）、destination_not_in_package（src レイアウトで src の直下へのモジュールとパッケージの移動、__init__.py のない既存のディレクトリへの移動、__init__.py が Git で無視された既存のディレクトリへの移動）、source_not_in_package（__init__.py のないディレクトリの下からの移動）、source_folder_is_package（Q を含む source folder に __init__.py がある。P が source folder そのもののときは P の側を確かめない）が UNSUPPORTED_TARGET。src の直下のモジュールの同じディレクトリの中の改名は通る。どれも影を作らず（作業ディレクトリに shadow- が残らない）に返る", verifies: ["F-02"]}
	"T-03": {title: "存在（F-01）: to に既存のファイル、既存のディレクトリ、途中の階層のファイルがあると DESTINATION_EXISTS（details.path）。from と大文字・小文字だけ違い同じファイルを指す to は存在しない（samestat の場合を作るか、規則の関数を直接確かめる）。移動と改名の組み合わせで Q/<from の名前> があれば改名してから移動を選び、P/<to の名前> もあれば DESTINATION_EXISTS（intermediate_exists）", verifies: ["F-01"]}
	"T-04": {title: "モジュール: 改名（pkg/a.py → pkg/alpha.py）、移動（→ pkg/sub/a.py）、組み合わせ（→ pkg/sub/b.py。途中の場所がある場合の逆の順も）のそれぞれで、別のファイルの import pkg.a、import pkg.a as x、from pkg.a import f、from pkg import a、from ..a import f、from . import a と参照が新しいモジュールを指し、moves が1件、移動したモジュールの相対 import が元と同じモジュールを指す。新しいディレクトリ（2段）のうち source folder より下のすべてに空の __init__.py が creates で入り、既存のパッケージの下への移動では作られない。プランが統合核の changeplan の検証を通る", verifies: ["R-02"]}
	"T-05": {title: "leftover_patterns: src レイアウトの src/pkg/a.py は [\"pkg.a\", \"pkg/a\"]、パッケージ src/pkg/sub は [\"pkg.sub\", \"pkg/sub\"]、source folder の直下の a.py は [\"a\"]、source_roots の指定で最も深い source folder が使われる", verifies: ["R-04"]}
	"T-06": {title: "パッケージ: 改名（pkg/sub → pkg/subpkg）、移動（→ other/sub）、組み合わせ（→ other/renamed）のそれぞれで、外からの絶対 import・相対 import（from .sub import x）・参照と中の絶対 import が新しい場所を指し、中を指す相対 import は変わらず、移動では中から外を指す相対 import（from ..a import f）が絶対 import になる。py.typed とデータファイル（UTF-8 でないバイト列を含む）が moves と base_hashes に入り edits に入らない。中の写す集合にシンボリックリンクがあると UNSUPPORTED_TARGET（symlink_in_package）", verifies: ["R-03", "F-02"]}
	"T-07": {title: "移動しないファイルの警告: Git の worktree で .gitignore に当たるパッケージの中のファイルと __pycache__ の下のファイルがあると IGNORED_FILES_NOT_MOVED が1件（path は from、message に数）。Git の外では既知の除外（__pycache__ など）の下のファイルで同じ。なければ警告がない。rename-symbol（build_plan の新しい引数なし）の写す集合と結果は変わらない", verifies: ["R-03"]}
	"T-08": {title: "誤り（F-03）: 関わる別のファイルの構文の誤りが UNSUPPORTED_SYNTAX（path）、Rope の RefactoringError と予期しない例外（engine の関数の差し替え）が ENGINE_ERROR で plan を持たない、対象の Python の版が CLI より新しいと UNSUPPORTED_ENGINE、計算の途中で移動する Python 以外のファイルを書き換えると BACKEND_RACE。どれも作業ディレクトリに影が残らない", verifies: ["F-03"]}
	"T-09": {title: "通し（move_module）: src レイアウトと外部 .venv の fixture の Git リポジトリで、統合核の CLI の move-file --language python（移動と改名の組み合わせ、新しいディレクトリへ）のプレビューで対象の木が変わらず、apply の後に .git/・.venv/ を除く対象の木が期待の木とパスとバイト列で一致し、git status --porcelain --ignored が意図した変更と .venv/ だけ（.ropeproject/、__pycache__/ がない）。要約の警告に importlib.import_module と mock.patch の行の LEFTOVER_REFERENCE が出る", verifies: ["R-05", "R-02", "R-04"]}
	"T-10": {title: "通し（move_package）: パッケージの移動と改名の組み合わせのプレビューで対象の木が変わらず、apply の後に期待の木と一致し（py.typed・データファイルが移動し、元のディレクトリに残らない）、Git が無視するファイルは元の場所に残り、要約の警告に IGNORED_FILES_NOT_MOVED が出る。git status --porcelain --ignored は意図した変更と無視されるもの（.venv/、意図した無視のファイル）だけ", verifies: ["R-05", "R-03"]}
	"T-12": {title: "事後の検査（F-04）: パッケージの中の関数の本体の `from ..shared import value` があるパッケージの移動が UNSUPPORTED_TARGET（relative_import_not_rewritten、path と line）で、影が残らない。関数の中の `from pkg import a` が残るモジュールの移動が UNSUPPORTED_TARGET（import_not_rewritten）。関数の中の中を指す相対 import（`from . import inner`）とモジュールの直下の import だけのパッケージの移動・改名、モジュールの移動・改名は止まらない（T-04、T-06 の場合が通る）。検査の関数を直接呼んだ単位のテストで、写像、`__init__` の基準、移動で上がりすぎになる相対 import（pkg/sub/deep/m.py の関数の中の `from ...x import y` を pkg/m.py へ移す）が relative_import_not_rewritten になること、移動の前から上がりすぎの相対 import は止めないことを確かめる", verifies: ["F-04"]}
	"T-11": {title: "回帰: iss-00008 の import の静的な検査（T-03）、rename-symbol と doctor の単位・通しのテストが、変えずに（move-file の operation_not_implemented の場合を除く）通る", verifies: ["R-01"]}
}

verification: """
	各手順で test_commands を通してからコミットする。区切りのレビューは置かない（理由は gates）。
	最後に final-quality-gate を開始のコミット ab48c55 から1回行い、PR の CI（ubuntu-latest と macos-latest、Python 3.11 と 3.14）の合格を確かめる。
	"""

rollback: "新しい操作を足す PR なので、マージのコミットを revert すれば元に戻る（move-file は operation_not_implemented に戻る）。"

exit: "PR の CI が合格し、最終品質ゲートの closure.md が合格のコミットを指し、統括がマージした。"

gates: {
	checkpoints: "なし（土台は iss-00008 の CP-1 で固まっており、この Issue の3手順は同じ部品への足し算で、iss-00010 がこの Issue の途中の成果を待たない。最終品質ゲートで全体を確かめる）"
	final_quality_gate: {
		scope:          "開始のコミット ab48c55 から S-03 の終わりまでの全変更"
		perspectives:   ["requirements-closure", "test-adequacy", "target-non-pollution（対象への書き込み・作成がないこと、影の後始末）", "public-oss-boundary", "ci-portability（macOS と Linux、Python 3.11 と 3.14）", "epic-contract（epic-00003 D-01 の守り方と epic-00002 D-02 の存在の規則）"]
		test_commands:  ["uv sync --locked", "uv run ruff check", "uv run ruff format --check", "uv run pyright", "uv run pytest", "git diff --check ab48c55"]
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
		spec: {task: "仕様化と、最終品質ゲート・PR（タスク担当）", model: "opus", effort: "medium", rationale: "統括（Opus 5.5 / medium、run_ba7f3dbc9ec4）が起動。方針 §2 のタスク担当 × standard"}
		impl: {task: "S-01〜S-03 の実装（implement に従う。Orca の worker、provider codex）", model: "gpt-6.2-sol", effort: "medium", rationale: "方針 §2 の実装担当（テストで確かめられる実装。バックエンド）× standard。本人の言葉（2026-12-04、統括の依頼書）:『コーディングについては基本的にGPT-6.2ソルを活用するようにしてください。』。手順が3つでタスク担当と別の提供元なので、別のセッションにする"}
	}
	reviews: {
		spec: {role: "仕様のレビュー（spec-reviewer）", after: "S-01", model: "opus", effort: "medium"}
		gate: {role: "最終品質ゲート（quality-gate-reviewer）", after: "S-03", model: "opus", effort: "medium"}
	}
}

// 仕様のレビューは実装の前に行う。CUE の reviews.after は手順を指す必要があるので S-01 と書くが、実際の時機は S-01 の前。
