package spec
schema: "specdock/v1"
assurance: {level: "light", reason: "当面はエラーの明示と仕様化のみで、適用前に計画で確認できる"}
purpose: "利用者（設定クラスの分割）がクラス属性の定数を別クラスへ移したい。今は INVALID_REQUEST または SYMBOL_NOT_FOUND で理由が分からない。まず拒否を明示し、次に移動の操作を仕様化する。"
requirements: {
 "R-01": {title: "クラス属性の指定を理由付きで拒否する"}
 "R-02": {title: "クラス属性の定数を別クラスへ移す操作の仕様と規模の見積もり"}
}
