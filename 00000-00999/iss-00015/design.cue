package spec

// 設計（Issue）。epic-00005 の D-03（端から端の確認）と D-04（文書）を具体化する。CLI・統合核・バックエンドには手を入れない。

goals: [
	"README を、利用者の手順書と、端から端の確認の台本の両方にする（1か所に書き、食い違いを防ぐ）",
	"外部インストールした配布物だけを使い、リポジトリの `.venv` やソースの木に頼らずに確かめる",
	"テストは一時ディレクトリの中だけに書く",
]

current: "README は初期の概要と日本語の開発の節。CI は `uv run` のテストと wheel の backend.mjs の有無だけを確かめる。"
target:  "README に印の付いた10個の囲みがあり、CI の e2e のジョブが、外部インストールした CLI でそれらを順に実行し、期待の結果と非汚染を確かめる。docs/reference.md がソースと突き合わせて検査される。"

design: {
	"D-01": {
		title: "README の構成"
		text: """
			見出し（`##`）の順: 概要（冒頭の段落と Core Design Principles を事実に合わせて改める。`Planned Commands` と `Status` の節は消し、コマンドの一覧は Commands の節に置く）、
			`## Requirements`、`## Install`、`## Agent Skill`、`## Quick start`（Python と TypeScript の小節）、`## Commands`（6つのサブコマンドの1行の説明と `docs/reference.md` へのリンク）、
			`## Safety guarantees`、`## Supported scope and known limitations`（General、Python、TypeScript の小節）、`## Troubleshooting`、`## 開発`（既存の日本語の節。各 Issue が足した利用者向けの制限の段落は、英語にして Supported scope の節へ移し、開発の節には開発の手順だけを残す）、`## License`。
			利用者向けの節は英語で書く。

			印の付いた囲み（`<!-- e2e:<名前> -->` の行の直後の ```` ```sh ```` の囲み）は次の10個で、この順:
			- `install`: `uv tool install git+https://github.com/chemitaro/sem-refactor` と `sem-refactor --help`。URL の文字列は README 全体でこの囲みの中にちょうど1回（他の場所で同じ URL を書くときは囲みの外の文にしない。静的な検査が数える）。
			- `skill`: `sem-refactor install-skill`、`mkdir -p ~/.claude/skills`、`ln -sfn ~/.agents/skills/semantic-refactoring ~/.claude/skills/semantic-refactoring`。
			- `python-setup`: `mkdir -p ~/sem-refactor-demo/python && cd ~/sem-refactor-demo/python`、`git init -q`、heredoc（`cat > path <<'EOF'`）でファイルを作る。パッケージ `shop/`（`__init__.py` と2〜3個のモジュール）と、それを import する `app.py` 程度。`.venv` は作らない。
			- `python-doctor`: `sem-refactor doctor --root ~/sem-refactor-demo/python` の1コマンドだけ（端から端のテストが標準出力を1つの JSON として読む）。
			- `python-refactor`: 3つの操作を、それぞれ `plan=$(sem-refactor <操作> --root . ... | jq -r .result.plan_id)` と `sem-refactor apply --root . --plan "$plan"` の組で、`rename-symbol`（クラスの改名。別のモジュールの import と参照も変わる）、`move-file`（モジュールを、同じパッケージの下の新しいサブパッケージへ移す。import が変わる）、`move-symbol`（関数を既存の別モジュールへ移す。利用側の import が変わる）の順に。各操作は直前の適用の結果に対して行う。
			- `python-verify`: `python3 -m compileall -q .` と、`app.py` を実行して期待の出力を確かめる程度の import の確認（`python3 app.py`）。
			- `typescript-setup`: `mkdir -p ~/sem-refactor-demo/typescript && cd ...`、`git init -q`、`.gitignore`（`node_modules/`）、`tsconfig.json`（`strict`、`noEmit`、`include: ["src"]`）、`src/` の3〜4個の `.ts` のファイル、`npm install --no-save --no-package-lock typescript@5.9.3`。
			- `typescript-doctor`: `sem-refactor doctor --root ~/sem-refactor-demo/typescript` の1コマンドだけ。
			- `typescript-refactor`: Python と同じ形で `rename-symbol`（エクスポートした関数かクラス）、`move-file`（新しいディレクトリへ。相対 import が変わる）、`move-symbol`（トップレベルの宣言1つを既存のファイルへ）。
			- `typescript-verify`: `./node_modules/.bin/tsc --noEmit -p .`。

			各囲みは独立に実行できるように、デモのディレクトリを使う囲みは先頭で `cd ~/sem-refactor-demo/<言語>` する（シェルの状態を囲みの間で持ち越さない）。
			Quick start の文で、プレビューの要約（`plan_id`、`files_changed` などの件数、`warnings`、`diff_path` の unified diff）を読み、`apply` までは対象が変わらないこと、`sem-refactor` は stage も commit もしないことを説明し、要約の JSON の例を1つ示す（印のない囲み）。
			README の囲みの中のコマンドは、実際の CLI の引数（cli.py の argparse）だけを使う。
			"""
		satisfies: ["R-01", "R-02"]
	}
	"D-02": {
		title: "対応範囲・既知の制限・トラブルシュートの内容"
		text: """
			`## Supported scope and known limitations` は、R-02 の受け入れの条件の各項目を、利用者の言葉で書く。材料は、main の README の各節（Python の move-file・move-symbol、TypeScript の各節、適用時の競合とロック）と、iss-00008〜iss-00014 の report の `Residual Risks`。
			Phase 2 の予定など、内部の計画の言葉（Issue の番号、P3 などの指摘の番号）は書かない。
			`## Troubleshooting` は、`doctor` の `result.checks` の読み方（`status` が `error` の項目の `hint` に従う。未導入のバックエンドは `BACKEND_START_FAILED`）、終了コード（2〜6）の意味、主な誤りの code（`UNSUPPORTED_ENGINE`、`UNSUPPORTED_TARGET`、`PLAN_STALE`、`STATE_DIR_INSIDE_TARGET`、`BACKEND_TIMEOUT`、`APPLY_FAILED_PARTIAL`）の対処を書き、全部の code は `docs/reference.md` へ案内する。
			`skills/semantic-refactoring/SKILL.md` は、README と食い違う箇所（引数の名前、手順の順、code の意味）があるときだけ直し、本文の構成と長さ（iss-00014 の T-01 の 150 行以内）を保つ。
			"""
		satisfies: ["R-02"]
	}
	"D-03": {
		title: "参照の文書 `docs/reference.md`"
		text: """
			英語。節: Commands（各サブコマンドの見出しを `### <サブコマンド>` とし、その下に全部の引数を `--<名前>` の形で、必須か、既定値、意味とともに表で書く。共通の引数 `--root`、`--language`、`--timeout`（既定 120 秒）、`--json`、言語固有の `--source-root`、`--python-venv`、`--tsconfig`）、
			Output envelope（`schema`、`command`、`ok`、`result`、`error` の `code`・`message`・`hint`・`details`）、Preview summary（`plan_id`、`operation`、`language` と、preview.py が返す要約の鍵）、
			doctor の `checks` の各要素（`id`、`language`、`status`、`message`、`hint`）、install-skill の結果の鍵、
			Error codes（`errors.ERROR_EXIT_CODES` の全部の code を、終了コードと意味とともに表で）、Warnings（`LEFTOVER_REFERENCE`、`LEFTOVER_SCAN_UNAVAILABLE`、`IMPORT_REMOVED`、`UNSURE_REFERENCE`、`EMPTY_DIRECTORY_NOT_MOVED`、`SKILL_OLD_COPY_LEFT`、`SKILL_RECORD_INVALID` など、ソースが出す警告の code）、
			State directory（`SEM_REFACTOR_STATE_DIR`、`$XDG_STATE_HOME/sem-refactor/`、`~/.local/state/sem-refactor/` の順、対象の中を指すと `STATE_DIR_INSIDE_TARGET`）。
			鍵と code はソースから写し、ソースにないものを書かない。
			"""
		satisfies: ["R-02"]
	}
	"D-04": {
		title: "文書の静的な検査 `tests/test_docs.py`（既定の pytest で動く）"
		text: """
			- README: `<!-- e2e:<名前> -->` の印を正規表現で全部集め、名前の列が D-01 の10個とちょうど同じ順であること、各印の次の行が ```` ```sh ```` で始まる囲みであること、`git+https://github.com/chemitaro/sem-refactor` が README 全体にちょうど1回で、`install` の囲みの中にあること。
			- README の対応範囲の節に、R-02 の受け入れの条件の語（`5.5`、`5.1`、`UNSUPPORTED_ENGINE`、`Node.js 20`、`TypeScript 7`、`namespace package`、`.pyi`、`__init__.py`、`UNSURE_REFERENCE`、`PLAN_CONFLICT`、`export default`、`export *`、`NFKC`、`BOM`、`100` 秒の時間切れ、advisory lock）があること。語の一覧はテストの中の定数にする。
			- `docs/reference.md`: `sem_refactor.errors.ERROR_EXIT_CODES` の各 code が、その終了コードと同じ表の行にあること（行を `|` で区切って、code のセルと終了コードのセルを照合する）。CLI の argparse の全サブコマンドと全引数（`main` が組み立てる parser を、テストから取り出せる形がなければ `sem-refactor <サブコマンド> --help` の子プロセスの出力から `--[a-z-]+` を集める）が、そのサブコマンドの `###` の節の中にあること。
			- README、`docs/reference.md`、`skills/semantic-refactoring/` の全ファイルに `/Users/`、`/Volumes/`、`/home/` がないこと。
			cli.py を変えずに parser を取り出せないなら、`--help` の子プロセスを使う（cli.py の変更を避ける）。
			"""
		satisfies: ["R-01", "R-02", "F-01"]
	}
	"D-05": {
		title: "端から端のテスト `tests/e2e/test_readme.py`"
		text: """
			有効にする条件: 環境変数 `SEM_REFACTOR_E2E=1`。ないときはモジュールごと飛ばす（`pytest.skip(..., allow_module_level=True)`）。有効のとき、`uv`、`git`、`node`、`npm`、`jq`、`python3` が PATH になければ失敗する（飛ばさない）。
			README の囲みの取り出しは D-04 と同じ関数（`tests/readme_blocks.py` などの共通の部品に置き、両方のテストが使う）を使い、F-01 の条件で失敗する。

			準備（pytest の `tmp_path` の下だけ。F-03）:
			- `home/`、`uv-tools/`、`uv-bin/`、`state/`、`tmp/` を作る。子プロセスの環境は、呼び出し元の環境を継承せず、許可リストで組み立てる（呼び出し元の秘密の値を子プロセスと失敗の表示へ渡さないため。2026-12-04 に実装中の失敗の表示で呼び出し元の環境の値が出た事故を受けた統括の指示）。
			  呼び出し元から写すのは、あれば次の名前だけ: `LANG`、`LC_ALL`、`LC_CTYPE`、`TZ`、`UV_CACHE_DIR`、`XDG_CACHE_HOME`（ダウンロードの重複を避ける）、`UV_PYTHON`（CI の setup-uv の Python の選択）、`SSL_CERT_FILE`、`SSL_CERT_DIR`、`NODE_EXTRA_CA_CERTS`、`HTTP_PROXY`、`HTTPS_PROXY`、`NO_PROXY` とその小文字。
			  そのうえで `HOME`、`UV_TOOL_DIR`、`UV_TOOL_BIN_DIR`、`SEM_REFACTOR_STATE_DIR`、`TMPDIR` を一時の場所に、`PATH` を `uv-bin` を先頭にして呼び出し元の `PATH` からリポジトリの `.venv/bin` を除いたものにする。`VIRTUAL_ENV`、`XDG_STATE_HOME` などは許可リストにないので渡らない。
			  失敗の表示（F-02）には、囲みの名前、終了コード、標準出力、標準エラーだけを出し、環境の中身を出さない。
			- インストールの URL を `git+file://<リポジトリの絶対パス>@<git rev-parse HEAD>` に置き換える（`install` の囲みの中のちょうど1か所。F-01）。作業ツリーの未コミットの変更は確かめの対象にならないことを、テストの docstring に書く。

			実行: 各囲みを `bash -e -u -o pipefail -c <囲みの本文>` で、作業ディレクトリを一時の `HOME`（リポジトリの外）にして、順に子プロセスで実行し、標準出力と標準エラーを取る。時間切れは囲みごとに 600 秒。0 以外の終了コードは F-02 の形（囲みの名前、終了コード、標準出力、標準エラー）で失敗する。
			囲みの間の確かめ（R-03 の受け入れの条件）:
			- `install` の後: `shutil.which("sem-refactor", path=<PATH>)` が `uv-bin` の下を指す。`uv-tools` の下を `rglob` して `sem_refactor/backends/typescript/backend.mjs` と `sem_refactor/_skill/semantic-refactoring/SKILL.md` がある。
			- `skill` の後: `home/.agents/skills/semantic-refactoring/SKILL.md` があり、`home/.claude/skills/semantic-refactoring/SKILL.md` を読んだ内容が同じ。
			- `*-doctor` の後: 標準出力を `json.loads` し、`ok` が true、`result.checks` のうち `language` が None（共通）かその言語のものに `status` が `error` のものがない。
			- `*-setup` の後（プレビューの前）: 対象の `git status --porcelain --ignored` の `!!` の行を記録する。
			- `*-refactor` の後（検証の前）: 対象の `git ls-files --cached --others --exclude-standard` が返すパス（`.git` は含まれない）とその sha256 の一覧が、`tests/fixtures/e2e/<言語>/` の下の全ファイルのパスと sha256 の一覧と完全に一致する。`!!` の行が準備の後と同じ。`state/` の下にプランのファイルが1つ以上ある（プランの保存の形は state.py の配置に合わせる）。
			- `*-verify` の後: 終了コード 0（上の共通の扱い）。
			期待の結果の fixture は、`tests/fixtures/e2e/python/` と `tests/fixtures/e2e/typescript/` に、適用の後の対象の Git が無視しない全ファイル（`.gitignore` を含む）をそのまま置く。中身は、実際に実行した結果を写した後、各操作の意味（改名・移動・import の書き換え）が正しいことを人の目で確かめたもの（final-quality-gate で確かめる）。ruff・pyright・pytest は `tests/fixtures` を除いている（pyproject.toml の既存の設定）。
			"""
		satisfies: ["R-03", "F-01", "F-02", "F-03"]
	}
	"D-06": {
		title: "CI のジョブ"
		text: """
			`.github/workflows/ci.yml` に、既存の `checks` のジョブを変えずに、ジョブ `e2e` を足す。matrix は `os: [ubuntu-latest, macos-latest]`、Python は `"3.11"`（対応の最小）。手順: `actions/checkout@v7`（`fetch-depth: 0`）、`astral-sh/setup-uv@v7`（`python-version`）、`actions/setup-node@v7`（`node-version: 24`）、`uv sync --locked`、
			`uv run pytest tests/e2e -v`（`env: SEM_REFACTOR_E2E: "1"`）。jq は両方のランナーに入っている前提で、入っていなければテストが D-05 で失敗する。
			`tests/test_development.py` の CI の検査に、`SEM_REFACTOR_E2E` と `tests/e2e` の語を足す。
			"""
		satisfies: ["R-04"]
	}
	"D-07": {
		title: "設定の最小の変更"
		text: """
			`pyproject.toml` は、e2e のテストが既存の設定で ruff・pyright・pytest に拾われ（`tests/**/*.py`）、`tests/fixtures` が除かれるので、原則として変えない。
			配布物の中身の確かめは D-05 の `install` の後の検査で行い、wheel の設定は変えない（すでに backend.mjs と Skill を含む）。変える必要が見つかったら、最小にして report の逸脱と判断に書く。
			"""
		satisfies: ["R-03", "R-04"]
	}
}

compatibility: "CLI・統合核・バックエンドを変えない。README の見出しの `## 開発` は残す（tests/test_development.py が見る）。"

risks: [
	"GitHub のランナーの道具（jq、npm）の変化や、npm・PyPI の取得の失敗で、e2e のジョブが不安定になる。失敗の出力に囲みの名前と標準エラーを出して、原因を分けられるようにする",
	"デモの期待の結果を、実行した結果を写して作るので、誤った書き換えを正しいと固定するおそれがある。各操作の意味を確かめ、`*-verify` の囲み（compileall・実行・`tsc --noEmit`）でも確かめる",
	"macOS の一時ディレクトリ（`/var` → `/private/var`）のシンボリックリンクで、パスの比較が食い違うおそれがある。比較の前にパスを `resolve()` する",
]
