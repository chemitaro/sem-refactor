package spec

// 要件（Epic）。型 specdock/v1。親は init-00001。

// 型の版。消さない。
schema: "specdock/v1"

assurance: {
	level:  "standard"
	reason: "move-file の書き換えの結果、受け付ける範囲と文書を直す。誤りは preview の差分と警告で見え、apply の前に止められ、Git で戻せる。apply の安全の経路は変えない。子の Issue ごとにレベルを決める"
}

purpose: "実プロジェクト（taikyohiyou_project の iss-02505 PR-B、Python の move-file 560 ファイル）での初めての使用で見つかった問題を解き、同じ規模の移動を手の直しなしで進められるようにする。"

background: """
	- 使用の記録（利用者が共有、2026-12-07）: preview 49・apply 47・560 ファイル、apply の失敗とロールバックは 0。問題は5件（状態ディレクトリの書き込み権限、副作用のある行より前への import の移動、空の `__init__.py` の改行1バイトの削除、親から配下への直接の移動の不可、正規表現の文字列パスの見落とし）と、移動の後の Ruff I001 の 94 件。
	- 作業担当の記録（S-15）では、namespace パッケージ（`__init__.py` の無いフォルダー）を移すために一時の `__init__.py` を9件作って後で消していた。
	- タスク担当の分析（2026-12-07）: import の移動と改行の削除は、どちらも Rope 1.16.0 の `ModuleImports.get_changed_source()` の `pull_imports_to_top=True`（既定）の経路が原因で、最小の構成で再現し、`pull_imports_to_top=False` で両方が直ることを確かめた。
	"""

includes: [
	"Python の move-file が、import をその場で書き換え、ほかの行の前後へ動かさないこと",
	"Python の move-file が、書き換えの要らないファイルの中身（空の `__init__.py` の改行を含む）を変えないこと",
	"残りの参照の検出が、正規表現でエスケープしたドットの形（`\\.`、`[.]`）も見つけること",
	"Skill と README の文書（サンドボックスでの状態ディレクトリ、移動の後の整形、文字列のパスの点検、ライブラリ（Rope）の問題の記録）",
	"パッケージを、自分の下に新しく作るパッケージへ1回の操作で移すこと",
	"namespace パッケージ（`__init__.py` の無いフォルダー）を移すこと",
]

excludes: [
	"移動の後の import の並べ替えや整形を sem-refactor が行うこと（対象の道具を実行しない方針。init-00001 の対象の非汚染）",
	"文字列や実行時に組み立てるパスの書き換え（静的解析の範囲外。検出と文書で扱う）",
	"Rope そのものの修正や上流への報告（文書に記録するだけ）",
	"TypeScript のバックエンドの変更",
]

requirements: {
	"R-01": {
		title: "Python の move-file が import の行の位置と順を保つ"
		text:  "移動に伴って書き換える import は、元の行の位置で書き換え、`sys.path` の操作や環境変数の設定などのほかの文の前後へ動かさない。"
		acceptance: ["副作用のある文の後に置いた import を持つファイルで、preview の差分がその import の行のモジュールのパスだけを変える"]
	}
	"R-02": {
		title: "Python の move-file が、書き換えの要らないファイルの中身を変えない"
		text:  "移すパッケージの中の空の `__init__.py`（改行だけのものを含む）など、参照の書き換えが要らないファイルは、移すだけで中身のバイトを変えない。"
		acceptance: ["改行だけの `__init__.py` を持つパッケージの移動で、移した `__init__.py` のバイトが元と同じ"]
	}
	"R-03": {
		title: "残りの参照の検出が、正規表現でエスケープしたドットの形も見つける"
		text:  "移動の前のドットの区切りの名前（例 `pkg.old`）が、`pkg\\.old` や `pkg[.]old` の形で残っていれば `LEFTOVER_REFERENCE` の警告を出す。"
		acceptance: ["`pkg[.]old` と `pkg\\.old` を含むファイルがあると、preview の警告に `LEFTOVER_REFERENCE` が出る"]
	}
	"R-04": {
		title: "文書が、実使用で詰まった点の対処とライブラリの問題を説明する"
		text:  "Skill と README が、`STATE_DIR_UNWRITABLE`（サンドボックス）の対処、移動の後に対象の整形の道具を変更したファイルに限ってかけること、文字列のパスを点検する形（`/`、`.`、`\\.`、`[.]`、タプル、`Path` の組み立て）と、走査するテストの空振りの確かめ、Rope の既知の問題を説明する。"
		acceptance: ["README と SKILL.md に、上の各項目の記述がある"]
	}
	"R-05": {
		title: "パッケージを、自分の下に新しく作るパッケージへ1回の操作で移せる"
		text:  "`pkg/a` を `pkg/a/b` へ移す（`a` の中身を新しい `a/b` に入れ、`a` は `b` を持つパッケージとして残る）操作を、1回の preview と apply で行える。"
		acceptance: ["`pkg/a` から `pkg/a/b` への move-file が成功し、参照が `pkg.a.b` に書き換わる"]
	}
	"R-06": {
		title: "namespace パッケージを移せる"
		text:  "`__init__.py` の無いフォルダー（namespace パッケージ）を move-file で移せ、対象に一時の `__init__.py` を残さない。"
		acceptance: ["namespace パッケージの移動で、参照が書き換わり、`__init__.py` が新しくできない"]
	}
}

failures: {
	"F-01": {
		title: "修正で既存の安全の検査（ハッシュ、境界、ロック、import の検査）が弱まらない"
	}
}

constraints: [
	"対象のリポジトリを汚さない（AGENTS.md）",
	"CLI の JSON の形、終了コード、誤りのコードの意味を変えない",
	"公開 OSS の境界（秘密、機械固有の絶対パス、非公開のリポジトリの名前を入れない。記録の文書は taikyohiyou の名前を出さず『実プロジェクトでの使用』と書く）",
]

decisions: [
	"問題を2つの Issue に分ける。iss-00042 は Rope の設定・残りの参照の検出・文書、iss-00043 は受け付ける範囲を広げる新しい機能。利用者の指示『実際にこのツールの修正作業を行ってください』（2026-12-07）とタスク担当の分析の提案による",
	"状態ディレクトリの書き込み権限（問題1）は環境の制約で、ツールは既に `SEM_REFACTOR_STATE_DIR` を案内している。文書だけを直す（タスク担当、2026-12-07）",
]
