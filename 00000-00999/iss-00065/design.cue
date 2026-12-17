package spec
design: {
	"D-01": {title: "パッチの適用", satisfies: ["R-01"], text: "operations.rename_symbol と move_symbol の operate で、open_project を annotated_arguments(originals) の中で使う（move_file と同じ）。originals は operate の最初に読んだ作業用の写しの Python ファイル（パスから内容）。engine.annotated_arguments の docstring を全操作向けに直す。"}
	"D-02": {title: "失敗の収集", satisfies: ["R-02", "F-01"], text: "annotated_arguments の calculate_regions は、MismatchedTokenError を捕まえたら、annotated_arguments に渡された originals（操作を始める前の .py ファイル）を path 順に decode_source で読み、patchedast.patch_ast(ast.parse(source), source) が MismatchedTokenError になるものを (path, line, column, message) で集める。1件以上なら BackendError(UNSUPPORTED_TARGET, reason=engine_cannot_parse, path/line/column=最初, files=一覧)。構文エラーで ast.parse できないファイルは集めない（別の検査が扱う）。0件なら従来の ENGINE_ERROR。"}
	"D-03": {title: "案内と文書", satisfies: ["R-03", "R-02"], text: "REASON_HINTS の rename-symbol・move-symbol・move-file に engine_cannot_parse を足す。README と reference を更新する。"}
}
compatibility: "move-file で戻り値の注釈などの別の不一致が起きたときの応答が ENGINE_ERROR（exit 4）から UNSUPPORTED_TARGET に変わる。既存のテスト test_move_reports_unmatched_token_without_plan の期待値を改める。非 NFKC の名前の move-symbol も ENGINE_ERROR から engine_cannot_parse に変わり、test_move_symbol_reports_rope_failure_on_non_nfkc_spelling の MismatchedTokenError の2例の期待値を改める。"
