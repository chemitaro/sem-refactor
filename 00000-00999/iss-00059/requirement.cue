package spec
schema: "specdock/v1"
assurance: {level: "standard", reason: "多数の参照を書き換える新しい操作で、計画と hash 検査の後に適用する"}
purpose: "クラス A（モジュール m1）のクラス属性の定数を、別のクラス B（既存または新規、別モジュール可）へ移し、参照を意味的に B.CONST へ付け替える。設定クラスの分割（実例は11個の定数）を1つの計画で行う。"
background: "move-symbol はトップレベルだけを移し、クラス属性は iss-00058 で class_attribute_not_supported として拒否する。利用者は手で移している。"
includes: ["Python のみ", "同じ A の複数の定数を1つの計画で移す", "B の新規作成（新規モジュールを含む）"]
excludes: ["メソッド、property、記述子、dataclass のフィールド、Enum のメンバー、NamedTuple・TypedDict・pydantic 等のフィールド", "self・cls・インスタンス経由の参照の書き換え（第1段階は拒否）", "旧名を A に別名として残すモード（将来の選択肢）", "TypeScript"]
requirements: {
 "R-01": {title: "新しい操作 move-attribute", text: "sem-refactor move-attribute --from m1.py --symbol A.X [--symbol A.Y ...] --to m2.py --class B。preview は計画を保存して対象を変えず、apply は既存の hash 検査を通る。", acceptance: ["11個の定数を1回の preview で計画にでき、apply 後に m1・m2・参照元が import でき、B.X が元の値を持つ。", "preview の後に関係ファイルを変えると apply は PLAN_STALE。"]}
 "R-02": {title: "対象の定数の条件", text: "A の本体のトップレベルの単一名の Assign、または値のある AnnAssign。値は lambda・内包・walrus・yield・await を含まず、名前は builtins、m1 のモジュールレベルの import、m1 のモジュールレベルの定義、同時に移す定数だけを参照する。", acceptance: ["条件を満たす定数は移り、値の式は書式とコメントを保って B に入る。"]}
 "R-03": {title: "B の作成と追加", text: "m2 がなければ作り、m2 に B がなければ末尾に class B: を作り、B があればその本体の末尾に追加する。移した後の A の本体が空なら pass を置く。", acceptance: ["新規モジュール、既存モジュールの新規クラス、既存クラスの3通りで apply 後に B.X が使える。"]}
 "R-04": {title: "明示的なクラス参照の付け替え", text: "A を解決できる参照 A.X、m1.A.X、別名の import 経由の参照、A の本体の中の素の X（残る属性の値が使う場合）を B.X にし、必要な import を加え、不要になった import を除く。", acceptance: ["全ての参照元で B.X に変わり、A.X が残らず、import 文が過不足ない。"]}
 "R-05": {title: "定数どうしの順序", text: "移す定数は元の順序のまま B に置く。クラス本体は上から評価されるので、元の順序は常に依存を満たす。後に定義される同名を参照する値（元では大域の名前に解決される）は depends_on_remaining_attribute で拒否する。", acceptance: ["Y = X * 2 を X と一緒に移すと B の中で X が先に定義され、import 時に評価できる。"]}
 "R-06": {title: "サブクラス経由の参照", text: "A の（推移的な）サブクラス S について S.X は、S から A までのどのクラスも X を定義・代入せず、メタクラス・__getattr__ を持たないと証明できるときだけ B.X に付け替える。", acceptance: ["上書きのないサブクラスの S.X は B.X になる。"]}
}
failures: {
 "F-01": {title: "対象外の種類は UNSUPPORTED_TARGET で計画なし", text: "メソッド、property、記述子（値が __get__ を持ちうる呼び出し）、dataclass・Enum・NamedTuple・TypedDict・Protocol・pydantic の類のクラス（デコレータ、メタクラス、既知の基底で判定）、__slots__ を持つ A、型注釈だけの宣言。属性の種類は attribute_kind_not_supported、クラスの種類は unsupported_source_class（details.classes と line）。値が解決できない名前を使えば unresolved_name、A や関係するクラスの .pyi スタブがあれば stub_file_not_supported。"}
 "F-02": {title: "self・cls・インスタンス・super 経由の参照は拒否", text: "A またはサブクラスのメソッドの self.X・cls.X、型を証明できない式の .X、super().X。reason は instance_attribute_access、details.sites に path と line を全て。"}
 "F-03": {title: "文字列・動的な参照は拒否", text: "getattr/setattr/hasattr/delattr の第2引数の文字列 X、monkeypatch.setattr(A, \"X\")、mock.patch.object、vars(A)・A.__dict__、文字列の 'A.X'、__all__ 等の文字列。reason は dynamic_attribute_access、sites を全て。"}
 "F-04": {title: "解決できない .X の残りは拒否", text: "付け替えた後、listing の全ファイルの属性 .X のうち、A と無関係と証明できない（受け手が別のクラス・モジュールに解決しない）ものが残れば拒否。reason は unresolved_attribute_access。"}
 "F-05": {title: "代入と上書きは拒否", text: "A.X = …、del A.X、サブクラスでの X の再定義。reason は attribute_reassigned。"}
 "F-06": {title: "依存の不足は拒否", text: "移す定数が A の残る属性を参照する、移す定数の値が B の既存の名前を必要とする順序にできない。reason は depends_on_remaining_attribute（details.names に追加すべき名前）。"}
 "F-07": {title: "名前の衝突と循環は拒否", text: "B に同名がある NAME_CONFLICT。m1 が B を import し m2 が m1 を import する等の実行時の新規循環は circular_import。B が対象外の種類のクラスなら unsupported_destination_class。"}
}
constraints: ["対象に書かず、影で計画し、既存の計画保存・hash 検査・boundary・leftover の検査を使う。", "疑わしければ拒否する（偽の拒否は許し、誤った書き換えは許さない）。拒否は全ての site を details に並べる。"]
decisions: [
 "move-symbol を拡張せず別の操作にする。引数（--class、複数の --symbol）と拒否の規則が違うため。",
 "CTO 決定（2026-12-17）: 第1段階を仕様どおり実装する。",
 "CTO 決定（2026-12-17）: self.X・cls.X は第1段階では書き換えず、F-02 のとおり全ての site を示して拒否する。",
 "CTO 決定（2026-12-17）: 旧名を A に別名で残すモードは第1段階に入れない。",
]
followups: [
 "self.X・cls.X を B.X に書き換える（A の階層に上書き・代入・__getattr__ がないと証明できる場合）。",
 "A に旧名を別名（X = B.X）で残すモード。動的参照を安全にできるが、移行が完了しない。",
]
