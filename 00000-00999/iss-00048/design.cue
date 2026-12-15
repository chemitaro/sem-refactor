package spec
current: "Rope 1.16.0 の _arg は名前までしか進まず、既定値の区切り探索が注釈中の = を拾う。後段で関数の閉じ括弧を二重に要求する。"
design: {
 "D-01": {title: "Rope の位置補正", satisfies: ["R-01","R-02","F-01"], text: "配布依存を既存 lock の 1.16.0 に固定し、実行時にも move-file で版と必要な内部 API を確認。不一致は UNSUPPORTED_ENGINE。単一要求の Python バックエンドで shadow の移動中だけ patchedast の引数走査を差し替え、例外時にも戻す。注釈付き ast.arg の正確な終端まで Rope の AtomicNode と ASTLinesAdapter で消費する。名前だけだった従来と同じく注釈内部の個別 region 新設は不要。式のテキスト検索やソース加工を避け、既定値は通常の AST 走査に任せる。必要な場合だけ引数列の列挙を補い、位置専用・キーワード専用の引数を混同しない。"}
 "D-02": {title: "失敗を伝える", satisfies: ["F-01","R-02"], text: "Rope の解析対象リソースから相対パスを取得し、トークン不一致の位置（1始まりの行、0始まりの文字列列）とともに BackendError の details で伝える。原因位置とは断定しない。版違いに位置は付けない。失敗を成功にせず既存の計画破棄に委ねる。"}
}
