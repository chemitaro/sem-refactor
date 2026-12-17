package spec
current: "Python バックエンドは move-symbol（トップレベル）と rename-symbol（Class.member を Rope の出現検索で）を持つ。move-symbol は SymbolMove の影での検査（import の付け替え、循環、leftover）を持つ。"
target: "move-attribute が新しい backend 操作として、Rope の出現検索と AST の全数照合で参照を分類し、全てを付け替えられるときだけ ChangePlan を返す。"
design: {
 "D-01": {title: "CLI と protocol", satisfies: ["R-01"], text: "cli.py に move-attribute（--from、--symbol を複数、--to、--class）。operations.py に operation を追加し、Python のみ。TypeScript は UNSUPPORTED_TARGET。計画の保存と apply は既存のまま。"}
 "D-02": {title: "選択と種類の判定", satisfies: ["R-02", "F-01", "F-06"], text: "新しいモジュール moveattribute.py。A と B を AST で特定し、各 X の文の形、値の式の名前、A のデコレータ・メタクラス・基底・__slots__ を判定する。値が参照する A の残る属性は depends_on_remaining_attribute。"}
 "D-03": {title: "参照の分類（中心）", satisfies: ["R-04", "R-06", "F-02", "F-03", "F-04", "F-05"], text: "listing の全 .py を解析し、各 X について AST の全ての Attribute(attr=X)、A の本体の Name(X)、文字列定数、getattr 系と内省の呼び出し、__dict__、match のクラスパターンを、Python のスコープ規則（関数・内包・クラス本体）で集める。受け手は import の束縛を辿って解決する（Rope の推論は使わない。実装の判断: 証明できない出現は推論の有無によらず拒否するので、決定的な AST の解決で足りる）。各 site を explicit（受け手が import 解決で A、または証明済みのサブクラス）、self/cls/instance、dynamic、assignment、unrelated（受け手が A の系統外のクラス・モジュールに解決）、unknown に分ける。explicit と unrelated だけなら続行、それ以外は理由ごとに拒否し全 site を返す。"}
 "D-04": {title: "書き換えと import", satisfies: ["R-03", "R-04", "F-07"], text: "explicit の site の受け手の式を B の参照に置き換え、各ファイルに B の import を加え、A の import が不要になれば除く。既存の move-symbol の import の描画・整形・循環の検査（_cycle_line、check_result）を共通化して使う。m2・B の作成は move-symbol の新規ファイル作成と同じ経路。"}
 "D-05": {title: "B への配置と順序", satisfies: ["R-03", "R-05"], text: "移す文を元のテキスト（前のコメントを含む）のまま、インデントを B に合わせて末尾に置く。移す定数間の参照でトポロジカル順に並べ、元の順を安定に保つ。値が使う m1 の import と定義は move-symbol と同じ規則で m2 に import する。"}
 "D-06": {title: "適用前の検査", satisfies: ["R-01", "F-04"], text: "影で apply 後の全ファイルを解析し、A.X・S.X の残り、新規の構文エラー、循環を調べる。leftover_patterns に A.X を入れる。"}
}
compatibility: "新しい操作の追加のみ。move-symbol の挙動は変えない（iss-00058 の拒否の hint で move-attribute を案内する）。"
risks: ["Rope の型推論の漏れ。AST の全数照合で漏れを unknown として拒否に倒すので、誤書き換えではなく偽の拒否になる。", "LIMIT のような一般的な名前は無関係の .LIMIT が多く、unrelated を証明できず拒否が増える。", "値の評価の時点が m1 の import から m2 の import に移る（呼び出しを含む値の副作用の順序）。"]
