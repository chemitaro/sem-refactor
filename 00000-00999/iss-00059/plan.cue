package spec
goal: "第1段階（継承のない A・B の明示的なクラス参照のみ書き換え、safety_boundary の許可リストに一致しない出現は全て拒否）の move-attribute。見積もり L：実装 約900〜1300行（moveattribute.py 600〜800、共通化 100〜200、CLI・文書 100）、テスト 約800行。move-symbol（iss-00010）と同程度。"
steps: {
 "S-01": {title: "CLI・protocol・選択と種類の判定と拒否", realizes: ["R-01", "R-02", "F-01", "F-06"], status: "done", session: "impl"}
 "S-02": {title: "参照の分類と拒否（self・動的・代入・未解決）", realizes: ["F-02", "F-03", "F-04", "F-05"], status: "done", after: ["S-01"], session: "impl"}
 "S-03": {title: "B の作成・配置・順序と、明示参照・サブクラス参照の書き換えと import", realizes: ["R-03", "R-04", "R-05", "R-06", "F-07"], status: "done", after: ["S-02"], session: "impl"}
 "S-04": {title: "適用前の検査、文書・Skill、E2E", realizes: ["R-01", "F-04"], status: "done", after: ["S-03"], session: "impl"}
 "S-05": {title: "安全保証の境界: 継承のあるクラスの拒否、持ち出しの閉じた規則、文書の範囲外の明記", realizes: ["R-06", "F-01", "F-02", "F-03", "F-07"], status: "done", after: ["S-04"], session: "impl"}
 "S-06": {title: "許可リスト方式への切り替え: 値のリテラルの文法、出現の列挙と許可位置の照合（既定で拒否）、import を除かない、辺の種類を分けた循環の検査、文書", realizes: ["R-02", "R-04", "R-06", "F-01", "F-02", "F-03", "F-04", "F-05", "F-07"], status: "todo", after: ["S-05"], session: "impl"}
}
tests: {
 "T-01": {title: "設定クラス相当（11定数、別モジュールの参照、別名 import）を preview・apply し import と値を確かめる。PLAN_STALE も。", verifies: ["R-01", "R-04"]}
 "T-02": {title: "新規モジュール・新規クラス・既存クラスへの配置と空になった A", verifies: ["R-03"]}
 "T-03": {title: "定数間の参照の順序（元の順と逆順の依存）", verifies: ["R-05"]}
 "T-04": {title: "A にサブクラスがある、A・B にプロジェクト内の基底がある場合の拒否と sites", verifies: ["R-06", "F-05"]}
 "T-11": {title: "許可リストの既定の拒否: 知らない形（添字、星付き、yield、デコレータ、型エイリアス、lambda の既定値、f-string の値など）で A・B・X が現れると、その地点を site にして拒否する。受け入れる入力は apply の前後で値が同じ", verifies: ["F-04", "R-04"]}
 "T-12": {title: "B の import の起点規則: 既存の m2 を import 済みの参照元はその直後、新規の m2 は m1 の import の直後（tests/ からの参照を含む）に加える。既存の m2 を import していない参照元、m1 のパッケージの外の新規の m2、名前が使われている新規の m2（親パッケージの束縛、属性、代替の import、文字列）、標準ライブラリ名のトップレベル、m1・m2・祖先パッケージのモジュール名を奪いうる同名のディレクトリ・拡張子違いのファイル（新規の m2、既存の m2、m1）、既存の m2（m1 を含む）から参照元への循環、B の名前と同じ文字列（getattr(mod, \"B\")）は拒否", verifies: ["R-04", "F-07", "F-03"]}
 "T-13": {title: "依頼の形の受け入れ: リテラル定数（式・文字列・タプルを含む）の設定クラスから一部を同じパッケージの新規モジュールの新しいクラスへ移し、他のパッケージ（絶対 import、相対 import、モジュールの import、tests/）からの参照を書き換え、各参照元の m1 の import の直後に B の import を加える。apply の後に参照元を実行して値が同じ", verifies: ["R-01", "R-04", "F-07"]}
 "T-10": {title: "閉じた規則: A()・値としての受け渡し・self/cls の持ち出しを拒否し、持ち出しの地点と内省の地点を全て列挙。範囲外の経路は文書に明記", verifies: ["F-02", "F-03", "F-04"]}
 "T-05": {title: "対象の値の条件と種類ごとの拒否（メソッド、property、dataclass、Enum、NamedTuple、__slots__、注釈のみ）", verifies: ["R-02", "F-01"]}
 "T-06": {title: "self・cls・インスタンス・super の拒否と全 site の列挙", verifies: ["F-02"]}
 "T-07": {title: "getattr・monkeypatch.setattr・mock.patch.object・__dict__・文字列の拒否", verifies: ["F-03"]}
 "T-08": {title: "モジュールを受け手とする同名属性は続行、listing 内の別クラスやインスタンスなど他の受け手の .X は拒否", verifies: ["F-04"]}
 "T-09": {title: "残る属性への依存、名前の衝突、循環、対象外の B の拒否", verifies: ["F-06", "F-07"]}
}
exit: "6手順の完了、最終品質ゲートの合格、PR の CI の合格。マージは CTO。"
execution: sessions: {
 spec: {task: "仕様化", provider: "claude", model: "claude-opus-5-5", effort: "medium", rationale: "統括の起動の値"}
 impl: {task: "実装と検証（S-01〜S-06）", provider: "claude", model: "claude-opus-5-5", effort: "medium", rationale: "統括配下の worker は補助を起動しない指示のため、起動された値で単独実施"}
}
gates: {
 checkpoints: "なし"
 recovery2: "回復キャンペーン（iss-00059-move-attribute-recovery）も不合格。CTO が A 案（許可リスト方式）を決定。S-06 の後、新しいキャンペーンを1回だけ実行し、additional_instructions に safety_boundary の principle と review_rule（P1 は受け入れた入力の誤った書き換えに限る）を示す。そこで受け入れた入力の誤った書き換えの P1 が出れば第1段階を止める（C 案）。"
 recovery: "最初のキャンペーン（.workbench/final-quality-gate/iss-00059-move-attribute）は2回で収束せず、収束エスカレーションで CTO が B 案を決定。S-05 の後、回復として新しいキャンペーンを1回だけ実行し、その additional_instructions に要件の safety_boundary を示して範囲外の迂回を P1 にしないよう明記する。"
 scope: "6741712 から全差分。move-attribute の CLI・protocol・解析・書き換え・検査・文書・テストと、move-symbol の経路検査の共通化"
 reviewers: "合否: review-run openai gpt-6.3-astra medium（実装 Opus と逆）。追加: review-run google gemini-web neon（推論指定なし）"
 second_opinion: "none"
 merge: "owner"
 record_paths: []
 test_commands: ["SEM_REFACTOR_E2E=1 uv run --locked pytest -q", "cd backends/typescript && npm exec --yes --package=pnpm@10.34.5 -- pnpm run check", "uv run ruff check", "uv run ruff format --check", "uv run pyright", "git diff --check 6741712 HEAD"]
}
