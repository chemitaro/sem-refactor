package spec
schema: "specdock/v1"
assurance: {level: "standard", reason: "エンジンの失敗を明示の拒否に変え、rename と move-symbol の解析の経路を変える"}
purpose: "Python の rename-symbol と move-symbol が、注釈に = を含み既定値を持つ引数（FastAPI の `authorization: Annotated[str | None, Header(alias=\"Authorization\")] = None` など）で Rope の MismatchedTokenError による ENGINE_ERROR にならないようにし、なお Rope が解析できないファイルがあれば、すべてのファイルと位置を挙げて UNSUPPORTED_TARGET で拒否する。"
background: "利用者の rename-symbol が ENGINE_ERROR（Token <:> at (39, 85) cannot be matched）で止まり、Rope 単体で5ファイルが同じ例外になった。最小の再現：`async def f(authorization: Annotated[str | None, Header(alias=\"Authorization\")] = None) -> X:`。Rope 1.16 の patchedast の _arg は注釈を読まずに名前だけを消費し、既定値の前の = を名前の後ろから探すため、注釈の中の alias= に当たって位置がずれる。move-file はこの問題を annotated_arguments（注釈付きの引数を AtomicNode で丸ごと消費する）で既に避けているが、rename-symbol と move-symbol はこの修正を使っていない。"
requirements: {
	"R-01": {
		title: "注釈に = を含む引数のある対象で rename と move-symbol が成功する"
		text:  "rename-symbol と move-symbol の Rope の解析でも、move-file と同じ annotated_arguments を有効にする。"
		acceptance: [
			"注釈に `Header(alias=\"Authorization\")` を含み既定値を持つ引数と、`= Depends(...)  # ruff: ignore[...]` の引数を持つ入れ子の async 関数で、注釈に現れる名前の rename-symbol が成功し、注釈の中の参照も書き換わる",
			"同じ形の関数を含むファイルがある対象で move-symbol が成功する",
		]
	}
	"R-02": {
		title: "Rope が解析できないファイルをすべて挙げて拒否する"
		text:  "Rope の解析が MismatchedTokenError で止まったら、操作を始める前の対象の Python ファイル（.py と .pyi。作業用の写しに書き換えや移動を加える前の内容とパス）のうち、Rope が解析できないもの（同じパッチの下で patchedast が失敗するもの。関数やクラスの名前が NFKC 正規化で変わる綴りのファイルも含む）をすべて集め、UNSUPPORTED_TARGET（reason=engine_cannot_parse）で拒否する。details は path・line・column（最初のファイル）と files（path・line・column・message の一覧、パス順）。計画は作らない。rename-symbol、move-symbol、move-file のどれでも同じ。"
		acceptance: [
			"Rope が解析できない構文（戻り値の注釈の `H(k=\":\")` など）を2ファイルに置くと、両方が元のパスと元の行・列で files に挙がる（move-symbol が同じファイルの import を分割する場合も、元の位置）",
			"非 NFKC の綴りの関数・クラスの名前（`def ｖａｌｕｅ`）を持つ移動元は、engine_cannot_parse で拒否され、その位置が files に挙がる（従来の ENGINE_ERROR から変わる）",
			"error.hint は、Rope が解析できない構文の位置を直すか手で変更するよう案内する",
		]
	}
	"R-03": {
		title: "文書"
		text:  "README と docs/reference.md に engine_cannot_parse を書く。"
		acceptance: ["README と reference に記載がある"]
	}
}
failures: {
	"F-01": {title: "集めた結果、どのファイルも単独では失敗しない（解析の失敗が別の原因による）ときは、従来どおり ENGINE_ERROR（exception=MismatchedTokenError）を返す。"}
}
decisions: [
	"解析できないファイルの収集は、Rope が失敗したときだけ行う（成功する通常の経路の費用を増やさない）。",
	"すべての Python ファイルを調べる。Rope がそのファイルを読むかは操作と名前で変わるため、利用者が一度に直せるよう全部を挙げる。",
]
