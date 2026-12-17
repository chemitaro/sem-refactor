package spec
design: {
 "D-01": {title: "symbol の検査", satisfies: ["R-01", "R-02", "F-01"], text: "validate_move_symbol は2部までの点付きの識別子を受け、移動元を読んだ後、2部なら持ち主のクラスの本体の束縛を調べ、なければ INVALID_REQUEST。素の名前は _selected_statement で見つからないときだけクラスの本体を調べる。"}
 "D-02": {title: "案内", satisfies: ["R-03"], text: "REASON_HINTS に move-symbol の class_attribute_not_supported を足す。"}
}
