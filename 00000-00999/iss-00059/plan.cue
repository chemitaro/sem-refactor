package spec
goal: "第1段階（明示的なクラス参照と証明済みサブクラスのみ書き換え、他は拒否）の move-attribute。見積もり L：実装 約900〜1300行（moveattribute.py 600〜800、共通化 100〜200、CLI・文書 100）、テスト 約800行。move-symbol（iss-00010）と同程度。"
steps: {
 "S-01": {title: "CLI・protocol・選択と種類の判定と拒否", realizes: ["R-01", "R-02", "F-01", "F-06"], status: "todo", session: "impl"}
 "S-02": {title: "参照の分類と拒否（self・動的・代入・未解決）", realizes: ["F-02", "F-03", "F-04", "F-05"], status: "todo", after: ["S-01"], session: "impl"}
 "S-03": {title: "B の作成・配置・順序と、明示参照・サブクラス参照の書き換えと import", realizes: ["R-03", "R-04", "R-05", "R-06", "F-07"], status: "todo", after: ["S-02"], session: "impl"}
 "S-04": {title: "適用前の検査、文書・Skill、E2E", realizes: ["R-01", "F-04"], status: "todo", after: ["S-03"], session: "impl"}
}
tests: {
 "T-01": {title: "設定クラス相当（11定数、別モジュールの参照、別名 import）を preview・apply し import と値を確かめる。PLAN_STALE も。", verifies: ["R-01", "R-04"]}
 "T-02": {title: "新規モジュール・新規クラス・既存クラスへの配置と空になった A", verifies: ["R-03"]}
 "T-03": {title: "定数間の参照の順序（元の順と逆順の依存）", verifies: ["R-05"]}
 "T-04": {title: "上書きのないサブクラス経由は書き換え、上書き・メタクラス・__getattr__ があれば拒否", verifies: ["R-06", "F-05"]}
 "T-05": {title: "対象の値の条件と種類ごとの拒否（メソッド、property、dataclass、Enum、NamedTuple、__slots__、注釈のみ）", verifies: ["R-02", "F-01"]}
 "T-06": {title: "self・cls・インスタンス・super の拒否と全 site の列挙", verifies: ["F-02"]}
 "T-07": {title: "getattr・monkeypatch.setattr・mock.patch.object・__dict__・文字列の拒否", verifies: ["F-03"]}
 "T-08": {title: "無関係のクラスの同名属性は続行、解決できない受け手は拒否", verifies: ["F-04"]}
 "T-09": {title: "残る属性への依存、名前の衝突、循環、対象外の B の拒否", verifies: ["F-06", "F-07"]}
}
exit: "CTO の判断の後に実装する。questions の2点の決定で S-02・S-03 の範囲が変わる。"
execution: sessions: {
 spec: {task: "仕様化", provider: "claude", model: "claude-opus-5-5", effort: "medium", rationale: "統括の起動の値"}
 impl: {task: "実装", provider: "codex", model: "未定", effort: "未定", rationale: "実装の開始時に policy で決める"}
}
