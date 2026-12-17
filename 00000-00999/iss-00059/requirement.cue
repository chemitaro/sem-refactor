package spec
schema: "specdock/v1"
assurance: {level: "standard", reason: "多数の参照を書き換える新しい操作で、計画と hash 検査の後に適用する"}
purpose: "クラス A（モジュール m1）のクラス属性の定数を、別のクラス B（既存または新規、別モジュール可）へ移し、参照を意味的に B.CONST へ付け替える。設定クラスの分割（実例は11個の定数）を1つの計画で行う。"
background: "move-symbol はトップレベルだけを移し、クラス属性は iss-00058 で class_attribute_not_supported として拒否する。利用者は手で移している。"
includes: ["Python のみ", "同じ A の複数の定数を1つの計画で移す", "B の新規作成（新規モジュールを含む）"]
excludes: ["メソッド、property、記述子、dataclass のフィールド、Enum のメンバー、NamedTuple・TypedDict・pydantic 等のフィールド", "self・cls・インスタンス経由の参照の書き換え（第1段階は拒否）", "旧名を A に別名として残すモード（将来の選択肢）", "TypeScript", "継承のあるクラス: A にサブクラスがある場合と、A・B がプロジェクト内のクラスを基底に持つ場合（第1段階は拒否）"]
requirements: {
 "R-01": {title: "新しい操作 move-attribute", text: "sem-refactor move-attribute --from m1.py --symbol A.X [--symbol A.Y ...] --to m2.py --class B。preview は計画を保存して対象を変えず、apply は既存の hash 検査を通る。", acceptance: ["11個の定数を1回の preview で計画にでき、apply 後に m1・m2・参照元が import でき、B.X が元の値を持つ。", "preview の後に関係ファイルを変えると apply は PLAN_STALE。"]}
 "R-02": {title: "対象の定数の条件", text: "A の本体のトップレベルの単一名の Assign、または値のある AnnAssign。値は lambda・内包・walrus・yield・await を含まず、名前は builtins、m1 のモジュールレベルの import、m1 のモジュールレベルの定義、同時に移す定数だけを参照する。", acceptance: ["条件を満たす定数は移り、値の式は書式とコメントを保って B に入る。"]}
 "R-03": {title: "B の作成と追加", text: "m2 がなければ作り、m2 に B がなければ末尾に class B: を作り、B があればその本体の末尾に追加する。移した後の A の本体が空なら pass を置く。", acceptance: ["新規モジュール、既存モジュールの新規クラス、既存クラスの3通りで apply 後に B.X が使える。"]}
 "R-04": {title: "明示的なクラス参照の付け替え", text: "A を解決できる参照 A.X、m1.A.X、別名の import 経由の参照、A の本体の中の素の X（残る属性の値が使う場合）を B.X にし、必要な import を加え、不要になった A の import を除く。ただし他のモジュールが（直接・パッケージ経由・別名の再公開を問わず）import するモジュールと __init__.py では、そのモジュール経由で A を読む経路を証明できないので残す。", acceptance: ["全ての参照元で B.X に変わり、A.X が残らず、必要な import が加わる。他から import されないモジュールでは不要になった A の import が除かれる。"]}
 "R-05": {title: "定数どうしの順序", text: "移す定数は元の順序のまま B に置く。クラス本体は上から評価されるので、元の順序は常に依存を満たす。後に定義される同名を参照する値（元では大域の名前に解決される）は depends_on_remaining_attribute で拒否する。", acceptance: ["Y = X * 2 を X と一緒に移すと B の中で X が先に定義され、import 時に評価できる。"]}
 "R-06": {title: "継承のあるクラスは扱わない", text: "A にサブクラス（listing 内のどこかで A を基底に持つクラス）があるとき、A がプロジェクト内のクラスを基底に持つとき、既存の B がプロジェクト内のクラスを基底に持つときは、書き換えずに拒否する（CTO 決定 2026-12-17、B 案）。基底は object だけを許す。", acceptance: ["A にサブクラスがあると UNSUPPORTED_TARGET（unsupported_source_class）で、details.classes と details.sites に各サブクラスの定義の path と line が並ぶ。", "A・B がプロジェクト内の基底を持つと unsupported_source_class・unsupported_destination_class で拒否される。"]}
}
failures: {
 "F-01": {title: "対象外の種類は UNSUPPORTED_TARGET で計画なし", text: "メソッド、property、記述子（値が __get__ を持ちうる呼び出し）、dataclass・Enum・NamedTuple・TypedDict・Protocol・pydantic の類のクラス（デコレータ、メタクラス、既知の基底で判定）、__slots__ を持つ A、型注釈だけの宣言。属性の種類は attribute_kind_not_supported、クラスの種類は unsupported_source_class（details.classes と line）。値が解決できない名前を使えば unresolved_name、A や関係するクラスの .pyi スタブがあれば stub_file_not_supported。A にサブクラスがある、または A がプロジェクト内の基底を持つ場合も unsupported_source_class（R-06）。"}
 "F-02": {title: "self・cls・super 経由の参照は拒否", text: "A のメソッドの self.X・cls.X と super().X（受け手がそのメソッドの self・cls・引数なしの super() であるもの）。reason は instance_attribute_access、details.sites に path と line を全て。インスタンスを含む、型を証明できない他の式の .X は F-04。"}
 "F-03": {title: "文字列・動的な参照は拒否", text: "getattr/setattr/hasattr/delattr の第2引数の文字列 X、monkeypatch.setattr(A, \"X\")、mock.patch.object、vars(A)・A.__dict__、文字列の 'A.X'、__all__ 等の文字列。reason は dynamic_attribute_access、sites を全て。"}
 "F-04": {title: "解決できない .X の残りは拒否", text: "付け替えた後、listing の全ファイルの属性 .X のうち、A と無関係と証明できない（受け手が別のクラス・モジュールに解決しない。インスタンス、引数、呼び出しの結果、引数付きの super(...) を含む）ものが残れば拒否。safety_boundary の閉じた規則による持ち出しの地点もこの理由。reason は unresolved_attribute_access。"}
 "F-05": {title: "代入と上書きは拒否", text: "A.X = …、del A.X、サブクラスでの X の再定義。reason は attribute_reassigned。"}
 "F-06": {title: "依存の不足は拒否", text: "移す定数が A の残る属性を参照する、移す定数の値が B の既存の名前を必要とする順序にできない。reason は depends_on_remaining_attribute（details.names に追加すべき名前）。"}
 "F-07": {title: "名前の衝突と循環は拒否", text: "B に同名がある NAME_CONFLICT。m1 が B を import し m2 が m1 を import する等の実行時の新規循環は circular_import。B が対象外の種類のクラス、プロジェクト内の基底を持つクラス、A と継承で関係するクラス、または動的に変更される・値として持ち出されるクラスなら unsupported_destination_class。動的 import（importlib.import_module、__import__）を持つモジュールを新しい import がたどれば、循環を否定できないので circular_import。"}
}
refusal_order: {
 title: "拒否の順序と reason の決め方"
 text: "検査は次の段の順に行い、最初に失敗した段の reason を返す（同じ入力に複数の条件が当てはまっても reason は一意）。(1) A の特定と種類（F-01 のクラスの種類、A の基底、unsupported_source_class）。(2) 移す属性の形（F-01 の属性の種類、shared_line）。(3) A のサブクラスの有無（R-06、unsupported_source_class、各サブクラスを sites に kind subclass で並べる）。(4) 移す値（F-06、unresolved_name、値の attribute_kind_not_supported、stub_file_not_supported は解析の開始時）。(5) B と移動先モジュール（F-07 のクラスの種類と基底、NAME_CONFLICT）。(6) 参照の分類（F-02〜F-05）: 全ての site を集め、各 site は自分の kind を持ち、reason は dynamic_attribute_access、attribute_reassigned、instance_attribute_access、unresolved_attribute_access の順で最初に現れる kind。(7) 書き換えと適用前の検査（参照元での NAME_CONFLICT、definition_order、circular_import）。"
}
safety_boundary: {
 title: "安全保証の境界（第1段階）"
 guarantees: "listing 内の .py ファイルを、Python の通常の import・名前解決・属性参照として実行したときの挙動について、計画を返すなら apply 後も A.X を読んでいた全ての箇所が同じ値を B.X から読み、他の名前の解決は変わらない。証明できなければ拒否する（偽の拒否は許し、誤った書き換えは許さない）。拒否は理由と全ての site を返す。"
 closed_rule: "範囲内では閉じた規則で判定する。(1) A と既存の B、そのインスタンス（クラスの呼び出しで得たものを含む）、A・B のメソッドの self・cls は、決まった位置（属性参照 .name の受け手、isinstance・issubclass の引数、型注釈、is・== などの比較）以外で値として使われたら拒否する（代入、引数、戻り値、コンテナ、呼び出し A() を含む）。(2) 名前を動的に束縛する構文（star import、global、walrus、モジュールでの del）が関係する名前の解決に入れば、その名前は解決できないものとして拒否する。(3) 値として使われた地点（持ち出しの地点）を site として列挙し、その先のデータの流れは追わない。持ち出しがあれば、内省・動的アクセス（getattr 系、vars、__dict__、文字列）の地点も受け手を問わず列挙する。"
 out_of_scope: ["listing の外のコード（site-packages、生成コード、listing から除外したファイル）と、.py 以外のファイル（.pyi は F-01 で拒否）からの参照", "プロセス全体の内省（gc、sys.modules、__subclasses__、フレーム、inspect でのスタックの取得）", "計算した文字列を使う eval・exec・compile・importlib・__import__（定数の文字列 'A.X' は F-03 で拒否する。動的 import は循環の検査で拒否に倒す）", "builtins モジュールへの代入など、インタプリタ全体の状態の書き換え"]
 review_rule: "範囲外の経路による迂回は誤りではなく範囲外として扱う（P1 にしない）。範囲内の経路で計画が通り値が変わるものは誤り。"
}
constraints: ["対象に書かず、影で計画し、既存の計画保存・hash 検査・boundary・leftover の検査を使う。", "疑わしければ拒否する（偽の拒否は許し、誤った書き換えは許さない）。拒否は全ての site を details に並べる。"]
decisions: [
 "move-symbol を拡張せず別の操作にする。引数（--class、複数の --symbol）と拒否の規則が違うため。",
 "CTO 決定（2026-12-17）: 第1段階を仕様どおり実装する。",
 "CTO 決定（2026-12-17）: self.X・cls.X は第1段階では書き換えず、F-02 のとおり全ての site を示して拒否する。",
 "CTO 決定（2026-12-17）: 旧名を A に別名で残すモードは第1段階に入れない。",
 "CTO 決定（2026-12-17、収束エスカレーション後）: B 案。安全保証の境界を safety_boundary の1節に定め、A にサブクラスがある場合と A・B にプロジェクト内の基底がある場合も拒否する（R-06）。サブクラス・基底への対応は後続の候補。",
]
followups: [
 "self.X・cls.X を B.X に書き換える（A の階層に上書き・代入・__getattr__ がないと証明できる場合）。",
 "A に旧名を別名（X = B.X）で残すモード。動的参照を安全にできるが、移行が完了しない。",
 "A のサブクラス経由の参照 S.X の付け替えと、A・B がプロジェクト内の基底を持つ場合への対応（S から A までに上書き・代入・メタクラス・__getattr__・__slots__・__init_subclass__ がないと証明できる場合）。",
]
