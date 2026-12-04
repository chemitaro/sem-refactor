package spec

// 設計（Issue）。epic-00026 D-04 の方針を具体にする。既存の設計（epic-00002〜epic-00005、iss-00014、iss-00015）を変えない。

current: "main（20faa5c）。`install_skill` は `realpath` と `is_relative_to` だけで入れ子を見る。README の Agent Skill の節は確かめ方を書かない。揺れるテストは、1 秒の時間制限に子の起動を含めること、ctime が直前の `time.time_ns()` に届かないことで落ちうる。"
target:  "入れ子の判定が大文字小文字の別名と存在しない成分を扱い、README が既存のものの確かめ方と退避を案内し、揺れたテストが Linux と macOS で 30 回ずつ通る。"

design: {
	"D-01": {
		title: "`skill_installer` の入れ子の判定"
		text: """
			`install_skill` の入れ子の検査（`force` のとき、`plan_install` の直後）を、小さな関数 `_paths_overlap(a: Path, b: Path) -> bool`（モジュールの中の私的な関数）に替え、`_paths_overlap(state, real_dest) or _paths_overlap(real_dest, state)` なら今と同じ `STATE_DIR_INSIDE_TARGET`（message、hint、details の形も今のまま）を上げる。

			`_paths_overlap(path, root)`（`path` が `root` と同じか、その中か）:
			1. `fsrules.relative_within(path, root)` が `None` でなければ真（今の `is_relative_to` と、存在する接頭辞の `samefile` による別名の解決）。
			2. そうでなければ、`root` の存在する一番深い祖先（自身を含む）`anchor` を求め、`fsrules.is_case_insensitive(anchor)` が真のときだけ、`path` と `root` の成分を `fsrules.fold_name(..., case_insensitive=True)` で比べ、`root` の成分の列が `path` の成分の列の接頭辞なら真。
			3. それ以外は偽。

			両方のパスは呼ぶ前に `os.path.realpath` で絶対にしてある（`resolve_state_dir` と今の `real_dest`）。判定の中で `relative_within` の `samefile` が上げる `OSError` は今どおり偽として扱い、手順2に進む。`is_case_insensitive` が上げる `OSError`（`FileNotFoundError` 以外。権限など）は入れ子かもしれないので、`STATE_DIR_INSIDE_TARGET` と同じ誤りで止める（F-02。details に今の鍵と、判定できなかったことを示す `"reason": "overlap_unknown"` を足してよい。コードと終了コードは変えない）。

			新しい公開の関数、誤りのコード、警告は足さない。`doctor` と `state.check_state_dir` は変えない（`check_state_dir` は既に `relative_within` を使い、対象は存在する）。

			退けた案:
			- 誤りのコードを `SKILL_TARGET_UNSAFE` にする: 既存の契約（iss-00014 F-02）と誤りのコードの意味を変える（decisions）。
			- いつも大文字小文字を畳んで比べる: 区別するファイルシステムで別の場所を誤って拒む。
			- 導入先を先に作って `samefile` で比べる: `--dry-run` と拒否のときに何も書かない契約に反する。
			"""
		satisfies: ["R-01", "F-01", "F-02"]
	}
	"D-02": {
		title: "README の Agent Skill の節"
		text: """
			`## Agent Skill` の節の、e2e:skill の囲みの後（次の `## Quick start` の前）に、短い小節（例 `### If the Claude Code path already exists`）を足す。内容:
			- `ln -sfn` は既にあるディレクトリを置き換えず、その中にリンクを作ること。
			- 確かめ方: `ls -ld ~/.claude/skills/semantic-refactoring`（リンクなら `->` の先が `~/.agents/skills/semantic-refactoring` か。ディレクトリなら中身を見る）。
			- sem-refactor のリンクでなければ、消さずに退避する: `mv ~/.claude/skills/semantic-refactoring ~/.claude/skills/semantic-refactoring.bak-<日付>` の形（既に退避の名前があれば別の名前）。その後に e2e:skill と同じ `ln -sfn` を実行し、`ls -ld` で確かめる。
			囲みは ```sh で、e2e の印（`<!-- e2e:... -->`）を付けない。`extract_blocks` は印の後の最初の sh の囲みだけを取るので、印の付いた囲みの後に置いた囲みは e2e に入らない（D-04 のテストでも確かめる）。既存の本文の「review its contents before replacing it with a link」はこの小節へ導く文に直してよい。README の英語の文体に合わせる。
			"""
		satisfies: ["R-02"]
	}
	"D-03": {
		title: "揺れるテストの待ち方"
		text: """
			本体（`src/`、`backends/`）は変えず、テストの側だけを直す。

			ctime（`test_typescript_backend.py` の rename、`test_typescript_move.py` の move の2ケース）:
			- `tests/typescript_support.py` に、`started = time.time_ns()` の後、内容を変える書き込みと `os.utime` で mtime を戻す操作を、`st_ctime_ns >= started` になるまで（上限 1 秒、間に短い sleep）繰り返す部品を置き（例 `change_keeping_mtime(path, started_ns, data) -> None`）、上限で届かなければ assert で失敗させる。
			- 2つのテストと、同じ形の `test_typescript_symbol.py::test_move_symbol_checks_ctime_after_planning` をこの部品に替える（symbol は今の繰り返しを同じ部品に寄せるだけで、主張は変えない）。各テストの `mtime が元のまま`、`BACKEND_RACE`、details の主張はそのまま残す。
			- 繰り返しの書き込みで内容は何度か変わるが、テストの主張は ctime の判定だけに関わる（2回目の要求が `started_at_ns` なしで成功することも今どおり）。

			`test_backend_pipe_and_child_lifetime`:
			- 実装の最初に、揺れを再現する条件（Linux のコンテナ、CPU の負荷を並べて走らせる、など）で失敗のケースと主張を特定し、記録する（diagnosing-bugs の再現の輪）。
			- 直し方の方針: (a) 偽のバックエンドとその子の起動の時間を、確かめたい時間制限から切り離す（例: 成功のケース・プロトコルの誤りのケースでは時間制限を起動に足りる値にし、時間切れのケースでは `sleep` を時間制限より十分長くする）。(b) 経過時間の上限の主張は、時間制限からの余裕を、起動の揺れを吸収できる幅にする（時間制限そのものが守られていること、つまり時間切れのケースで `sleep` の終わりを待たないことは保つ）。(c) 子の生存・終了の確かめは、決まった sleep ではなく、条件（heartbeat の大きさが止まる、pid が消える）の成立を上限つきで待つ。
			  子の終了の主張が退行を見逃さないように、偽の子（`tests/fake_backend.py` の HEARTBEAT）の自然の寿命（今は 5 秒）を、テストの待ちの上限と上げた時間制限の合計より十分長くする（例 30 秒。テストの `finally` の SIGKILL で必ず止める）。待ちの上限と時間制限は、その寿命より短い値に固定し、関係を定数とコメントで書く。
			- 主張の種類（誤りのコード、details の全部の鍵と値、`state/tmp` の空、子が止まること、時間切れのケースで `sleep` を待たないこと）は消さない。

			繰り返しの確認（R-03）:
			- macOS: 手元で `for i in $(seq 30); do uv run pytest <対象の node id> -q || exit 1; done` の形で 30 回。
			- Linux: OrbStack の docker の Linux のコンテナ（Node 24、pnpm、uv を入れ、作業ツリーを読み取りで写して使う。対象と状態ディレクトリはコンテナの一時ディレクトリ）で同じく 30 回。直す前の再現の記録も同じコンテナで取る。
			- コンテナと子プロセスに渡す環境は、必要な変数（PATH、HOME を一時の場所に、CI のような指示の変数）だけにし、ホストの秘密を渡さず、出力に環境変数の値を出さない。実行の台本はリポジトリに入れず、`.workbench` に置き、コマンドと結果を report.md に写す。
			"""
		satisfies: ["R-03", "F-01"]
	}
	"D-04": {
		title: "テストの置き場所と観測点"
		text: """
			- R-01: `tests/test_skill_installer.py` に、(1) 大文字小文字を区別しない一時ディレクトリ（`is_case_insensitive` で判定し、区別するときは skip）で、`SEM_REFACTOR_STATE_DIR` を導入先の別名の下と、`<target>` の別名に向けたときの `STATE_DIR_INSIDE_TARGET`（衝突あり・再導入・`--dry-run`・初めての導入）と、中身の不変、(2) `_paths_overlap` の判定を、`is_case_insensitive` を偽・真に差し替えて確かめる単体のテスト（どの OS でも動く。偽なら大文字小文字だけ違うパスは重ならず、真なら重なる。存在しない成分を含む）、(3) 区別するファイルシステム（Linux）で大文字小文字だけ違う別の場所の状態ディレクトリで `--force` が成功するテスト（区別しないときは skip）。
			- R-02: `tests/test_docs.py` に、Agent Skill の節の語（`ls -ld ~/.claude/skills/semantic-refactoring`、`mv `、`ln -sfn`）と、`extract_blocks(README)` の `skill` の囲みが今の3行のままであることを足す。既存の `test_docs_have_no_machine_specific_paths` が新しい本文も見る。
			- R-03: 繰り返しの記録（D-03）。既定の `uv run pytest` でも各テストが通る。
			"""
		satisfies: ["R-01", "R-02", "R-03"]
	}
}

compatibility: "CLI の JSON、終了コード、誤りのコードは変わらない。入れ子と判定される範囲が、大文字小文字を区別しないファイルシステムの別名の分だけ広がる（そうした設定は今まで退避を失いうる誤りだった）。"

risks: [
	"大文字小文字の判定を誤ると、区別するファイルシステムで別の場所を拒む: 判定を `is_case_insensitive` の結果に結び付け、両方の向きの単体のテストを置く",
	"テストの直しが主張を緩める: 主張の種類を保つことをレビューの観点に入れ、差分で確かめる",
	"Linux のコンテナ（aarch64、OrbStack）は CI の ubuntu（x86_64）と同じではない: ctime の粗い時計は Linux の核の性質で共通。最後に PR の CI の6つのジョブの合格も確かめる",
]
