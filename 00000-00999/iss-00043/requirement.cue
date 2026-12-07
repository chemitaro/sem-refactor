package spec

// 要件（Issue）。型 specdock/v1。親は epic-00041（plan.cue の slices."iss-00043"、design.cue の D-04）。

// 型の版。消さない。
schema: "specdock/v1"

assurance: {
	level:  "standard"
	reason: "誤りの応答のヒントとメッセージの文と文書だけを変える。誤りのコード、終了コード、`details` の項目、受け付ける範囲は変えず、止まるときは今と同じく何も書かない。誤りは文の読み違いに留まり、Git で戻せる"
}

purpose: "Python の move-file がパッケージの構成（namespace パッケージ、`__init__.py` の無いフォルダー、自分の配下への移動など）で止まるとき、理由ごとに、何が足りないかと次に取る操作を CLI のヒントとメッセージと Skill で示し、エージェントが迷わずに作業を続けられるようにする。"

background: """
	- 実プロジェクトでの使用（epic-00041 の background）で、作業担当は namespace パッケージを移すために一時の `__init__.py` を9件作り、自分の配下への移動（`colocated` → `colocated/aggregates`）を2段で行った。どちらも作業担当が自分で考えて回避した。
	- 今の CLI（main fedbc86）は、どの理由でもヒントが `Check the command arguments against the target code.`（`backend.py` の `HINTS` はコードごとの1文で、`details.reason` を見ない）。メッセージは `Expected a package`、`Expected a package with a regular __init__.py`、`Destination is inside the source package` のように、何が足りないかと何をすればよいかを言わない。
	- Skill の誤りの表は `UNSUPPORTED_TARGET` を「The engine cannot do this; refactor by hand and verify.」と案内し、`__init__.py` を足して sem-refactor をもう一度使う道を示さない。
	- 利用者の判断（2026-12-07）: namespace パッケージや自分の配下への移動のために sem-refactor が `__init__.py` を自動で作ることはしない（思わぬ副作用を招きうる）。今の仕様どおり止め、適切なエラーの案内で、使う側のエージェントが `__init__.py` を作るか、2段で移す。
	- 2段の移動（`pkg/a` → `pkg/b` → `pkg/a/b`）では、2段目で新しい中間のディレクトリ `pkg/a` に空の `__init__.py` を作る（今もある動き。`movefile.MoveTarget.new_directories`）。
	"""

includes: [
	"統合核で、バックエンドの誤りの `details.reason` に応じた理由ごとのヒント（`error.hint`）",
	"Python の move-file の検査（`movefile.py`）のメッセージの文を、何が足りないかが分かる文にすること",
	"Skill の「Reading errors」と README の Troubleshooting と `docs/reference.md` の、理由ごとの対処",
]

excludes: [
	"`__init__.py` の自動の作成、namespace パッケージや自分の配下への移動の自動化（利用者の判断、2026-12-07）",
	"誤りのコード、終了コード、`details` の項目と値（`reason` を含む）の変更",
	"受け付ける範囲（どの入力で止まるか）の変更",
	"TypeScript のバックエンドの誤りの文（理由ごとのヒントの仕組みは言語によらないが、表に載せるのは Python の理由だけ）",
]

requirements: {
	"R-01": {
		title: "理由ごとのヒント"
		text:  "move-file の操作でバックエンドが返す誤りの `details.reason` が design D-01 の move-file の表にあるとき、CLI の `error.hint` はその理由のヒントになる。表に無い理由、`reason` の無い誤り、ほかの操作（move-symbol、rename-symbol）の誤りは、今と同じコードごとのヒントになる。ヒントは、何が足りないかと、次に取る操作（`__init__.py` を足すかを確かめてから preview し直す、2段で移す、`--source-root` を渡す、など）を述べ、sem-refactor が `__init__.py` を自動で作らないことを、namespace パッケージと `__init__.py` の無いフォルダーの理由で述べる。"
		acceptance: [
			"D-01 の表のすべての理由で、偽のバックエンドの誤りの応答から作った CLI の誤りの `hint` が表の文と一致し、`code`、終了コード、`details` は応答のまま",
			"表に無い理由、`reason` の無い誤り、move-symbol と rename-symbol の操作の誤り（表にある理由の名前でも）では、`hint` が今のコードごとのヒントと一致する",
		]
	}
	"R-02": {
		title: "実使用で止まった3つの場合で、案内が具体的である"
		text:  "実際の Python のバックエンドで、namespace パッケージの移動、`__init__.py` の無い既存のフォルダーへの移動、自分の配下への移動の3つが、今と同じコードと理由で止まり、何も書かず、メッセージが足りないものを名指し、ヒントが次の操作を示す。"
		acceptance: [
			"namespace パッケージ `pkg/ns` の移動: `UNSUPPORTED_TARGET`、`details.reason` が `namespace_package`、`details.path` が `pkg/ns`、メッセージに `__init__.py` を含み、ヒントが `__init__.py` を足すことと namespace パッケージが意図的でないかを確かめることを述べる",
			"`__init__.py` の無い既存のフォルダー `pkg/plain` へのモジュールの移動: `UNSUPPORTED_TARGET`、`destination_not_in_package`、`details.path` が `pkg/plain`、メッセージに `__init__.py` を含み、ヒントが `__init__.py` を足すことを述べる",
			"`pkg/a` から `pkg/a/b` への移動: `INVALID_REQUEST`、`destination_inside_source`、ヒントが2段の移動（空いている兄弟のパスへ移してから最終の場所へ移す）を述べる",
			"3つとも、対象のファイルと状態ディレクトリの計画が増えない（何も書かない）",
		]
	}
	"R-03": {
		title: "ヒントの2段の移動が、実際に成り立つ"
		text:  "`destination_inside_source` のヒントの手順（`pkg/a` → `pkg/b`、次に `pkg/b` → `pkg/a/b`）を sem-refactor の2回の move-file で行うと、1回目の後に `pkg/a` が残っていなければ、2回目で `pkg/a/__init__.py` が作られ、参照が `pkg.a.b` に書き換わる。`pkg/a` が残る場合（読まれないファイルが残るとき）は、ヒントが `__init__.py` を足すか残りを消すことを述べる。"
		acceptance: [
			"`pkg/a`（`__init__.py` と `x.py`）と `from pkg.a.x import W` を持つ対象で、2回の preview と apply の後、`pkg/a/__init__.py` が空のファイルとしてあり、`pkg/a/b/x.py` があり、参照が `from pkg.a.b.x import W` になる",
		]
	}
	"R-04": {
		title: "Skill と文書が理由ごとの対処を示す"
		text:  "Skill の「Reading errors」は、`UNSUPPORTED_TARGET` と `INVALID_REQUEST` で `error.hint` と `details.reason` を読むことを案内し、パッケージの構成の理由（`namespace_package`、`destination_not_in_package`、`source_not_in_package`、`destination_inside_source`）の対処を書く。namespace パッケージは意図的な場合がある（pytest の import の設定、配布の都合）ので `__init__.py` を足す前に確かめること、移すためだけに足した `__init__.py` は移した後に消すかを決めることを書く。README の Troubleshooting と `docs/reference.md` は理由ごとのヒントがあることと理由の一覧を書く。"
		acceptance: [
			"SKILL.md の Reading errors の節に4つの理由と `error.hint` と `details.reason` があり、`UNSUPPORTED_TARGET` と `DESTINATION_EXISTS` の行が hint を読むことを案内し、`UNSUPPORTED_TARGET` の行が「refactor by hand」だけを案内しない",
			"`docs/reference.md` に D-01 の表の理由の一覧があり、`tests/test_docs.py` がそれと D-01 の表（実装の表）の一致を確かめる",
		]
	}
}

failures: {
	"F-01": {
		title: "止まる場合と止まらない場合、誤りのコード、終了コード、`details` が変わらない"
	}
}

constraints: [
	"CLI の JSON の形、終了コード、誤りのコード、`details` の項目と値を変えない（`message` と `hint` の文だけを変える）",
	"対象のリポジトリを汚さない（AGENTS.md）。テストの対象と状態ディレクトリは一時ディレクトリの中に作る",
	"公開 OSS の境界（秘密、機械固有の絶対パス、非公開のプロジェクトの名前を入れない）",
	"既存のテストを消さず緩めない",
]

decisions: [
	"`__init__.py` を自動で作らず、エラーの案内で扱う。利用者の言葉（2026-12-07）『ファイルの自動生成ではなくて、適切なエラーメッセージを提供し、迷わずに作業できることが重要』『このリファクタリングのツールの仕様に合わせてエラーを発生させる。この適切なエラーメッセージ、エージェントが迷わないような案内を出すようにしてください』",
	"自分の配下への移動も同じ考え方で、2段の移動を案内する（利用者、2026-12-07『うん。OKです。』）",
	"ヒントの仕組みは統合核に置き、表は操作と理由の名前をキーにし、今は move-file だけに適用する（spec-review round 1 の P1。同じ理由の名前を他の操作も返すため）（バックエンドの応答の形を変えないため）。タスク担当、2026-12-07",
	"保証レベルは standard（理由は assurance.reason）。タスク担当、2026-12-07",
]
