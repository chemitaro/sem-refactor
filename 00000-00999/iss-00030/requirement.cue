package spec

// 要件（Issue）。epic-00026 の plan.cue の slices."iss-00030" から、epic の R-11、R-12、R-13 を任された（R-14 は統括が行い、この Issue の受け入れに含めない）。
// 番号の対応: この Issue の R-01 = epic R-11、R-02 = epic R-12、R-03 = epic R-13。F-01 = epic F-03 のこの Issue の分。

schema: "specdock/v1"

assurance: {
	level:  "standard"
	reason: "利用者の .agents/skills への書き込みは退避と再導入で戻せる"
}

purpose: "Phase 1 の最終品質ゲートで残った `install-skill --force` の入れ子の検査の穴と、README の既存の Claude Code の Skill の扱いの説明の不足を直し、CI で揺れたテストを、安全の検査を弱めずに安定させる。"

background: """
	- iss-00014 の FQG-001（P3）: `install-skill --force` は、状態ディレクトリと導入先（`<target>/semantic-refactoring`）の入れ子を `os.path.realpath` と `Path.is_relative_to` で確かめる（`skill_installer.install_skill`）。
	  macOS の APFS のような大文字小文字を区別しないファイルシステムでは、`realpath` は利用者の書いた大文字小文字の別名を保つ（存在しない成分はそのまま）ので、`SEM_REFACTOR_STATE_DIR=<Target>/Semantic-Refactoring/state` のような別名の入れ子を見逃し、退避が入れ替えで消えうる。
	- iss-00015 の FQG-001（P3）: README の Agent Skill の節の e2e の囲みは `ln -sfn ~/.agents/skills/semantic-refactoring ~/.claude/skills/semantic-refactoring` で、`~/.claude/skills/semantic-refactoring` が既にディレクトリのときは、それを置き換えず、その中にリンクを作る。本文は「中身を確かめてから置き換える」とだけ書き、確かめ方と置き換え方がない。
	- CI で揺れたテスト: `tests/test_backend.py::test_backend_pipe_and_child_lifetime`（iss-00010 の報告: 時間制限 1 秒の中に偽のバックエンドとその子の起動が入り、負荷で成功のケースが `BACKEND_TIMEOUT` になり、時間の上限の検査も揺れる）と、ctime に頼る TypeScript のテスト（`tests/test_typescript_backend.py::test_rename_race_checks_ctime_even_when_mtime_was_restored`、`tests/test_typescript_move.py::test_move_detects_changed_ctime_even_when_mtime_was_restored`）。
	  後者は、Linux の ctime が粗い時計で刻まれ、直前の `time.time_ns()` より前になりうるため、バックエンドの正しい判定（ctime が `started_at_ns` 以降なら `BACKEND_RACE`）が成り立たない（iss-00013 の報告。同じ型の `tests/test_typescript_symbol.py::test_move_symbol_checks_ctime_after_planning` は 05f40ab で、ctime が開始の時刻に届くまで書き換えを繰り返す形に直してある）。
	"""

includes: [
	"`src/sem_refactor/skill_installer.py` の `--force` の入れ子の検査",
	"README.md の Agent Skill の節の、既存の `~/.claude/skills/semantic-refactoring` の確かめ方と置き換え方（e2e の印の付いた囲みの中身は変えない）",
	"揺れるテスト3つのテストの側の待ち方（`tests/test_backend.py`、`tests/test_typescript_backend.py`、`tests/test_typescript_move.py`、共通の部品を置くなら `tests/` の下）",
	"上の変更のテスト（`tests/test_skill_installer.py`、`tests/test_docs.py` など）",
]

excludes: [
	"R-14（この開発環境での導入と手の確認）。統括がすべての Issue のマージの後に行う",
	"本体の安全の検査（ハッシュ、ctime/mtime、境界、ロック）と、`backend.py` の時間制限の動作の変更",
	"`.github/workflows/ci.yml`、`pyproject.toml`、`uv.lock` の変更（繰り返しの確認は手元の記録で行う。D-03）",
	"新しい誤りのコード（入れ子は既存の `STATE_DIR_INSIDE_TARGET` のまま。decisions を見る）",
]

requirements: {
	"R-01": {
		title: "`install-skill --force` が、大文字小文字の別名で書いた状態ディレクトリと導入先の入れ子も拒む"
		text: """
			`--force` のとき（`--dry-run`、衝突なし、変更なしでも）、状態ディレクトリと導入先（`<target>/semantic-refactoring`）の一方が他方の中（同じ場所を含む）にあれば、大文字小文字を区別しないファイルシステムで大文字小文字（と Unicode の正規化）だけ違う別名で書かれていても、何も書かずに `STATE_DIR_INSIDE_TARGET`（終了コード 3）で止まる。
			導入先や状態ディレクトリがまだないとき（初めての導入）も同じ。大文字小文字を区別するファイルシステムでは、大文字小文字だけ違うパスは別の場所として扱い、拒まない。
			"""
		acceptance: [
			"大文字小文字を区別しないファイルシステム（macOS の一時ディレクトリ）で、`SEM_REFACTOR_STATE_DIR` を導入先の大文字小文字の別名の下に向けると、既存の導入の `--force`（衝突あり、再導入、`--dry-run`）と、導入先がまだない初めての `--force` の導入のどれも `STATE_DIR_INSIDE_TARGET`（3）で止まり、導入先と状態ディレクトリの中身が変わらない",
			"状態ディレクトリが導入先の大文字小文字の別名の祖先（`<Target>`）のときも同じく止まる",
			"大文字小文字を区別するファイルシステムでは、大文字小文字だけ違う別の場所の状態ディレクトリで `--force` が成功する（判定をファイルシステムの性質に結び付けた単体のテストで、Linux でも確かめる）",
			"既存の入れ子の検査のテスト（`test_force_checks_state_nesting_without_writing` など）がそのまま通る",
		]
	}
	"R-02": {
		title: "README が、既に `~/.claude/skills/semantic-refactoring` があるときの確かめ方と置き換え方を案内する"
		text:  "README の Agent Skill の節に、`ln -sfn` が既存のディレクトリを置き換えないこと、`ls -ld` などで既存のものがリンクか、どこを指すか、ディレクトリかを確かめる方法、sem-refactor のもの（`~/.agents/skills/semantic-refactoring` を指すリンク）でないディレクトリやリンクは消さずに退避してからリンクを作る手順を書く。"
		acceptance: [
			"README の Agent Skill の節（`## Agent Skill` から次の `## ` まで）に、確かめのコマンド（`ls -ld ~/.claude/skills/semantic-refactoring`）、退避（`mv` で別の名前に移す）、リンクを作り直す手順がある（`tests/test_docs.py` で確かめる）",
			"e2e の印の付いた10個の囲みの中身と順が変わらず（`extract_blocks` の結果が main と同じ）、README の e2e が通る",
			"追加した手順の囲みは e2e の印を持たず、機械固有の絶対パスを含まない",
		]
	}
	"R-03": {
		title: "揺れたテストが、安全の検査を弱めずに揺れなくなる"
		text: """
			`test_backend_pipe_and_child_lifetime` の4つのケースと、ctime に頼る2つの TypeScript のテスト（rename、move の2つのケース）を、時刻と競合に頼らない待ち方にする。
			テストが確かめる内容（成功・`BACKEND_TIMEOUT`・`BACKEND_PROTOCOL_ERROR` の判定、子の終了、一時ディレクトリの片付け、mtime を戻しても ctime の変化で `BACKEND_RACE` になること）は保ち、本体のコードは変えない。
			"""
		acceptance: [
			"直す前に、揺れを再現する条件（Linux のコンテナ、CPU の負荷など）で失敗を観測し、記録する。手元で再現しないときは、CI の失敗の記録（ctime: run 47330140293 と iss-00013 の報告、時間制限: iss-00010 の報告）と、原因を示す測定（起動にかかる時間、ctime と time_ns の差など）を再現の証拠として記録し、止まらずに進む",
			"該当のテスト（`tests/test_backend.py::test_backend_pipe_and_child_lifetime` の全ケース、上の2つの TypeScript のテストの全ケース）を、Linux と macOS でそれぞれ 30 回繰り返して、すべて通る（実行のコマンド、環境、回数、結果を report.md に記録する）",
			"テストの主張（誤りのコード、details、子の終了、片付け、ctime/mtime の関係）を消したり緩めたりしていないことが差分で読める",
		]
	}
}

failures: {
	"F-01": {
		title:    "修正で既存の安全の検査（ハッシュ、ctime/mtime、境界、ロック）と既存のテストが弱まらない"
		impact:   "検査が弱まると、変更済みの対象を上書きしうる。テストを緩めると、退行を見逃す"
		recovery: "既存の回帰テストをすべて通すことを合格の条件にし、`src/` の変更を `skill_installer.py` に限る"
	}
	"F-02": {
		title:    "入れ子の判定が、存在しない成分や別名の解決で例外になるときは、書かずに止まる"
		impact:   "判定の誤りで `--force` が入れ替えに進むと、退避が消えうる"
		recovery: "判定の中の `OSError` は入れ子でないと決めつけず、既存の誤り（`STATE_DIR_INSIDE_TARGET` か `SKILL_TARGET_UNSAFE`）で止め、利用者が `SEM_REFACTOR_STATE_DIR` を直して再実行する"
	}
}

constraints: [
	"CLI の JSON の形、終了コード、誤りのコードの意味を変えない（epic-00002 D-09、epic-00026 の制約）",
	"テストは一時ディレクトリの中だけで対象と状態ディレクトリを作る（`SEM_REFACTOR_STATE_DIR` を一時ディレクトリに向ける）。テストの子プロセスの環境は、iss-00015 の e2e と同じく許可した変数だけを渡し、出力に環境変数の値を出さない",
	"公開 OSS の境界（秘密、機械固有の絶対パスを入れない）と、対象の非汚染（AGENTS.md）",
	"`pyproject.toml`、`uv.lock`、`.github/workflows/ci.yml`、`docs/` は並行の Issue と共有するので変えない（新しい誤りのコードを足さないので `docs/reference.md` の表も変わらない）",
]

decisions: [
	"入れ子の誤りのコードは、iss-00014 の契約（requirement F-02、design の手順4）どおり `STATE_DIR_INSIDE_TARGET` を保つ。epic-00026 R-11 の受け入れの文の `SKILL_TARGET_UNSAFE` は、既存の契約と epic の制約（誤りのコードの意味を変えない）に反するため、統括に確かめた。統括の答え（2026-12-04、msg_eea9b581f739）:『別名の入れ子も既存と同じ STATE_DIR_INSIDE_TARGET（終了コード3）で止めてください。epic の SKILL_TARGET_UNSAFE は私の書き誤り』。統括が epic-00026 R-11 を STATE_DIR_INSIDE_TARGET に直した",
	"繰り返しの確認は、CI の一時のジョブではなく、手元の macOS と Linux のコンテナ（OrbStack の docker）での 30 回の繰り返しの記録で行う（ci.yml と依存を変えないため）。統括の答え（2026-12-04、msg_eea9b581f739）で認められ、CI は x86_64 の ubuntu なので、PR の CI の6つのジョブの合格も合わせて確かめる",
]
