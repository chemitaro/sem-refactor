package spec

// 要件（Issue）。型 specdock/v1。親は epic-00041（plan.cue の slices."iss-00042"、design.cue の D-01〜D-03）。

// 型の版。消さない。
schema: "specdock/v1"

assurance: {
	level:  "standard"
	reason: "Rope の設定1つを move-file の操作に限って変え、残りの参照の検出（警告だけ）の形を足し、文書を直す。誤りは preview の差分と警告で見え、apply の前に止められ、Git で戻せる。apply の安全の経路は変えない。strict に上げると coding-task の merge の規則でエージェントのマージができず、本人はマージしない（mvp の merge の許可）ため、既存のテストをすべて通すことと最終品質ゲートで代える"
}

purpose: "Python の move-file が import をほかの文の前へ動かす不具合と、空の `__init__.py` の改行を消す不具合を直し、正規表現の形で残る古いパスを検出し、実使用で詰まった点とライブラリ（Rope）の問題を文書にする。"

background: """
	- 実プロジェクトでの使用（epic-00041 の background）で、`alembic/env.py` の model の import（`sys.path.insert` と環境変数の設定の後に置いたもの）が、move-file の preview で先頭の import の塊へ動かされた（適用すると起動の順が壊れる）。空の `__init__.py`（改行1バイト）4件から改行が消えた。ファイルを自動で見つける試験の正規表現 `...[.]app_services[.]...` が古いパスのまま残り、空振りした。
	- タスク担当の分析（2026-12-07）: Rope 1.16.0 の `rope.refactor.importutils.module_imports.ModuleImports.get_changed_source()` は、`pull_imports_to_top`（既定 True）のとき、ファイルのすべてのトップレベルの import を外し、最初の import の位置に集め直す。import の無い改行だけのファイルは、この組み立てで `""` になる。False のときは `_rewrite_imports` で各 import をその場で書き換える。最小の構成（`sys.path.insert` の後の import を持つファイルと、改行だけの `__init__.py` を持つパッケージの移動）で両方を再現し、False で両方が直ることを確かめた。
	- 同じ設定を Project 全体に入れると、move-symbol の既存のテスト `test_move_function_spaces_the_new_import_in_the_source`（新しい import を docstring の後に置く）が落ちる。move-symbol は Rope の新しい import の置き場所に既定の動作を使っている。
	- move-file の経路だけに入れると、Python の既存のテストで落ちるのは `test_module_move_through_cli_and_apply` の1件だけで、差は `tests/fixtures/python/move_module/expected/src/pkg/relative.py` の import と本文の間の空行（元のファイルにある空行を、今の既定の動作が消していた）。
	- `STATE_DIR_UNWRITABLE` のヒントは既に `SEM_REFACTOR_STATE_DIR` を案内するが、`skills/semantic-refactoring/SKILL.md` の誤りの表に無い。
	"""

includes: [
	"Python の move-file（`move_module`、`rename_module`、`preserve_package_imports` の Rope の呼び出し）で `pull_imports_to_top` を False にすること",
	"残りの参照の検出で、ドットを含む名前を `\\.`（バックスラッシュが1つ以上）と `[.]` の区切りでも照合すること",
	"README の既知の制限と Skill の手順・誤りの表の更新（サンドボックス、移動の後の整形、文字列のパスの点検、Rope の問題の記録）",
	"上に伴う `docs/reference.md` の最小の書き換え",
]

excludes: [
	"move-symbol と rename-symbol の import の置き方の変更",
	"自分の下への移動と namespace パッケージの移動（iss-00043）",
	"タプルや `Path` の組み立て、文字列の連結や正規表現の選択肢で分かれた古いパスの検出（行の文字列の照合では原理的に見つからない。文書で扱う）",
	"TypeScript のバックエンドの変更",
	"Rope の上流への報告（公開の外部への送信なので、行うなら利用者に確かめる）",
]

requirements: {
	"R-01": {
		title: "move-file が import をほかの文の前へ動かさない"
		text:  "Python の move-file で、移すモジュールを参照するファイルの import は、元の行の位置で書き換える。ほかの文（`sys.path.insert`、代入など）の後にある import を、先頭の import の塊へ動かさない。ほかの import の行も動かさない。移すモジュールそのものを名指す形（`from <移すモジュール> import 名前`、`import <移すモジュール>`）は、行末のコメントと括弧の折り返しを保ち、モジュールのパスだけを置き換える。親のパッケージから移すモジュールを取り込む形（`from <親> import <移すモジュール>`）を別のパッケージへ移すときは、Rope が文を作り直す（行末のコメントが消え、同じ親からの複数の文が1つにまとまる）が、文は元の位置に残る（R-05 で Rope の制限として記録する）。"
		acceptance: [
			"`sys.path.insert(...)` と代入の後に、`from pkg.old.rec import X  # noqa`、括弧で折り返して行末にコメントのある `from pkg.old.rec import (...)`、`import pkg.old.rec  # noqa: E402`、移さないモジュールの import を置いたファイルで、move-file の後のファイルの内容が、元の内容の `pkg.old.rec` を新しいパスに置き換えたものとバイトで一致する",
			"モジュールの移動（`move_module` の経路）、パッケージの移動（`preserve_package_imports` と `move_module` の経路）、同じ親の中の改名（`rename_module` の経路）の3つで、上が成り立つ",
			"`sys.path.insert(...)` の後の `from pkg.old import rec` を持つファイルで、`pkg/old/rec.py` を別のパッケージへ移すと、書き換えた import の文が `sys.path.insert(...)` の行より後にあり、ファイルの import 以外の行の順と内容が変わらない",
		]
	}
	"R-02": {
		title: "move-file が、書き換えの要らない空の `__init__.py` の中身を変えない"
		text:  "移すパッケージの中と、参照を書き換えないファイルの、改行だけの `__init__.py`（`\"\\n\"`）は、移した後も同じバイトである。"
		acceptance: [
			"`\\n` だけの `__init__.py` を、移すパッケージの直下と下のパッケージに持つパッケージの移動で、移した先の `__init__.py` がどれも `\\n` のまま",
		]
	}
	"R-03": {
		title: "move-symbol の import の置き方は変わらない"
		text:  "move-symbol と rename-symbol の結果は、今と同じである（Rope の設定は move-file の操作の間だけ変え、終わったら元に戻す）。"
		acceptance: [
			"既存の move-symbol と rename-symbol のテストが、書き換えずに通る",
			"move-file の操作の後、同じ Rope の Project の `pull_imports_to_top` が元の値に戻っている（例外のときも）",
		]
	}
	"R-04": {
		title: "残りの参照の検出が、エスケープしたドットの形を見つける"
		text:  "`/` を含まない残りの参照の名前で、`.` を含むもの（例 `pkg.old`）は、各 `.` を `.`、1つ以上の `\\` に続く `.`、`[.]` のいずれでも照合する。両端の識別子の境界の扱いは今と同じ。警告の `pattern` は元の名前のまま。"
		acceptance: [
			"`pkg[.]old`、`pkg\\.old`、`pkg\\\\.old`（テキストでバックスラッシュ2つ）、`pkg[.]old[.]sub` を含む行で、`pkg.old` の `LEFTOVER_REFERENCE` が出て `pattern` が `pkg.old`",
			"`pkg[.]older`、`mypkg[.]old`、`pkg_old` では出ない（境界）",
			"既存の `test_preview_leftover_pattern_boundaries` の各場合の結果が変わらない",
		]
	}
	"R-05": {
		title: "README と Skill が、実使用で詰まった点の対処と Rope の問題を説明する"
		text:  "Skill の誤りの表に `STATE_DIR_UNWRITABLE`（サンドボックスなどで既定の状態ディレクトリに書けないとき、対象と Git の木の外の書けるディレクトリを `SEM_REFACTOR_STATE_DIR` にする）を足す。Skill の確かめの手順に、移動の後の import の並びと折り返しの崩れを、対象の整形の道具（例 `ruff check --select I --fix`）で、変更したファイルに限って直すことを足す。残りの参照の手順に、文字列のパスを `/`、`.`、`\\.`、`[.]`、タプル、`Path` の組み立ての形で探すことと、ファイルを走査するテストが1件以上を見つけることを確かめることを足す。README の既知の制限に、Rope の3つの問題（既定の `pull_imports_to_top` による import の移動、改行だけのファイルを空にする動き、`from <親> import <移すモジュール>` の文の作り直し）と sem-refactor の回避（前の2つ）、移動の後の整形、残りの参照の検出の範囲を書く。"
		acceptance: [
			"SKILL.md の Reading errors の表に `STATE_DIR_UNWRITABLE` の行があり `SEM_REFACTOR_STATE_DIR` に触れる",
			"SKILL.md の手順に、整形の道具を変更したファイルに限ってかけることと、`[.]`・`\\.`・タプル・`Path` の形の点検と、走査するテストの件数の確かめがある",
			"README の Known limitations の Python の節に `pull_imports_to_top` と改行だけのファイルの記述と、`from <親> import <移すモジュール>` の形の文を Rope が作り直す（コメントが消え、文がまとまる）ことの記述があり、General の節に残りの参照の検出の形の範囲（`\\.`・`[.]` は見つけ、タプル・`Path` の組み立て・連結・選択肢は見つけない）がある",
			"`tests/test_docs.py` に、上の3つの受け入れの各項目の語句（design D-03 のテストの一覧）を確かめるテストがあり、README の e2e のテストと機械固有のパスの検査が通る",
		]
	}
}

failures: {
	"F-01": {
		title: "修正で既存の安全の検査（ハッシュ、境界、ロック、移動の後の import の検査 `check_imports`）が弱まらない"
	}
}

constraints: [
	"CLI の JSON の形、終了コード、誤りのコード、警告のコードと項目を変えない",
	"対象のリポジトリを汚さない（AGENTS.md）。テストの対象と状態ディレクトリは一時ディレクトリの中に作る",
	"公開 OSS の境界（秘密、機械固有の絶対パス、非公開のリポジトリやプロジェクトの名前を入れない）",
	"既存のテストを消さず緩めない。期待の更新は design D-01 が名指しする `tests/fixtures/python/move_module/expected/src/pkg/relative.py` の1件だけ",
]

decisions: [
	"保証レベルは standard（理由は assurance.reason）。タスク担当、2026-12-07",
	"設定は Project 全体でなく move-file の Rope の呼び出しの間だけ変える（全体だと move-symbol の既存のテストが落ちる。background）。タスク担当、2026-12-07",
	"`relative.py` の期待の空行の追加は、元のファイルの空行を保つ正しい動きへの更新であり、テストを緩めることではない。タスク担当、2026-12-07",
	"`from <親> import <移すモジュール>` の文の作り直し（コメントの消失と文の結合）は Rope の MoveModule の動きで、sem-refactor の設定では避けられないので、位置が保たれることだけを要件にし、README に記録する。spec-review round 1 の P1 の実測（2026-12-07）による。タスク担当",
	"Rope の問題は README に記録し、上流への報告はしない（excludes）。利用者の指示『内部で使用しているライブラリに問題がある場合…文章で共有するように…記録に残すように』（2026-12-07）",
]
