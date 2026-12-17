package spec
current: "_import_comments は開き括弧のコメント（opening）と名前ごとのコメントを分類し、_apply_import_rewrites は opening を先頭の文だけに付ける。文の終わりの後のコメント（suffix）は置き換える範囲の外にあり、最後の文の後にだけ残る。"
design: {
	"D-01": {
		title:     "文全体のコメントの分類と写し"
		satisfies: ["R-01", "R-02", "R-03", "R-05"]
		text:      "_apply_import_rewrites で、分割して2文以上を出すとき、文の終わりの後の同じ行のコメント（suffix）を置き換える範囲に含め、trailing として保持する。opening と trailing をすべての文に渡す。_render_import は opening か名前ごとのコメントがあれば括弧付きで、opening を開き括弧の後に、trailing を閉じ括弧（または1行の文）の後に付ける。名前ごとの分類と拒否の規則は変えない。"
	}
	"D-02": {
		title:     "コメントの消失の検査"
		satisfies: ["R-04", "F-01"]
		text:      "新しい src/sem_refactor/backends/python/comments.py の removed_comments(before, after, pooled) が、tokenize でコメントを集め、変更したファイルごと（pooled のパスと片方にしかないパスはまとめて）元の多重集合から消えたコメントを COMMENT_REMOVED の警告にする。字句解析できないファイルは比べない（構文の検査は既存の処理が行う）。move_symbol と move_file の operate の終わりで呼び、既存の警告に足す。"
	}
	"D-03": {
		title:     "文書"
		satisfies: ["R-06"]
		text:      "README の Python の制約と docs/reference.md の警告の表を更新する。"
	}
}
risks: ["コメントの文字列が同じ別のコメントが増えると、消失を隠しうる（ファイルごとに比べて範囲を狭める）。"]
