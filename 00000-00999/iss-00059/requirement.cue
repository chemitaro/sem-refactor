package spec
schema: "specdock/v1"
assurance: {level: "standard", reason: "多数の参照を書き換える新しい操作で、計画と hash 検査の後に適用する"}
purpose: "クラス A（モジュール m1）のクラス属性の定数を、別のクラス B（既存または新規、別モジュール可）へ移し、参照を意味的に B.CONST へ付け替える。設定クラスの分割（実例は11個の定数）を1つの計画で行う。"
background: "move-symbol はトップレベルだけを移し、クラス属性は iss-00058 で class_attribute_not_supported として拒否する。利用者は手で移している。"
includes: ["Python のみ", "同じ A の複数の定数を1つの計画で移す", "B の新規作成（新規モジュールを含む）"]
excludes: ["値がリテラルの式でない定数（モジュールの名前・呼び出しを使う値）、A・B を値として使うコード（呼び出し、引数、isinstance 等）を持つ listing、動的な構文を持つ listing", "メソッド、property、記述子、dataclass のフィールド、Enum のメンバー、NamedTuple・TypedDict・pydantic 等のフィールド", "self・cls・インスタンス経由の参照の書き換え（第1段階は拒否）", "旧名を A に別名として残すモード（将来の選択肢）", "TypeScript", "継承のあるクラス: A にサブクラスがある場合と、A・B がプロジェクト内のクラスを基底に持つ場合（第1段階は拒否）"]
requirements: {
 "R-01": {title: "新しい操作 move-attribute", text: "sem-refactor move-attribute --from m1.py --symbol A.X [--symbol A.Y ...] --to m2.py --class B。preview は計画を保存して対象を変えず、apply は既存の hash 検査を通る。", acceptance: ["11個の定数を1回の preview で計画にでき、apply 後に m1・m2・参照元が import でき、B.X が元の値を持つ。", "preview の後に関係ファイルを変えると apply は PLAN_STALE。"]}
 "R-02": {title: "対象の定数の条件", text: "A の本体のトップレベルの単一名の Assign、または値のある AnnAssign。値は構文だけで決まるリテラルの式に限る: int・float・complex・str・bytes・bool・None の定数、それらのタプル、単項演算（+ - ~ not）と二項演算（算術・ビット）、同時に移す定数のうち先に定義されたものの名前、frozenset((...)) / frozenset({...})（frozenset の名前が m1・m2 のどこでも束縛されていないとき）。AnnAssign の注釈は int・float・complex・str・bytes・bool の名前だけ（その名前が m1・m2 のどこでも束縛されていないとき）。モジュールの名前、属性、呼び出し（frozenset を除く）、添字、内包、lambda、f-string を含む値は attribute_kind_not_supported、A に残る属性を使う値は depends_on_remaining_attribute。", acceptance: ["条件を満たす定数は移り、値の式は書式とコメントを保って B に入る。値が新しい import を必要とすることはない。"]}
 "R-03": {title: "B の作成と追加", text: "m2 がなければ作り、m2 に B がなければ末尾に class B: を作り、B があればその本体の末尾に追加する。移した後の A の本体が空なら pass を置く。", acceptance: ["新規モジュール、既存モジュールの新規クラス、既存クラスの3通りで apply 後に B.X が使える。"]}
 "R-04": {title: "明示的なクラス参照の付け替え", text: "safety_boundary.allow_list の A の参照（A、別名の import、モジュールの属性の連鎖）の .X の読み取りと、A の本体で移す文より後にある素の X の読み取りを B.X に置き換え、参照元に B の import を加える。A の import は除かない（使われなくなっても残す）。B の import は、参照元がモジュールの直下で B を import していればそれを使う。なければ新しく加えるが、その時点で既に読み込まれるモジュールしか実行しない位置に限る（起点規則）。起点のモジュールは、m2 が既存の別モジュールなら m2、m2 が m1 か新規なら m1。参照元のモジュールの直下で起点をパスに持つ最初の import（import 起点[.…]、from 起点[.…] import …、from 親 import 起点の末尾（親がその名前を束縛しないとき））の直後に加える。参照元が m1 で m2 が新規なら、m1 の先頭の import の並びの直後に加える。起点の import がなければ unsupported_destination_class。既存の m2（m1 を含む）から参照元へ変更前の import の辺（実行時・遅延の両方）で到達できれば circular_import。新規の m2 は m1 と同じパッケージかその祖先に置き（違えば unsupported_destination_class）、トップレベルなら標準ライブラリの名前でない。新規の m2 の末尾の名前は listing のどこにも（識別子、属性名、import のパスと別名、文字列定数の単語として）現れない（NAME_CONFLICT）。m1、m2（既存・新規）とそれらの祖先パッケージのモジュール名で、解析するファイル以外のものが import されうる場合（どれかの source folder の同じ位置に、同じ名前のディレクトリ、または同じ名前で拡張子の違うファイルがある。隣の .pyi だけは許す）は NAME_CONFLICT（details.path にその場所）。新規の m2 はクラス B と移す定数だけを持つので、読み込んでも他のモジュールを実行しない。", acceptance: ["全ての参照元で B.X に変わり、A.X が残らず、必要な B の import が加わる。"]}
 "R-05": {title: "定数どうしの順序", text: "移す定数は元の順序のまま B に置く。クラス本体は上から評価されるので、元の順序は常に依存を満たす。後に定義される同名を参照する値（元では大域の名前に解決される）は depends_on_remaining_attribute で拒否する。", acceptance: ["Y = X * 2 を X と一緒に移すと B の中で X が先に定義され、import 時に評価できる。"]}
 "R-06": {title: "継承のあるクラスは扱わない", text: "A にサブクラス（listing 内のどこかで A を基底に持つクラス）があるとき、A がプロジェクト内のクラスを基底に持つとき、既存の B がプロジェクト内のクラスを基底に持つときは、書き換えずに拒否する（CTO 決定 2026-12-17、B 案）。基底は object だけを許す。", acceptance: ["A にサブクラスがあると UNSUPPORTED_TARGET（unsupported_source_class）で、details.classes と details.sites に各サブクラスの定義の path と line が並ぶ。", "A・B がプロジェクト内の基底を持つと unsupported_source_class・unsupported_destination_class で拒否される。"]}
}
failures: {
 "F-01": {title: "対象外の種類は UNSUPPORTED_TARGET で計画なし", text: "メソッド、property、記述子、R-02 の形でない値、型注釈だけの宣言、__ で始まる名前は attribute_kind_not_supported。デコレータ・メタクラス（クラスのキーワード）・object 以外の基底・__slots__・__init_subclass__ 等を持つ A は unsupported_source_class（details.classes と line）。listing の .pyi が A に言及する、または m1・m2 の .pyi があれば stub_file_not_supported。"}
 "F-02": {title: "self・cls・super 経由の参照は拒否", text: "A のメソッドの self.X・cls.X と、A の本体の中の super().X。reason は instance_attribute_access。"}
 "F-03": {title: "文字列・動的な参照は拒否", text: "safety_boundary.allow_list (3) の listing 全体の動的な構文。reason は dynamic_attribute_access。star import・global・walrus は dynamic_name_binding。"}
 "F-04": {title: "許可されない位置の参照は拒否", text: "safety_boundary.allow_list のどの位置にも当てはまらない A の参照・A の別名の束縛・.X の出現は、その地点を site として拒否する。reason は unresolved_attribute_access。A の参照がクラスの基底にあれば（サブクラス）、R-06 の unsupported_source_class。"}
 "F-05": {title: "代入と削除は拒否", text: "受け手を問わず .X への代入・削除（A.X = …、del A.X、obj.X += …）。reason は attribute_reassigned。"}
 "F-06": {title: "依存の不足は拒否", text: "移す定数が A に残る属性を参照する。reason は depends_on_remaining_attribute（details.names に追加すべき名前）。"}
 "F-07": {title: "名前の衝突、移動先の制約、順序、循環は拒否", text: "既存の B が移す名前を束縛する、新しい B の名前が listing のどこかで識別子として現れる、B の import を加えるモジュールが B の名前を識別子としてすでに使うときは NAME_CONFLICT。既存の B がデコレータ・メタクラス・object 以外の基底を持つ、または B の参照が許可された位置以外にあれば unsupported_destination_class（details.sites）。apply 後にモジュールの実行時に未定義になる名前が増えれば definition_order。新しいトップレベルの import が import の閉路を作る、または R-04 の起点規則で既存の m2（m1 を含む）から参照元へ到達できれば circular_import。B の import を新しく加える参照元に起点の import がない、または新規の m2 が m1 のパッケージの外にあれば unsupported_destination_class。新規の m2 の名前が listing のどこかに現れれば NAME_CONFLICT、m1・m2・それらの祖先パッケージのモジュール名を別のディレクトリやファイルが奪いうるときも NAME_CONFLICT。"}
}
refusal_order: {
 title: "拒否の順序と reason の決め方"
 text: "検査は次の段の順に行い、最初に失敗した段の reason を返す。(1) 要求と A の特定・種類（unsupported_source_class）と stub_file_not_supported。(2) 移す属性の形と値（attribute_kind_not_supported、shared_line、depends_on_remaining_attribute）。(3) A のサブクラス（A の参照が基底にある、R-06、unsupported_source_class、各サブクラスを sites に kind subclass）。(4) listing 全体の出現の検査（F-02〜F-05）: 全ての site を集め、各 site は自分の kind を持ち、reason は dynamic_name_binding、dynamic_attribute_access、attribute_reassigned、instance_attribute_access、unresolved_attribute_access の順で最初に現れる kind。(5) B と移動先（F-07 の NAME_CONFLICT と unsupported_destination_class、sites を全て）。(6) 書き換えと適用前の検査（definition_order、circular_import）。"
}
safety_boundary: {
 title: "安全保証の境界（第1段階）"
 guarantees: "listing 内の .py ファイルを、Python の通常の import・名前解決・属性参照として実行したときの挙動について、計画を返すなら apply 後も A.X を読んでいた全ての箇所が同じ値を B.X から読み、他の名前の解決は変わらない。"
 principle: "許可リスト方式（CTO 決定 2026-12-17、A 案）。検査器は listing の全ファイルで、A の名前・A の別名・B の名前・移す名前 X の全ての出現を列挙し、各出現が allow_list のいずれかの位置に一致することを確かめる。一致しない出現は、形を知らないものも含めて、構造上必ず拒否になる（その地点を site として返す）。拒否のリストを足していく作りにはしない。"
 allow_list: "(1) A の参照: m1 の A、または listing のモジュールの直下（関数・if・try の中でない）にある from <mod> import <name> [as a] の a で、再公開の連鎖を含めて A に解決するもの、またはモジュールの直下の import で束縛したモジュールの属性の連鎖で A に解決するもの。その識別子はモジュールの中で他に束縛されていない（引数、代入、def、class、except、match の捕捉、del を含め、1か所でもあれば拒否）。A を解決する import がモジュールの直下以外にあれば拒否。A の参照の位置は「属性の読み取り A.name の受け手」だけで、name が X なら書き換え、X でも dunder でもなければそのまま。他の位置（呼び出し A()、引数、代入の値、戻り値、コンテナ、基底、デコレータ、注釈、isinstance、比較、添字など全て）は拒否。B の参照も同じ定義で、位置は「name が X でも dunder でもない読み取りの受け手」だけ。(2) .X の出現: 読み取りで、受け手が A の参照なら書き換え、受け手がモジュールの直下の import で束縛した名前（またはその属性の連鎖）で、モジュール（listing のモジュール、または listing の外のモジュールや名前）に解決するならそのまま。他の受け手（self、cls、super()、インスタンス、引数、呼び出しの結果、listing 内のクラス、添字など）と、代入・削除は拒否。A の本体の素の X は R-04（A のクラス本体で即時に評価される位置だけ。注釈・型引数など遅延して評価される位置の X と、A のクラス本体で即時に評価される位置の A の参照は拒否）。B のクラス本体のどこかに素の X があれば NAME_CONFLICT。(3) listing 全体で1つでもあれば拒否する構文: star import、global、walrus（dynamic_name_binding）。vars・dir・__dict__・eval・exec・compile・__import__・import_module・globals・locals・attrgetter・methodcaller・getattr_static・getmembers・getmembers_static・__getattribute__ の名前または属性。getattr・hasattr・setattr・delattr の、呼び出しの関数以外の位置での出現と、第2引数が X 以外の文字列定数でない呼び出し。X に一致するか .X を単語として含む文字列定数（docstring を含む）。match のクラスパターンのキーワード X（以上 dynamic_attribute_access）。加えて、__getattr__・__setattr__・__delattr__・__dir__・__globals__・__builtins__・__match_args__・__annotations__・__annotate__・classify_class_attrs・get_annotations・get_type_hints・Formatter・vformat の名前または属性（compile は名前だけ）、受け手が文字列定数でない format・format_map の属性、docstring 以外で X を単語として含む文字列定数、A・B とその別名の識別子や上の名前（getattr 系を含む）に一致する文字列定数（モジュール直下の __all__ の値を除く）も dynamic_attribute_access。(4) 新しい B の名前は listing のどこにも識別子（属性名、import の名前を含む）として現れない（NAME_CONFLICT）。新規の m2 の名前も同じ（R-04）。B の import を加えるモジュールでは B の名前が識別子として現れない。"
 out_of_scope: ["listing の外のコード（site-packages、生成コード、listing から除外したファイル）と、.py 以外のファイル（.pyi は F-01 で拒否）からの参照", "プロセス全体の内省（gc、sys.modules、__subclasses__、フレーム、inspect でのスタックの取得）", "builtins モジュールへの代入など、インタプリタ全体の状態の書き換え", "新しく作るファイルのファイルシステムを通した発見（pkgutil.iter_modules、os.listdir、importlib.resources など）と、listing の外のコードが同じ名前のモジュールを import すること"]
 review_rule: "P1 は、検査器が受け入れる入力（計画が返る入力）で、apply 後に A.X を読んでいた箇所の値や他の名前の解決が変わる、import が失敗する、などの誤った書き換えを示すものに限る。偽の拒否、allow_list の狭さ、範囲外の経路は P1 にしない（P2・P3）。"
}
constraints: ["対象に書かず、影で計画し、既存の計画保存・hash 検査・boundary・leftover の検査を使う。", "疑わしければ拒否する（偽の拒否は許し、誤った書き換えは許さない）。拒否は理由と全ての site を details に並べる。"]
decisions: [
 "move-symbol を拡張せず別の操作にする。引数（--class、複数の --symbol）と拒否の規則が違うため。",
 "CTO 決定（2026-12-17）: 第1段階を仕様どおり実装する。",
 "CTO 決定（2026-12-17）: self.X・cls.X は第1段階では書き換えず、F-02 のとおり全ての site を示して拒否する。",
 "CTO 決定（2026-12-17）: 旧名を A に別名で残すモードは第1段階に入れない。",
 "CTO 決定（2026-12-17、回復の失敗後）: A 案。拒否リストをやめ、safety_boundary の許可リスト方式にする。値はリテラルの式、A・B の参照は .name の読み取りだけ、動的な構文を持つ listing は拒否。次のキャンペーンでも受け入れた入力の誤った書き換えの P1 が出れば第1段階を止める（C 案）。",
 "CTO 決定（2026-12-17、収束エスカレーション後）: B 案。安全保証の境界を safety_boundary の1節に定め、A にサブクラスがある場合と A・B にプロジェクト内の基底がある場合も拒否する（R-06）。サブクラス・基底への対応は後続の候補。",
 "CTO 決定（2026-12-17、許可リスト版の仕様レビューの収束エスカレーション後）: 起点規則を採る。参照元がまだ import していない既存の別モジュールの m2 は第1段階では拒否する（偽の拒否であり P1 ではない）。依頼の形（リテラル定数の設定クラスを同じパッケージの新規モジュールの新しいクラスへ分け、他のパッケージから参照される）を受け入れることを T-13 で示す。二回目の仕様レビュー系列が P1 で終われば第1段階を止める（C 案）、iss-00058 のヒントは残す。",
 "C 案を適用（2026-12-17）: 二回目の系列の round 4 で、受け入れた入力の誤った書き換えの P1 を確認した（再入の実行: B の束縛より前の import や基底クラスの __init_subclass__ が読み込み中に書き換え地点の関数を呼ぶと、変更後は B が未定義で NameError。m2 が m1 の場合と、参照元が既存の B の import を再利用する場合で再現）。第1段階を止め、PR にしない。作業はブランチ chemitaro/iss-00059-move-attribute の bf69050 に保存。iss-00058 のヒントは残す。",
]
followups: [
 "再入の実行への対応: B の束縛より前に、読み込み中に他のコードを実行しうる文（import、基底を持つ class 文、デコレータなど）があるとき、その後に書き換え地点が実行されうるなら definition_order とする（または B の束縛を A の直後に置く）。",
 "値がモジュールの名前や呼び出しを使う定数、A・B を値として使うコード、動的な構文を持つ listing への対応（許可リストの拡張）。",
 "不要になった A の import の除去。",
 "self.X・cls.X を B.X に書き換える（A の階層に上書き・代入・__getattr__ がないと証明できる場合）。",
 "A に旧名を別名（X = B.X）で残すモード。動的参照を安全にできるが、移行が完了しない。",
 "A のサブクラス経由の参照 S.X の付け替えと、A・B がプロジェクト内の基底を持つ場合への対応（S から A までに上書き・代入・メタクラス・__getattr__・__slots__・__init_subclass__ がないと証明できる場合）。",
]
