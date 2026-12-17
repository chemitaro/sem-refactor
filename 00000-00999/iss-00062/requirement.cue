package spec
schema: "specdock/v1"
assurance: {level: "light", reason: "拒否の案内文の追加と文書のみで、計画の出力は変えない"}
purpose: "__init__.py のないディレクトリ（pytest のテストのディレクトリなど）にある移動元からの move-symbol の拒否で、理由と回避策を案内する。"
background: "移動元のディレクトリに __init__.py がないと UNSUPPORTED_TARGET（source_not_in_package）になるが、hint は汎用の文だけだった。"
requirements: {
	"R-01": {title: "move-symbol の source_not_in_package の案内", text: "拒否の details に、従来の path（source folder から下って最初の __init__.py のないディレクトリ）に加えて import_root（移動元のモジュールに最も近い、__init__.py のないディレクトリ。pytest の prepend モードの basedir に当たり、移動元はそこから下が通常のパッケージである）を入れる。error.hint は、__init__.py のないディレクトリのモジュールは import の名前が実行のしかた（pytest の rootdir と import mode、sys.path）で変わり、安全に決められないので拒否することと、回避策（そのディレクトリのモジュールを import_root からの名前で import する構成、たとえば pytest の既定の prepend モードなら、既存の source root に加えて details.import_root を --source-root に渡す。--source-root を渡すと既定の source root は置き換わるので、既存のものも並べる。通常のパッケージにするなら __init__.py を足す）を示す。"}
	"R-02": {title: "move-symbol の destination_not_in_package の案内", text: "error.hint は __init__.py を足すか、パッケージの中の移動先を選ぶよう案内する。"}
	"R-03": {title: "回避策が通ること", text: "details.import_root を --source-root に足すと、移動と、import_root からの名前による import の書き換えが成功する。__init__.py のないディレクトリが複数並ぶ場合（app/tests と app/tests/unit の両方にない）も、import_root は移動元のディレクトリを指し、回避策が通る。"}
	"R-04": {title: "文書", text: "README と docs/reference.md の move-symbol の理由の表に記載する。"}
}
failures: {"F-01": {title: "__init__.py のないディレクトリの移動元は、従来どおり拒否する（計画は作らない）。"}}
decisions: [
	"自動での対応はしない。pytest の import の名前は rootdir、import mode（prepend、append、importlib）、conftest、pythonpath の設定で変わり、名前空間パッケージとしても import できるため、ファイルの配置だけからは安全に決められない。「何も移動元を import していない」場合でも、移動するシンボルが移動元の名前を使うと移動先に移動元からの import が要り、その名前が決まらない。最小で安全な振る舞いとして、拒否を保ち、理由と回避策を案内する。",
	"回避策は実験で確かめた：app を source root とする対象で、app/tests/unit（__init__.py なし）の test_x.py から app/pkg/dest.py へ移すと拒否され、--source-root app --source-root app/tests/unit を渡すと成功し、同じディレクトリの `from test_x import test_b` も `from pkg.dest import test_b` に書き換わった。",
]
