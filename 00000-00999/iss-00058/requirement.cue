package spec
schema: "specdock/v1"
assurance: {level: "light", reason: "エラーの種類と案内の変更のみで、書き込みはしない"}
purpose: "Python move-symbol の --symbol がクラス属性を指すとき、INVALID_REQUEST や SYMBOL_NOT_FOUND ではなく、持ち主のクラスを名指しする UNSUPPORTED_TARGET を返す。"
requirements: {
 "R-01": {title: "Class.attr の拒否", text: "移動元のトップレベルのクラスの本体に attr の束縛があれば UNSUPPORTED_TARGET、reason=class_attribute_not_supported、details に path・symbol・classes・line。"}
 "R-02": {title: "トップレベルにない素の名前の拒否", text: "トップレベルに束縛がなく、いずれかのトップレベルのクラスの本体にだけ束縛があれば、同じ拒否。classes に持ち主をすべて並べる。"}
 "R-03": {title: "理由ごとの案内", text: "error.hint は手で移すよう案内する。README・reference・Skill に記載する。"}
}
failures: {"F-01": {title: "それ以外の点付きの名前は従来どおり INVALID_REQUEST（field=symbol）、見つからない名前は SYMBOL_NOT_FOUND。"}}
excludes: ["クラス属性の移動そのもの（iss-00059）", "TypeScript"]
