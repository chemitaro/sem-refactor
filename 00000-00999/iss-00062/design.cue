package spec
design: {
	"D-01": {title: "案内", satisfies: ["R-01", "R-02", "F-01"], text: "backend.py の REASON_HINTS[\"move-symbol\"] に source_not_in_package と destination_not_in_package を足す。check_listing は source_not_in_package のとき details に import_root（package_chain のうち __init__.py のない最も深いディレクトリ）を足す。拒否の条件は変えない。"}
	"D-02": {title: "回避策の結合テストと文書", satisfies: ["R-03", "R-04"], text: "CLI の結合テストで拒否の hint と、--source-root を足したときの成功を確かめる。README と reference を更新する。"}
}
