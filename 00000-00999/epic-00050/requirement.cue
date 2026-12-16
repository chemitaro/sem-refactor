package spec
schema: "specdock/v1"
assurance: {level: "standard", reason: "Python の移動計画に限定し、適用前に差分と合成入力で確認できる"}
purpose: "親クラスを定義するモジュールへの Python move-symbol を安全に行う。"
requirements: {
 "R-01": {title: "親の後で子を定義", acceptance: ["直接 import した親のモジュールへ子を移す。preview は対象を変更せず、apply 後の参照元から正しい継承関係で読み込める。自己 import は残さない。"]}
 "R-02": {title: "一方向の依存を許す", acceptance: ["移動元に親への依存と他の名前を載せた __all__ が残っても、移動定義が必要としない公開名や __all__ を移動先に持ち込まない。移動元が移動先を import するだけの場合は成功する。"]}
}
failures: {"F-01": {title: "真の新規双方向依存は UNSUPPORTED_TARGET の circular_import で計画なし。移動対象が __all__ にあるときの listed_in_all も維持する。"}}
constraints: ["合成データのみ。対象に書かず影で計画し、既存の安全検査を維持する。"]
excludes: ["任意の動的依存の解決、間接循環の一般検出、マージ"]
