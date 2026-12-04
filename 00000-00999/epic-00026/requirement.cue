package spec

// 要件（Epic）。型 specdock/v1。書き方は spec-dock/docs/authoring/ のガイドにある。
// 文章の項目には Markdown を書いてよい。型にない項目は、必要に応じて足してよい。

// 型の版。消さない。
schema: "specdock/v1"

// 保証レベル（light、standard、strict、critical）と、その理由。
// 失敗したときの影響と回復の難しさで選ぶ（工数や作業の難しさでは選ばない）。
// 具体化や作業の途中で、上げても下げてもよい。正本はここだけで、ほかの場所に写さない。
assurance: {
	level:  "strict"
	reason: "統合核の apply の安全検証と戻しを直すため。誤ると対象の作業ツリーを壊しうる"
}

// 目的と背景。
purpose: "Phase 1 の各 Issue の報告と最終品質ゲートで残った不具合と弱い点を直し、Initiative #1 を閉じる前に、利用者の環境で安全に使える状態にする。"
background: "iss-00006〜iss-00015 の report.md と FQG の P2/P3、CI で揺れるテストから集めた（2026-12-04 統括）。どれも Phase 1 の受け入れは満たしたうえでの残りで、仕様の変更ではなく、既にある要件を確実に守るための修正である。"

includes: [
	"統合核: diff.patch の見出しの引用、中断の後の一時ディレクトリの片付け、戻しの途中の SIGINT、退避の衝突と読み戻しの検証、一時ファイルの内容の確認、O_NOFOLLOW の回帰テスト、残りの参照の検出の語の境界",
	"Python バックエンド: NUL バイトを含むファイル、UTF-8 BOM の保存",
	"TypeScript バックエンド: `export *` の barrel を通る import の破損の検出、複数行の import の検査、要求ごとの時間制限と `--timeout`",
	"Skill と文書: `install-skill --force` の大文字小文字の別名の検査、README の既存の `~/.claude/skills/semantic-refactoring` の案内",
	"CI で揺れるテストの安定化",
	"修正の後、統括がこの開発環境に CLI と Skill を導入し、両言語の操作を手で確かめる（利用者の指示、2026-12-04）",
]

excludes: [
	"新しい操作や新しい言語",
	"Rope の既知の制限（ソースフォルダーの根、クラスのメンバー）と、move-symbol の TypeScript 5.5 以上の要求（意図した拒否）",
	"漏れた API キーの差し替え（利用者の作業、todo t-hmn8）",
]

requirements: {
	"R-01": {
		title: "差分の見出しが、どのパスでも git apply で読める"
		text:  "制御文字、空白、引用符、非 ASCII を含むパスでも、`diff.patch` の `diff --git`、`---`、`+++`、`rename from/to` の行が Git の引用の規則に従う。"
		acceptance: ["そうしたパスを含む計画の `diff.patch` を、写した作業ツリーで `git apply --check` が受け付ける"]
	}
	"R-02": {
		title: "中断・失敗の後に、対象にも状態ディレクトリにも中途半端なものが残らない"
		text:  "apply の途中の SIGINT（戻しの途中を含む）と書き込みの失敗の後、対象は apply の前の内容に戻り、状態ディレクトリに空の一時ディレクトリが残らない。"
		acceptance: [
			"書き込みの途中と戻しの途中に SIGINT を送るテストで、対象のファイルのハッシュが apply の前と一致し、終了コードと JSON の誤りが仕様どおり",
			"中断の後、状態ディレクトリの計画の下に空の一時ディレクトリが残らない",
		]
	}
	"R-03": {
		title: "退避は衝突せず、戻すときに中身を確かめる"
		text:  "大文字小文字を区別しない状態ディレクトリで、大文字小文字だけ違う対象のパスの退避が互いを上書きしない。戻しで退避を読むとき、記録したハッシュと照らし、違えば戻しを止めて誤りを返す。"
		acceptance: [
			"`A.py` と `a.py` を含む計画（大文字小文字を区別する対象）を、区別しない状態ディレクトリで apply して戻したとき、両方が元の内容に戻る",
			"退避の中身を変えたテストで、戻しが別の内容を書かずに止まる",
		]
	}
	"R-04": {
		title: "書き込みの経路が、シンボリックリンクと内容の食い違いを拒む"
		acceptance: [
			"対象と状態ディレクトリの書き込み・読み込みの経路で、葉のシンボリックリンクを `O_NOFOLLOW` で拒むことを回帰テストが確かめる",
			"一時ファイルを書いた後、改名の前に内容のハッシュを確かめ、違えば書き込まずに止まる",
		]
	}
	"R-05": {
		title: "残りの参照の警告が、名前の一部の一致で誤って出ない"
		text:  "古い名前が識別子として残るときだけ `LEFTOVER_REFERENCE` を出す。新しい名前が古い名前で始まる（例: `foo` → `foo_bar`）だけでは出さない。パスの残りの検出は今の動きを保つ。"
		acceptance: ["`foo` → `foo_bar` の rename で警告が出ず、`foo` が残るときは出るテスト"]
	}
	"R-06": {
		title: "NUL バイトを含む Python のファイルを、どの Python の版でも同じ誤りで拒む"
		acceptance: ["Python 3.11 と 3.14 で、NUL バイトを含むファイルが計画に関わると `UNSUPPORTED_SYNTAX` になり、`ENGINE_ERROR` にならない"]
	}
	"R-07": {
		title: "Python のファイルの UTF-8 BOM を保つ"
		acceptance: ["BOM のあるファイルを move-symbol の前処理と rename が書き換えた後も、BOM が残り、ほかの行は期待どおり"]
	}
	"R-08": {
		title: "TypeScript の move-symbol が、`export *` の barrel を通る import を壊したら、apply の前に知らせる"
		acceptance: ["`export * from` の barrel から移す名前を import しているファイルがある fixture で、プレビューが拒否または警告を返し、黙って壊れたコードの計画を出さない"]
	}
	"R-09": {
		title: "TypeScript のバックエンドの import の検査が、複数行の import を読む"
		acceptance: ["複数行にわたる `import { … } from` を含む fixture で、1行の import と同じ結果になる"]
	}
	"R-10": {
		title: "tsserver への要求ごとの時間制限が `--timeout` に従う"
		acceptance: ["`--timeout` を小さくすると、要求が固定の 100 秒ではなくその時間で打ち切られ、`TIMEOUT` の誤りになる"]
	}
	"R-11": {
		title: "`install-skill --force` が、大文字小文字の別名の入れ子も拒む"
		acceptance: ["大文字小文字を区別しないファイルシステムで、導入先と状態ディレクトリが大文字小文字だけ違う別名で入れ子になるとき、既存の入れ子と同じ `STATE_DIR_INSIDE_TARGET`（終了コード 3）で止まる"]
	}
	"R-12": {
		title: "README が、既に `~/.claude/skills/semantic-refactoring` があるときの手順を案内する"
		acceptance: ["README のリンクの作り方の節に、既存のリンクやディレクトリがあるときの確かめ方と置き換え方がある（e2e の囲みは壊さない）"]
	}
	"R-13": {
		title: "CI のテストが揺れない"
		text:  "`tests/test_backend.py::test_backend_pipe_and_child_lifetime` と、Linux の ctime に頼る TypeScript のテスト（rename と move）の、時刻と競合に頼る部分を直す。安全の検査（ctime/mtime の確認）そのものは弱めない。"
		acceptance: ["該当のテストを Linux と macOS で 30 回ずつ繰り返して、すべて通る"]
	}
	"R-14": {
		title: "修正した CLI と Skill が、この開発環境で動く"
		acceptance: ["統括が main を `uv tool install` で導入し、`install-skill`、`doctor`、Python と TypeScript の rename・move のプレビューと apply を、写した fixture で手で行い、結果と対象の検証（compileall、`tsc --noEmit`）と非汚染を確かめて記録する"]
	}
	"R-15": {
		title: "Python の move-symbol が、元のファイルと移動先の空行を PEP 8 の形に保つ"
		text:  "2026-12-05 の手の確認（R-14）で見つけた。モジュールの docstring の後に import がないとき、docstring の後の2行の空行が消える。最後の定義を移すと、元のファイルの末尾に空行が残る。"
		acceptance: ["docstring だけで import のないファイル、最後の定義の移動、途中の定義の移動の fixture で、元のファイルのトップレベルの定義の間が2行、ファイルの末尾は改行1つで終わり、移動先も同じ形になる"]
	}
	"R-16": {
		title: "TypeScript の move-symbol が作る・書き換えるファイルが、プロジェクトの書式に合う"
		text:  "R-14 で見つけた。新しいファイルの先頭に空行が入り、字下げが元のファイル（空白2つ）ではなく空白4つになる。元のファイルの末尾に空行が残る。"
		acceptance: [
			"空白2つの字下げのプロジェクトで、新しいファイルへの移動の結果が空白2つで、先頭に空行がない",
			"最後の宣言を移したとき、元のファイルの末尾に余分な空行が残らない",
			"tsserver に渡す書式の設定（字下げの幅、タブ）を、元のファイルの字下げか `.editorconfig` から決め、決められなければ今の既定のまま",
		]
	}
	"R-17": {
		title: "`sem-refactor --version` が版を返す"
		acceptance: ["`sem-refactor --version` が終了コード 0 でパッケージの版を出す"]
	}
	"R-18": {
		title: "README と Skill が `BACKUP_CORRUPT`（終了コード 6）の意味と取るべき行動を説明する"
		acceptance: ["README の終了コードの説明と `skills/semantic-refactoring/SKILL.md` の拒否の読み方に `BACKUP_CORRUPT` がある"]
	}
	"R-19": {
		title: "統合核と TypeScript のバックエンドの残りの弱い点を直す"
		text:  "iss-00027 の FQG の P2 と iss-00029 の報告から。"
		acceptance: [
			"置き換えの直前の照合だけを外す退行を検出するテストがある",
			"退避の読み込みが、記録した大きさを超えるファイルを読み切らずに `BACKUP_CORRUPT` で止まる（MemoryError にならない）",
			"作業ディレクトリを作った直後の lstat の失敗で、空のディレクトリが残らない",
			"CLI が SIGKILL で止まった後に TMPDIR に残った `sem-refactor-ts-*` を、次の実行が安全に片付けるか、残らない作り方にする（ほかの実行中のものは消さない）",
		]
	}
	"R-20": {
		title: "R-15〜R-19 の修正の後に、この開発環境で手の確認をやり直す"
		acceptance: ["統括が main を導入し直し、R-14 と同じ手順と、R-15・R-16 の整形を手で確かめて report.md に記録する"]
	}
}

failures: {
	"F-01": {
		title:    "戻しに必要な退避が読めない・中身が違うときは、別の内容を書かずに止まり、退避の場所と残りの作業を示す"
		impact:   "対象の一部が apply の後の内容のまま残る"
		recovery: "誤りの JSON が示す退避の場所と計画から、利用者が手で戻すか、Git で戻す"
	}
	"F-02": {
		title:    "移した名前の import が barrel を通って壊れると判定できないときは、警告を出してプレビューに残す"
		impact:   "apply の後に型の検査が失敗しうる"
		recovery: "Skill の手順どおり、apply の後の `tsc --noEmit` で気づき、Git で戻す"
	}
	"F-03": {
		title:    "修正で既存の安全の検査（ハッシュ、ctime/mtime、境界、ロック）が弱まらない"
		impact:   "検査が弱まると、変更済みの対象を上書きしうる"
		recovery: "既存の回帰テストをすべて通すことを各 Issue の合格の条件にする"
	}
}

constraints: [
	"CLI の JSON の形、終了コード、誤りのコードの意味を変えない（新しい警告のコードの追加は可）",
	"対象のリポジトリを汚さない（AGENTS.md）",
]
