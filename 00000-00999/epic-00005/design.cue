package spec

// 設計（Epic）。

design: {
	"D-01": {
		title: "Skill の正本と同梱"
		text:  "正本はリポジトリの `skills/semantic-refactoring/`。hatchling の `force-include` で wheel の `sem_refactor/_skill/semantic-refactoring/` に入れ、`importlib.resources` で読む。ソースの木からの実行（`uv run`）でも同じ部品で読めるようにする。"
		satisfies: ["R-01", "R-02"]
	}
	"D-02": {
		title: "インストーラー（`src/sem_refactor/skill_installer.py`）"
		text: """
			導入先 `<target>/semantic-refactoring/` の各ファイルを、記録 `.sem-refactor-skill.json`（`version`、`files: {path: sha256}`）と比べ、
			作る・更新する・そのまま・衝突（F-01）に分ける。衝突がなければ一時ファイルと `os.replace` で書き、ラッパーに実行ビットを付け、記録を更新する。
			`--force` は衝突のファイルを状態ディレクトリの `skill-backups/<時刻>/` に退避してから書く。出力は epic-00002 の CLI の封筒（R-01）で、終了コードも共通（衝突は `SKILL_CONFLICT`、安全でない導入先は `SKILL_TARGET_UNSAFE`、どちらも 3。epic-00002 D-09 の表にある）。
			"""
		satisfies: ["R-02", "F-01", "F-02"]
	}
	"D-03": {
		title: "端から端の確認"
		text:  "`tests/e2e/`（既定では飛ばし、CI の専用のジョブで動かす）。README の `<!-- e2e -->` の印の付いた囲みを抜き出し、インストールの URL を検証するコミットの `git+file://` に置き換え、一時の `HOME`、`UV_TOOL_DIR`、`UV_TOOL_BIN_DIR` の上で順に実行する。fixture は `git init` したコピーを使う。"
		satisfies: ["R-04"]
	}
	"D-04": {
		title: "文書"
		text:  "README（概要、導入、最初の例、安全の保証、死角、開発）と、`docs/` の詳しい参照（コマンド、JSON の形、終了コード）。"
		satisfies: ["R-03"]
	}
}
