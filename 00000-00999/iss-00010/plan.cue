package spec

// 計画（Issue）。作業しながら、手順の status をここで更新する。

goal: "Python のバックエンドが move-symbol（トップレベルのクラス・関数・変数の、既存・新しいモジュールへの移動）の ChangePlan を返し、統合核の CLI からプレビュー → apply → 期待の木までを、macOS と Linux の CI で確かめた状態で main に入れる。"

// 各手順は TDD（tdd スキル）で、先にテストを書いて失敗を見てから実装する。各手順の終わりに、その時点の test_commands を通してコミットする。
// 開始のコミットは 47eb796（main、iss-00009 のマージ）。
steps: {
	"S-01": {title: "move-symbol の要求の受け付け（D-02）、要求・パス・シンボルの規則と移動先の同名（D-03 の手順1〜10）、Rope の MoveGlobal による既存・新しいモジュールへの移動と Rope の import の形の設定（D-04。前処理と事後の検査はまだ呼ばない）、leftover_patterns（D-07）、共有の部品の公開（D-01 の movefile.py・symbols.py）。iss-00008 の T-01 の move-symbol の operation_not_implemented の場合を消す。確かめ: T-01〜T-05。完了: test_commands が通る。区切りのレビューなし", realizes: ["R-01", "R-02", "R-03", "R-05", "F-01", "F-02", "F-03", "F-05"], status: "done", session: "impl"}
	"S-02": {title: "前処理の書き換え（D-05）と、事後の検査と IMPORT_REMOVED の警告（D-06）を move-symbol の流れに入れる。確かめ: T-06〜T-08。完了: test_commands が通る。区切りのレビューなし", realizes: ["R-02", "R-04", "F-03", "F-04"], status: "doing", after: ["S-01"], session: "impl"}
	"S-03": {title: "fixture（tests/fixtures/python/move_symbol と expected_<場合>）と統合核の CLI からの通しのテスト（D-08）、README の開発の節の追記（Python の move-symbol の対象と制限: トップレベルの名前1つ、既存・新しいモジュール、新しいディレクトリは作らない、__init__.py と .pyi は対象外、source folder とパッケージの連なりの制限、前処理が書き換える import の形、事後の検査で止まる場合、スター import・__all__・global で止まること、IMPORT_REMOVED の警告）。確かめ: T-09〜T-10。完了: test_commands が通り、全受け入れの条件にテストがある", realizes: ["R-02", "R-03", "R-04", "R-05", "R-06"], status: "todo", after: ["S-02"], session: "impl"}
}

tests: {
	"T-01": {title: "要求: move-symbol の args の鍵の過不足・空の値・型の誤りが INVALID_REQUEST（details.field は args）。子プロセスのバックエンドに move-symbol を送った成功の応答が、iss-00007 の backend._decode_response と統合核の changeplan の検証（D-02 の条件1〜4）を通る。operation_not_implemented がどの操作でも返らない", verifies: ["R-01"]}
	"T-02": {title: "規則（F-03）: symbol が識別子でない（ドット、キーワード、空白）・source_not_found・same_path・not_a_module_path（to が .py で終わらない（既存の .pyi を含む）、識別子でない部分）が INVALID_REQUEST。from のシンボリックリンク・.pyi・ディレクトリと、既存の to のシンボリックリンク・ディレクトリ（名前が .py で終わるもの）の not_a_module、init_module（from と to）、not_in_listing（Git で無視された from と既存の to）、outside_source_folders（source_roots を指定）、destination_parent_missing（親がない、親の途中がファイル）、source_not_in_package・destination_not_in_package（__init__.py のないディレクトリの下）、source_folder_is_package、import・not_top_level（if の中の定義）・unsupported_assignment（a, b = ...、a = b = ...、注釈だけ）・shared_line（`value = 1; keep = 2` の value、前の文と `;` で同じ行の定義）・global_statement・listed_in_all（リスト、タプル、+=）・star_import（ほかのファイルの関数の中のスター import を含む）が UNSUPPORTED_TARGET（details.reason、path、該当では line）。source folder の直下のモジュール間の移動（src/a.py → src/b.py）は通る。どれも作業ディレクトリに影が残らない", verifies: ["F-03"]}
	"T-03": {title: "シンボルの解決（F-01）: ない名前が SYMBOL_NOT_FOUND（candidates に名前）、同じ名前の2つの束縛（def と代入、if の中と外）が SYMBOL_AMBIGUOUS（candidates に line）。移動先の同名（F-02）: 移動先のトップレベルの def・class・代入・別の import・if の中の定義が DESTINATION_EXISTS（path、symbol、line）、モジュールの本体の直下の、移動元からそのシンボルを import する文（絶対、相対、as 同名）だけなら DESTINATION_EXISTS にならない（その文が移動の後に消えることは、前処理が入る S-02 の T-06、T-08 で確かめる）", verifies: ["F-01", "F-02", "R-02"]}
	"T-04": {title: "移動（Rope の部分）: クラス（装飾子とコメントつき）・関数（async def を含む）・変数（注釈つきを含む）のそれぞれを既存のモジュールと新しいモジュールへ移すと、移動元から定義が消え、移動先に入る。移動したシンボルが移動元の名前を使い、移動元がそのシンボルをもう使わない場合に、その名前の import が from <S> import <名前> の形で移動先に入る。別の場合として、移動元がまだ使い、移動したシンボルが移動元の名前を使わない（ほかのモジュールの名前は使ってよい）場合に、移動元に from <D> import <symbol> が入り、移動先にほかのモジュールの import が入る（同じ場合の中で両方を作らない。S-02 の circular_import に当たるため）。利用側の絶対の名前の import（モジュールの直下）と import pkg.a・from pkg import a・import pkg.a as x を通した属性参照が移動先を指す。新しいモジュールは creates に1件（最終の内容）。プランが統合核の changeplan の検証を通る。rename-symbol と move-file の出力（iss-00008、iss-00009 のテスト）が変わらない", verifies: ["R-02", "R-03"]}
	"T-05": {title: "leftover_patterns と誤り（F-05）: src レイアウトの src/pkg/a.py の Foo は [\"pkg.a.Foo\"]、source_roots の指定で最も深い source folder が使われる。移動元・移動先の構文の誤りが UNSUPPORTED_SYNTAX（path、line）、関わる別のファイルの構文の誤りが UNSUPPORTED_SYNTAX、Rope の RefactoringError と予期しない例外（engine の関数の差し替え）が ENGINE_ERROR で plan を持たない、対象の Python の版が CLI より新しいと UNSUPPORTED_ENGINE、計算の途中で前パスのファイルを書き換えると BACKEND_RACE。どれも作業ディレクトリに影が残らない", verifies: ["R-05", "F-05"]}
	"T-06": {title: "前処理（D-05）: 相対（level 1 と 2）、別名、関数の中、try の中、__init__.py の相対と絶対の再エクスポート（__all__ の有無）、複数の名前の文（残りと移動の2文、行頭の空白を保つ）、移動先が相対の基準の外なら絶対になること、のそれぞれで、書き換えの後の文の文字列を、関数を直接呼ぶ単位のテストで確かめる。; の後ろの文、文の後ろにコメント以外がある文、括弧の中にコメントがある文（2文にする場合と1文の場合）が import_not_rewritable（path、line）。UTF-8 の複数バイトの文字が文の前の行にあっても位置がずれない。移動先の本体の直下の、移動元からそのシンボルを名前で import する文（絶対、相対、`as` 同名）から別名が除かれる（それだけの文は行ごと消え、ほかの名前もある文は残りの1文になる）", verifies: ["R-02", "R-04", "F-03"]}
	"T-07": {title: "事後の検査（F-04）: 検査の関数を直接呼ぶ単位のテストで、import_not_rewritten（関数の中に残る旧の import）、reference_not_rewritten（import pkg.a、import pkg.a as x、from pkg import a、from . import a を通した残りの参照）、move_incomplete、circular_import（移動の前からの循環は止めない、TYPE_CHECKING の中は数えない、移動先が新しい場合）、destination_name_collision、import_removed_in_use（移動元、既存の移動先、利用側のそれぞれで消えた import を、ほかのファイルが名前の import と属性参照で使う場合）を確かめ、最初の1件の選び方と count を確かめる。IMPORT_REMOVED の警告は、移動元・移動先・利用側の消えた import のうち、当然消えるもの（S そのものの import、symbol の import、移すシンボルだけが使っていた import）を除いたものにだけ、パスと名前の順で出る", verifies: ["F-04"]}
	"T-08": {title: "流れの中の前処理と事後の検査: バックエンドの move-symbol で、関数の中・相対・別名の import と相対・絶対の再エクスポートが移動先を指すプランになること、移動するシンボルが移動元の名前を使い移動元がそのシンボルを使い続ける移動が UNSUPPORTED_TARGET（circular_import）で影が残らないこと、移動元の使われていない import と、属性参照の利用側の移動元からの使われていない import が IMPORT_REMOVED の警告になること、移動先の移動元からの名前の import（クラスと変数のそれぞれで、絶対・相対・`as` 同名）が消え、移動の後の移動先を import できること", verifies: ["R-02", "R-04", "F-04"]}
	"T-09": {title: "通し（move_symbol の5つの場合: class_existing、class_new、function_new、variable_existing、variable_new）: src レイアウトと外部 .venv の fixture の Git リポジトリで、統合核の CLI の move-symbol --language python のプレビューで対象の木が変わらず、apply の後に .git/・.venv/ を除く対象の木が期待の木とパスとバイト列で一致し、git status --porcelain --ignored が意図した変更と .venv/ だけ（.ropeproject/、__pycache__/ がない）。要約の警告に mock.patch の行の LEFTOVER_REFERENCE が出る（class_existing、class_new）。apply の後の木で、子プロセスの Python が利用側と再エクスポートの利用側を import し、移したシンボルを使える", verifies: ["R-06", "R-02", "R-03", "R-04", "R-05"]}
	"T-10": {title: "回帰: iss-00008 の import の静的な検査（T-03）、rename-symbol、move-file、doctor の単位・通しのテストが、変えずに（move-symbol の operation_not_implemented の場合を除く）通る", verifies: ["R-01"]}
}

verification: """
	各手順で test_commands を通してからコミットする。区切りのレビューは置かない（理由は gates）。
	最後に final-quality-gate を開始のコミット 47eb796 から1回行い、PR の CI（ubuntu-latest と macos-latest、Python 3.11 と 3.14）の合格を確かめる。
	"""

rollback: "新しい操作を足す PR なので、マージのコミットを revert すれば元に戻る（move-symbol は operation_not_implemented に戻る）。"

exit: "PR の CI が合格し、最終品質ゲートの closure.md が合格のコミットを指し、統括がマージした。"

gates: {
	checkpoints: "なし（土台は iss-00008 の CP-1 と iss-00009 の最終品質ゲートで固まっており、この Issue の3手順は同じ部品への足し算で、ほかの Issue がこの Issue の途中の成果を待たない。最終品質ゲートで全体を確かめる）"
	final_quality_gate: {
		scope:          "開始のコミット 47eb796 から S-03 の終わり（PR の前に origin/main を取り込んだなら、そのマージの後）までの全変更"
		perspectives:   ["requirements-closure", "test-adequacy", "target-non-pollution（対象への書き込み・作成がないこと、影の後始末）", "public-oss-boundary", "ci-portability（macOS と Linux、Python 3.11 と 3.14）", "epic-contract（epic-00003 D-01 の守り方と、2026-12-04 の前処理の判断の条件: 文の種類ごとの fixture、漏れと循環 import の停止、扱えない形を黙って通さないこと）"]
		test_commands:  ["uv sync --locked", "uv run ruff check", "uv run ruff format --check", "uv run pyright", "uv run pytest", "git diff --check 47eb796"]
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
