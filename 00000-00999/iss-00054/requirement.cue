package spec
schema: "specdock/v1"
assurance: {level: "standard", reason: "Python の移動計画内に限定し、適用前に合成入力と差分で検証できる"}
purpose: "Python move-symbol が通常の import を future 文より前に挿入し、読み込めないファイルを作る問題を防ぐ。"
requirements: {
 "R-01": {title: "ヘッダーの保持", acceptance: ["変更する移動元・移動先・参照元で、先頭コメントとモジュール docstring の後に既存の future 文を保ち、追加 import はその後に置く。"]}
 "R-02": {title: "計画前の構文検査", acceptance: ["新規作成も含め変更する全 Python ファイルの最終内容を実行せず検査する。変更しないファイルはこの検査の対象外。"]}
 "R-03": {title: "型専用依存の維持", acceptance: ["移動定義が参照する TYPE_CHECKING 内だけの import は、移動先でも同じ依存先から型検査時だけ読み込み、別名と相対参照の意味を保つ。移動元からの実行時 import に変えない。文字列でない型専用名の注釈には移動先でも future annotations を適用する。型専用名が曖昧または衝突する場合は UNSUPPORTED_TARGET で対象パスと理由を返す。"]}
 "R-04": {title: "追加した実行時 import の検査", acceptance: ["変更ファイルの追加 from import がプロジェクト内で実行時に定義も再公開もされない名前を指すなら、ファイル、行、参照先と名前を示し計画を拒否。型専用の定義は実行時の公開とみなさない。"]}
}
failures: {"F-01": {title: "構文違反は future 文の位置違反を含め、相対パス、取得できる行番号と理由を示して計画を拒否し、対象を変更しない。"}}
constraints: ["合成入力のみ。既存の安全検査、文字コード、コメントを保つ。"]
excludes: ["他の操作、実行時の正しさの一般保証、マージ"]
