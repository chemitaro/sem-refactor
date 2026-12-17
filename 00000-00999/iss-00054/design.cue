package spec
current: "移動先だけにあるヘッダー復元は文の文字列一致に依存する。ast.parse だけでは future 文の位置違反を検出できない。"
design: {
 "D-01": {title: "影のファイルで先頭を整える", satisfies: ["R-01"], text: "Rope 後、変更した各モジュールの AST と元のヘッダーを照合する。絶対 import の future 文を通常の import と区別し、先頭コメント、docstring、複数行の文を保って順序を復元する。参照元には不要な空白整形を行わない。"}
 "D-02": {title: "最終バイト列の検査", satisfies: ["R-02","F-01"], text: "move-symbol の結果検査で元と異なる .py と .pyi の全てを compile の exec モード、dont_inherit=True で検査し、実行しない。SyntaxError を既存の UNSUPPORTED_SYNTAX に変換し、計画の保存前に止める。"}
 "D-03": {title: "型専用依存の移送", satisfies: ["R-03"], text: "移動前 AST の TYPE_CHECKING と typing.TYPE_CHECKING を調べる。移動定義が使う型専用名について Rope が生成する実行時 import を除き、元の import 先を解決してガード内に置く。既存の型用 import を再利用し、衝突・曖昧な場合は拒否。移動定義の注釈が型専用名を直接参照する場合、既存・新規の移動先とも future annotations を先頭に保ち、不足なら追加する。これは Rope が移動元から同文を引き継ぐ挙動に合わせるもので、既存の注釈にも作用する。文字列注釈だけなら追加は不要。"}
 "D-04": {title: "実行時の名前解決", satisfies: ["R-04"], text: "最終 AST から型ガードを除外し、新規の実行時 import を元との差で識別。ローカル定義、再公開、パッケージのサブモジュールを照合し、欠落なら UNSUPPORTED_TARGET。対象コードを実行しない静的検査とし、対象外の外部ライブラリや動的生成の完全な解決は保証しない。通常の条件分岐や例外分岐で定義され得る名前は許可する。星印や __getattr__ だけで静的に定義を確認できない場合は拒否。"}
}
