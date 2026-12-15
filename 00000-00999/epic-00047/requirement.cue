package spec
schema: "specdock/v1"
assurance: {level: "standard", reason: "Python の移動計画に限定し、適用前に差分を確認でき、既存の安全検査と復旧手段を保つ"}
purpose: "Python move-file が、参照元にキーワード引数のある引数注釈と既定値が共存しても、正しい範囲で解析・移動できるようにする。"
requirements: {
 "R-01": {title: "注釈と既定値の位置を保つ", acceptance: ["def f の引数が x: H('y') = None、x: H(k='y')、x: H(k='y') = None の3例で解析に成功し、既定値がある場合は外側の None がその範囲になる", "非ASCII、括弧、文字列中の # や =、コメント、入れ子の async def でも正しい位置を保つ"]}
 "R-02": {title: "参照元を含む移動", acceptance: ["合成した Annotated[str | None, Header(alias='Authorization')] = None を含む参照元で preview が成功し対象は不変、apply 後は指定した移動と import の更新以外は全バイト一致"]}
}
failures: {
 "F-01": {title: "Rope の版違いでは補正せず停止。解析中の MismatchedTokenError では ENGINE_ERROR と失敗したファイルの相対パス、走査停止行と列を返し、計画保存も対象変更もしない"}
}
constraints: ["合成入力のみ。対象や依存のソースを書き換えず、解析と安全検査を省かない。上流への公開は行わない。"]
excludes: ["Rope 全体の構文対応拡張、他の操作の解析変更、マージ"]
