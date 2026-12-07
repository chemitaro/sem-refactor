package spec

// 設計（Issue）。親の epic-00041 design D-04 を具体化する。CLI の封筒、終了コード、誤りのコード、details は変えない。

goals: [
	"パッケージの構成で止まったとき、エージェントが CLI の誤りだけで次の操作を選べる",
	"Skill の案内が、手での書き換えより先に、足りない `__init__.py` の確認や2段の移動へ導く",
]

current: """
	- `backend.py` の `HINTS` はコードごとの文で、`_decode_response`（バックエンドの応答の誤りを `SemRefactorError` にする所、`raise SemRefactorError(code, message, hint=HINTS[code], details=details)`）は `details.reason` を見ない。`UNSUPPORTED_TARGET` と `INVALID_REQUEST` のヒントは `_ARGUMENT_HINT`（`Check the command arguments against the target code.`）。
	- `backends/python/movefile.py` の `_unsupported(path, reason, message)` と `BackendError` が理由とメッセージを返す。メッセージは `Expected a package`（`destination_not_in_package`、`source_not_in_package`）、`Expected a package with a regular __init__.py`（`namespace_package`）、`Destination is inside the source package`（`destination_inside_source`）など。
	- 2段の移動（`pkg/a` → `pkg/b` → `pkg/a/b`）は今のコードで成り立ち、2回目で `pkg/a/__init__.py` が空のファイルとして作られる（タスク担当が 2026-12-07 に fedbc86 の CLI で実測）。
	"""

target: """
	- `backend.py` に理由ごとのヒントの表 `REASON_HINTS` を置き、バックエンドの誤りの `details.reason` が表にあればその文を `hint` にする。
	- movefile.py のパッケージの構成のメッセージは、何が足りないかを言う。
	- Skill・README・reference が理由ごとの対処を書く。
	"""

design: {
	"D-01": {
		title: "理由ごとのヒントの表（`backend.py`）"
		text: """
			- `REASON_HINTS: dict[str, dict[str, str]]`（操作 → 理由 → 文）を `HINTS` の隣に足し、今は `"move-file"` だけを持つ（同じ理由の名前を move-symbol と rename-symbol も返すが、文は move-file の操作を前提にするため。spec-review round 1 の P1）。`_decode_response` は、その `operation` の表があり、`details.get("reason")` が文字列でその表にあればその文を、なければ今の `HINTS[code]` を `hint` にする。誤りのコードの検査（`code not in HINTS` で invalid response）、`code`、`message`、`details` は変えない。`failure_hint` と doctor の経路は変えない。
			- move-file の表（キーは理由。文は英語の1文〜3文。実装はこの文をそのまま使い、表の順に並べる）:
			  - `namespace_package`: "The source directory has no __init__.py, so it is a namespace package, which file moves do not support. sem-refactor does not create __init__.py for you: if the project should treat this directory as a regular package, add an empty __init__.py to it and preview again; if it is a namespace package on purpose, move it by hand."
			  - `destination_not_in_package`: "An existing directory on the destination path (details.path) has no __init__.py, or the destination is the top level of a source folder. sem-refactor does not create __init__.py in an existing directory: if details.path is a package directory that should be a regular package, add an empty __init__.py to it and preview again. If details.path is a source folder, do not add __init__.py there; choose a destination inside a package."
			  - `source_not_in_package`: "A directory between the source folder and the source (details.path) has no __init__.py. sem-refactor does not create it for you: if that directory should be a regular package, add an empty __init__.py to it and preview again."
			  - `source_folder_is_package`: "The source folder (details.path) itself contains __init__.py. Pass the directory above the top-level package with --source-root and preview again."
			  - `destination_inside_source`: "A package cannot move into itself. Move it in two steps: first to a free sibling path (for example pkg/a to pkg/b), then to the final destination (pkg/b to pkg/a/b). The second move creates the missing pkg/a/__init__.py. Preview and apply each step. The second move creates pkg/a/__init__.py only when pkg/a no longer exists; if pkg/a remains (for example with files sem-refactor does not read, such as __pycache__), add an empty __init__.py to it before the second move or remove the leftover files."
			  - `intermediate_exists`: "This move changes both the directory and the name, and both one-step intermediate paths already exist. Move in two steps through a free path: rename first, then move the directory, or the reverse."
			  - `outside_source_folders`: "The path is outside the Python source folders. Pass --source-root for the directory that contains the top-level package (repeat it for several) and preview again."
			  - `source_folder`: "A source folder itself cannot move. Move the packages or modules inside it."
			  - `init_module`: "Move the package directory instead of its __init__.py, and do not use __init__.py as a destination file name."
			  - `not_a_module`: "Pass a .py module or a package directory that contains __init__.py."
			  - `not_a_module_path`: "The destination must be a .py path for a module or a directory path for a package, and each part must be a Python identifier that is not a keyword."
			  - `not_in_listing`: "The source is excluded from the files sem-refactor reads (for example by .gitignore). Move it by hand, or stop excluding it and preview again."
			  - `import_not_rewritten`: "The engine left an import that still points at the old module (details.path, details.line), for example inside a function. Change that import to a module-level absolute import and preview again, or make the move by hand."
			  - `relative_import_not_rewritten`: "The engine left a relative import that would resolve differently after the move (details.path, details.line). Change it to an absolute import and preview again, or make the move by hand."
			- テスト（`tests/test_backend.py`）: 偽のバックエンド（`tests/fake_backend.py` は script の `response` をそのまま返す）で、move-file の操作として、表の各理由について実際のコード（`destination_inside_source`・`not_a_module_path` は `INVALID_REQUEST`、`intermediate_exists` は `DESTINATION_EXISTS`、ほかは `UNSUPPORTED_TARGET`）の応答を返し、`SemRefactorError` の `hint` が表の文と一致し、`code`、`message`、`details` が応答のままであることを parametrize で確かめる。表に無い理由（例 `unknown_reason`）と `reason` の無い誤りでは `hint` が `HINTS[code]` のままであることを確かめる。`reason` が文字列でない（例 数値）ときも `HINTS[code]` のまま。move-symbol と rename-symbol の操作で表の理由（例 `init_module`、`not_in_listing`）を返したときも `HINTS[code]` のまま。
			"""
		satisfies: ["R-01", "F-01"]
	}
	"D-02": {
		title: "メッセージの文（`backends/python/movefile.py`）"
		text: """
			- 理由と `details` は変えず、メッセージの文だけを変える:
			  - `namespace_package`: "Source directory has no __init__.py (namespace package)"
			  - `destination_not_in_package`: "Destination directory has no __init__.py or is the top level of a source folder"
			  - `source_not_in_package`: "Source parent directory has no __init__.py"
			  - `destination_inside_source`: "Cannot move a package into itself"
			- ほかのメッセージは変えない。movesymbol.py と operations.py が同じ理由を返す所のメッセージは変えない（move-symbol はソースフォルダーのトップレベルを拒否しないなど意味が違うため）。
			- テスト（`tests/test_python_move_file.py`、実際の Python のバックエンドを CLI の `preview` の関数か CLI の main で通す。既存の CLI のテストの書き方に合わせる）: R-02 の3つの場合で、`code`、`details.reason`、`details.path`（destination_inside_source は path なし）、メッセージに `__init__.py` を含むこと（3つ目は `into itself`）、`hint` が D-01 の表の文であること、対象のファイルの内容と一覧が変わらず、状態ディレクトリの `plans/` に計画が増えないことを確かめる。
			- テスト（同じファイル）: R-03 の2段の移動を CLI の preview と apply で2回行い、`pkg/a/__init__.py` が空、`pkg/a/b/x.py` がある、`main.py` が `from pkg.a.b.x import W` になることを確かめる。
			"""
		satisfies: ["R-02", "R-03", "F-01"]
	}
	"D-03": {
		title: "文書（SKILL.md、README、docs/reference.md）"
		text: """
			- SKILL.md の「Reading errors」の表の `UNSUPPORTED_SYNTAX`, `UNSUPPORTED_TARGET` の行を分け、`UNSUPPORTED_TARGET` は「Read `error.hint` and `details.reason`; the hint names the next step. Refactor by hand only when the hint says so.」の趣旨にする。`INVALID_REQUEST` と `DESTINATION_EXISTS` も hint と reason を読むことを書く（`DESTINATION_EXISTS` の `intermediate_exists` は2段の移動を案内する）（既存の `INVALID_ARGUMENT, PLAN_NOT_FOUND` の行は変えない）。
			- 表の後に「Package layout refusals」の小節を足し、4つの理由（`namespace_package`、`destination_not_in_package`、`source_not_in_package`、`destination_inside_source`）の対処を書く: sem-refactor は `__init__.py` を作らない。namespace パッケージは意図的な場合がある（pytest の import の設定、配布の都合）ので、足す前に確かめ、迷えば利用者に問う。移すためだけに足した `__init__.py` は、移した後に残すか消すかを決め、消すなら diff を確かめる。自分の配下への移動は2段（兄弟の空いたパス → 最終の場所）。
			- 小節の見出しは `### Package layout refusals`（`## Reading errors` の中）。既存のテスト `test_skill_documents_the_verified_workflow` の、バッククォートで囲む大文字の語は誤りのコードだけという規則を守る。
			- README の Troubleshooting の表の `UNSUPPORTED_TARGET` の行を「`error.hint` と `details.reason` を読む。パッケージの構成の理由では hint の手順（`__init__.py` を足すかを確かめる、2段で移す）に従う」の趣旨にする。Known limitations の Python の節の「Moving a namespace package ... is unsupported」の文に、sem-refactor は `__init__.py` を作らず、止まって理由ごとのヒントを返すことを足す。
			- `docs/reference.md` の誤りの節に「Error hints by reason」の表（move-file の D-01 の表の理由と、短い説明）を足し、move-file の誤りで理由が表にあれば `hint` が理由ごとの文になること、ほかの操作ではコードごとのヒントであることを書く。
			- テスト（`tests/test_docs.py`）: `docs/reference.md` の表の理由の集合が `backend.REASON_HINTS["move-file"]` のキーの集合と一致する。SKILL.md の Reading errors の節に4つの理由と `error.hint` と `details.reason` があり、`UNSUPPORTED_TARGET` の行に `refactor by hand` だけの案内が無い（行に `error.hint` がある）。README の e2e と機械固有のパスの検査が通る。
			"""
		satisfies: ["R-04"]
	}
}

compatibility: "誤りのコード、終了コード、`details` は変えない。`message` と `hint` は人とエージェント向けの文で、機械が照合する契約ではない（docs/reference.md の封筒の説明）。"

risks: [
	"ヒントの文が実際の動きとずれる: R-02・R-03 のテストが実際のバックエンドで3つの場合と2段の移動を確かめ、docs と表の一致をテストする",
	"同じ言語の別の操作が同じ理由の名前を返す: 表を操作ごとにし、move-file だけに適用する（D-01）。T-01 が move-symbol と rename-symbol で表の文が出ないことを確かめる",
	"`details.reason` の名前が言語の間で重なると、別の言語の誤りに Python 向けの文が出る: 今の TypeScript のバックエンドの理由の名前を実装担当が grep で確かめ、重なれば止まってタスク担当に問う",
]
