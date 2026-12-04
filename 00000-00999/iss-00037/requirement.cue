package spec

// 要件（Issue）。型 specdock/v1。親は epic-00026（plan.cue の slices."iss-00037"、design.cue の D-06）。

// 型の版。消さない。
schema: "specdock/v1"

assurance: {
	level:  "standard"
	reason: "直すのは apply の失敗の経路（退避の読み込み、作りかけのディレクトリ）と一時領域の置き場所、版の表示と文書で、成功の経路の書き込みの順と検査は変えない。誤りは apply の前の拒否か、既存の戻しと Git で回復できる。strict に上げると coding-task の merge の規則でエージェントのマージができず、本人はマージしない（統括の依頼書）ため、既存のテストをすべて通すことと最終品質ゲートで代える"
}

purpose: "Phase 1 の統合核と TypeScript のバックエンドに残った弱い点（置き換え直前の照合の退行の見張り、肥大化した退避の読み込み、作成直後の失敗で残る空のディレクトリ、TMPDIR に残る `sem-refactor-ts-*`）を直し、`--version` と `BACKUP_CORRUPT` の文書を足す。"

background: """
	- iss-00027 の最終品質ゲート iss-00027-fqg2 の P2（closure.md の「P2・P3（情報）」）: FQG-TEST-01・FQG-TEST-08（置き換え直前の `verify_temporary_unchanged` だけを外す退行、または照合から大きさ・mtime を外す退行を、どのテストも検出しない）、FQG-REC-09（`_read_backup` が退避を全部読んでからハッシュを比べるので、肥大化した退避で MemoryError になり、CLI が `INTERNAL_ERROR` を返して F-01 の詳細が届かない）、FQG-REC-10（`mkdir` の後の `state_directory_identity` の lstat が失敗すると、片付けの条件の控えがなく空のディレクトリが残る。計画、退避、バックエンドの作業ディレクトリの3か所）。
	- iss-00027 の fqg1 の FQG-001（P3）と report.md の Residual Risks: README と `skills/semantic-refactoring/SKILL.md` に `BACKUP_CORRUPT` がない（`docs/reference.md` の表にはある）。
	- iss-00029 の report.md: CLI の締め切りでバックエンドが SIGKILL されると、TMPDIR に `sem-refactor-ts-*` の文脈のディレクトリが残ることがある（実装担当の実測）。TS のバックエンドは `os.tmpdir()` の下に作り、自分の `finally` でしか消さない。
	- `sem-refactor --version` は今 `INVALID_ARGUMENT`（終了コード2）になる（argparse に `--version` がない）。
	"""

includes: [
	"`sem-refactor --version`",
	"README の終了コード・誤りの表と、Skill の誤りの読み方への `BACKUP_CORRUPT` の追加",
	"置き換え直前の一時ファイルの照合の退行を検出するテスト（edit と、戻しの restore_replaced の2経路）",
	"退避の読み込みを記録した大きさで打ち切ること（退避の manifest に大きさを足す）",
	"計画、退避、バックエンドの作業ディレクトリを作った直後の照合の失敗で、空のディレクトリを残さないこと",
	"バックエンドの子プロセスの TMPDIR を、統合核が作って片付ける作業ディレクトリに向けること",
	"上の変更に合わせた `docs/reference.md` の最小の書き換え",
]

excludes: [
	"R-20（epic-00026 の手の確認のやり直し）。統括が iss-00035〜iss-00037 のマージの後に行う",
	"CLI そのものが SIGKILL で止まったときに、状態ディレクトリの `tmp/` に残るバックエンドの作業ディレクトリの片付け（今もある動き。R-06 は TMPDIR に残さないことまで）",
	"状態ディレクトリの片付けの lstat と rmtree の間の窓（iss-00027 の Residual Risks、FQG-SEC-07 の残り）",
	"新しい誤りのコード、終了コードの意味、CLI の JSON の封筒の形の変更",
	"TypeScript のバックエンドのソース（`backends/typescript/src/`）の変更。TMPDIR は統合核が子プロセスの環境で渡す",
]

requirements: {
	"R-01": {
		title: "`sem-refactor --version` が版を出して終了コード 0 で終わる"
		text:  "最上位の `--version` は、インストールされたパッケージ `sem-refactor` の版を `sem-refactor <版>` の1行で標準出力に出し、標準エラーには何も出さず、終了コード 0 で終わる。`--help` と同じく JSON の封筒は出さない。パッケージの記録が見つからない（ソースから直接読み込んだ）ときは `sem_refactor.__version__` を出す。"
		acceptance: [
			"`sem-refactor --version` の終了コードが 0、標準出力が `sem-refactor ` と `importlib.metadata.version(\"sem-refactor\")` の連結に改行を付けたもの、標準エラーが空",
			"`docs/reference.md` が `--version` を説明し、`test_reference_matches_cli_help_and_errors` が通る",
		]
	}
	"R-02": {
		title: "README と Skill が `BACKUP_CORRUPT` の意味と取るべき行動を説明する"
		text:  "README の Troubleshooting の誤りの表と、`skills/semantic-refactoring/SKILL.md` の「Reading errors」の表に `BACKUP_CORRUPT` を足す。意味（終了コード 6、戻しに要る退避が読めないか中身が違い、それ以上何も書かずに戻しを止めた）と、行動（止まって利用者に知らせ、`error.details` の `backup_dir` と `unrestored` と `git status` を確かめ、Git などで手で戻してから、もう一度プレビューする。apply を再試行しない）を書く。"
		acceptance: [
			"README の Troubleshooting の表と SKILL.md の「Reading errors」の表に `BACKUP_CORRUPT` の行があり、`backup_dir`、`unrestored`、`git status` に触れる",
			"README の e2e の印の付いた囲みは変わらず、`tests/test_docs.py` と `tests/test_readme_e2e_support.py` が通る",
		]
	}
	"R-03": {
		title: "置き換え直前の一時ファイルの照合を外す退行を、テストが検出する"
		text:  "一時ファイルの読み直しの検査（`write_verified_temporary` の中）の後、置き換え（`replace`）の前に、一時ファイルが同じ inode のまま書き換えられたとき、置き換え直前の `verify_temporary_unchanged` だけが止めることを、edit の経路と、戻しの `restore_replaced` の経路で確かめる。大きさが同じで mtime が違う書き換えと、mtime を控えに戻した大きさの違う書き換えの両方を用いる。"
		acceptance: [
			"edit と restore_replaced の2経路 × 2種類の書き換えの4件のテストで、書き換えた一時ファイルが対象の名前に置かれず（対象の中身が書き換えた内容でない）、誤りのコードと `details.reason` が今の仕様どおり（`changed_during_apply` を含む）",
			"置き換え直前の呼び出し（apply.py の edit と restore_replaced の `verify_temporary_unchanged`）を `verify_temporary` に戻す変異、または照合から `st_size` か `st_mtime_ns` を外す変異のそれぞれで、4件のうち少なくとも1件が失敗することを、実装担当が一時的な変異で確かめて report.md に記録する（変異はコミットしない）",
		]
	}
	"R-04": {
		title: "退避の読み込みが、記録した大きさを超えて読まずに `BACKUP_CORRUPT` で止まる"
		text:  "退避を作るときにファイルごとの大きさ（バイト数）を記録し、戻しで退避を読むときは記録した大きさ＋1バイトまでしか読まない。大きさが違えば、ハッシュを比べる前に `BACKUP_CORRUPT` として扱う（`details.reason` は `size_mismatch`）。"
		acceptance: [
			"退避のファイルを記録した大きさより大きくしたテストで、戻しが `BACKUP_CORRUPT`（終了コード 6）で止まり、`INTERNAL_ERROR` にならず、`error.details` に `backup_dir`、`corrupt`、`unrestored` があり、対象に退避の中身もほかの内容も書かない",
			"そのテストで、退避の読み込みが一度に読む量の合計が記録した大きさ＋1バイトを超えない（読み込みの呼び出しを見張って確かめる）",
			"退避の `manifest.json` の各項目に `size` があり、`docs/reference.md` の状態ディレクトリの節が説明する",
		]
	}
	"R-05": {
		title: "状態ディレクトリに作った直後の照合の失敗で、空のディレクトリを残さない"
		text:  "計画のディレクトリ（`plans/<plan_id>/`）、退避の試み（`plans/<plan_id>/backup/<timestamp>-<suffix>/`）、バックエンドの作業ディレクトリ（`tmp/<timestamp>-<suffix>/`）を作った直後に、所有の控え（`(st_dev, st_ino)`）を取る lstat が失敗したら、作ったばかりの空のディレクトリを消してから `STATE_DIR_UNWRITABLE` を返す。"
		acceptance: [
			"3か所それぞれで控えの取得を失敗させたテストで、`STATE_DIR_UNWRITABLE`（終了コード 4）になり、その親（`plans/`、`backup/` の下、`tmp/`）に新しいディレクトリが残らず、対象が変わらない",
		]
	}
	"R-06": {
		title: "バックエンドの一時領域が、システムの TMPDIR に残らない"
		text:  "統合核はバックエンドの子プロセスの環境の `TMPDIR` を、自分が作って片付ける作業ディレクトリ（状態ディレクトリの `tmp/` の下）に向ける。TypeScript のバックエンドの `sem-refactor-ts-*` はその下に作られ、締め切りでバックエンドを SIGKILL した後も、統合核の片付けで消える。CLI そのものが SIGKILL で止まっても、システムの TMPDIR には `sem-refactor-ts-*` を作らない。ほかの実行の作業ディレクトリは消さない。"
		acceptance: [
			"バックエンドの子プロセスが受け取る `TMPDIR` が、その実行の作業ディレクトリ（子の cwd）と同じ（値を出力しない比較で確かめる）",
			"応答しない偽の tsserver の TypeScript の操作を統合核から小さい `--timeout` で実行すると `BACKEND_TIMEOUT` になり、テストが渡した TMPDIR にも状態ディレクトリの `tmp/` にも何も残らない",
			"同じ対象で CLI のプロセスだけを、`sem-refactor-ts-*` が状態ディレクトリの `tmp/` の作業ディレクトリの下にできた後に SIGKILL しても、テストが渡した TMPDIR に `sem-refactor-ts-*` がない（テストは後でバックエンドの群れを止めて片付ける）",
			"同時に動くほかの実行の作業ディレクトリ（状態ディレクトリの `tmp/` にある別の名前のもの）は、ある実行の終わりの後も残る",
		]
	}
}

failures: {
	"F-01": {
		title:    "修正で既存の安全の検査（ハッシュ、ctime/mtime、境界、ロック、O_NOFOLLOW、所有の照合）が弱まらない"
		impact:   "検査が弱まると、変更済みの対象や他人のディレクトリを上書き・削除しうる"
		recovery: "既存のテストを消さず緩めず、すべて通すことを合格の条件にする。最終品質ゲートが差分を確かめる"
	}
	"F-02": {
		title:    "戻しに要る退避が読めない・大きさや中身が違うときは、別の内容を書かずに止まり、退避の場所と残りの作業を示す"
		impact:   "対象の一部が apply の後の内容のまま残る"
		recovery: "`BACKUP_CORRUPT` の `error.details`（`backup_dir`、`corrupt`、`unrestored`）と README・Skill の説明に従い、利用者が Git などで手で戻す"
	}
}

constraints: [
	"CLI の JSON の形、終了コード、誤りのコードの意味を変えない（`details.reason` の値 `size_mismatch` と manifest の `size` の追加は可）",
	"対象のリポジトリを汚さない（AGENTS.md）。テストの対象と状態ディレクトリ（`SEM_REFACTOR_STATE_DIR`）は一時ディレクトリの中に作る",
	"CLI を子プロセスで起動する新しいテストは、iss-00015 の e2e と同じく許可した環境変数だけを渡し、出力に環境変数の値を出さない",
	"公開 OSS の境界（秘密、機械固有の絶対パスを入れない）",
	"`backends/typescript/src/` と `backend.mjs` は変えない（ビルドの一致の検査はそのまま通る）",
]

decisions: [
	"保証レベルは standard のまま（理由は assurance.reason）。タスク担当が 2026-12-05 に決め、統括に知らせる",
	"R-06 は design D-06 の2つの案のうち「作業ディレクトリを状態ディレクトリの tmp の下に作る」を選ぶ（pid とロックの印で生きていないものを片付ける案は、TS 側の変更と他の実行を消す危険が増えるので採らない）。タスク担当、2026-12-05",
	"`--version` の出力は argparse の version の動作（平文の1行、JSON の封筒なし）。epic-00026 design D-06 による",
]
