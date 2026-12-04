package spec

// 設計（Epic）。Phase 1 の残りの修正。既存の設計（epic-00002〜epic-00005）を変えず、その保証を確実にする。

current: "Phase 1 は main（20faa5c）で完了し、CI は緑。各 Issue の報告と FQG の P2/P3、揺れるテストに、R-01〜R-13 の残りがある。"
target:  "残りを直し、この開発環境で導入と手の確認を済ませた状態で、Initiative #1 を閉じる判断を利用者に渡す。"

design: {
	"D-01": {
		title: "統合核の補強（iss-00027）"
		text: """
			- 差分（`preview.render_diff`）: パスを Git の `quote_path` の規則（`core.quotePath` の既定）で引用する小さな関数を通す。
			- 中断（`apply.py`、`fileops.py`）: 戻しの区間も SIGINT を止めた区間に入れ、一時ディレクトリは `finally` で消す。失敗の後に計画の下の空の一時ディレクトリを残さない。
			- 退避（`apply._backup`）: 退避のファイル名を、対象のパスそのままではなく、パスの番号（manifest の順）にして、大文字小文字の衝突を避ける。manifest に sha256 を記録し、`read_backup` で照らす。違えば戻しを止めて `BACKUP_CORRUPT`（新しい誤り、終了コードは戻しの失敗と同じ）を返す（F-01）。
			- 一時ファイル: 書いた後に読み戻してハッシュを照らしてから改名する。
			- `O_NOFOLLOW`: 葉のリンクの拒否を回帰テストで固定する。
			- 残りの参照（`leftover.py`）: 名前のパターンは識別子の境界（前後が `[A-Za-z0-9_$]` でない）で照らす。パスのパターンは今の部分一致のまま。
			"""
		satisfies: ["R-01", "R-02", "R-03", "R-04", "R-05", "F-01", "F-03"]
	}
	"D-02": {
		title: "Python のテキスト（iss-00028）"
		text:  "読み込みの入口で NUL バイトを見つけたら、Rope に渡す前に `UNSUPPORTED_SYNTAX` にする。BOM は読み込みで外して覚え、ChangePlan の新しい内容に付け直す（前処理と Rope の両方の経路）。"
		satisfies: ["R-06", "R-07", "F-03"]
	}
	"D-03": {
		title: "TypeScript の検査（iss-00029）"
		text: """
			- barrel: move-symbol の後の検査で、移す名前を `export *` で再び出している barrel を探し、その barrel 経由の import が移動の後に解決できるかを tsserver の診断（移動の後の影の木での `semanticDiagnosticsSync`）で確かめる。壊れれば `MOVE_BREAKS_BARREL` で拒む。確かめられなければ警告（F-02）。
			- 複数行の import: `backend.mjs` の正規表現の検査を、TypeScript の走査器（`ts.createSourceFile` の import 宣言）に替える。
			- 時間制限: 要求ごとの時間を、CLI の `--timeout` の残り時間から決める（固定の 100 秒をやめる）。
			"""
		satisfies: ["R-08", "R-09", "R-10", "F-02", "F-03"]
	}
	"D-04": {
		title: "Skill・文書・テスト（iss-00030）"
		text: """
			- `install-skill --force`: 入れ子の検査を、`os.path.samefile` と、大文字小文字を区別しない比較（ファイルシステムの判定は既存の `is_case_insensitive`）で行う。
			- README: リンクの節に、既存のものを `ls -l` で確かめ、sem-refactor のものでなければ退避してからリンクを作る手順を足す。e2e の囲みは変えない。
			- 揺れるテスト: 時刻に頼る待ちを、条件の成立の待ち（上限つき）と、ctime の変化を確実に起こす操作（内容の書き換えとファイルシステムの時刻の粒度を超える待ち）に替える。安全の検査は変えない。
			- R-14: 全 Issue のマージの後に、統括が行い、この Epic の report.md に記録する。
			"""
		satisfies: ["R-11", "R-12", "R-13", "R-14"]
	}
	"D-05": {
		title: "移動の後の空行の整形（iss-00035、iss-00036）"
		text:  "Python は、前処理と Rope の結果に、変更したトップレベルの範囲の周りの空行だけを PEP 8 の形（定義の間は2行、末尾は改行1つ）に整える後処理を足す。変更していない部分の空行は変えない。あわせて、移動先のモジュールの docstring（と `from __future__` の import）より前に入った移動の範囲を、その後ろへ移す（docstring がモジュールの docstring でなくなる不具合。iss-00035 の再現で見つけた。2026-12-05 統括の判断）。TypeScript は、`configure` の `formatOptions` に元のファイルから推した字下げ（または `.editorconfig`）を渡し、新しいファイルの先頭の空行と元のファイルの末尾の余分な空行を落とす。どちらも ChangePlan を作るバックエンドの中で行い、統合核は変えない。"
		satisfies: ["R-15", "R-16"]
	}
	"D-06": {
		title: "残りの補強と文書（iss-00037）"
		text:  "`--version` は argparse の `version` の動作で `importlib.metadata` の版を出す。退避の読み込みは manifest の大きさを上限に読む。TMPDIR の作業ディレクトリは、作ったプロセスの pid とロックの印を持たせ、生きていない pid のものだけを次の実行が片付ける（または作業ディレクトリを状態ディレクトリの tmp の下に作る）。README と SKILL.md に BACKUP_CORRUPT を足す。"
		satisfies: ["R-17", "R-18", "R-19"]
	}
	"D-07": {
		title: "手の確認のやり直し"
		text:  "R-14 と同じ。統括が iss-00035〜iss-00037 のマージの後に行う。"
		satisfies: ["R-20"]
	}
}

compatibility: "JSON の形と終了コードは保つ。新しい誤りのコード `BACKUP_CORRUPT`、`MOVE_BREAKS_BARREL` を足し、docs の表に載せる。退避の置き方の変更は、新しい apply から使う（古い計画の退避を読む必要はない。apply は1回の要求の中で退避と戻しを済ませる）。"

risks: [
	"退避の形の変更が戻しを壊す: 既存の戻しのテストと新しいテストをすべて通す",
	"barrel の検査が遅い: 影の木の診断は移動に関わるファイルだけに絞る",
]
