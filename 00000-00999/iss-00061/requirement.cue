package spec
schema: "specdock/v1"
assurance: {level: "standard", reason: "利用者のコードの抑止コメントを黙って失う誤りの修正で、計画の出力が変わる"}
purpose: "Python move-symbol が import 文を分割・作成・削除するとき、元の文にあったコメントを黙って失わない。"
background: "関数内の複数名の import（開き括弧の行に # ruff: ignore[import-outside-top-level]）から1名を移すと、コメントは元の文にだけ残り、新しい文には付かなかった。計画は ok=true、warnings=[] で、ruff が新しい文を指摘した（PR #56 の開き括弧のコメントを先頭の文だけに残す規則による）。"
includes: ["move-symbol の import の分割（rewrite_imports）と TYPE_CHECKING の統合（merge_imports）", "Rope が move-symbol と move-file で書き換えた import を含む、変更したファイル全体のコメントの検査"]
excludes: ["TypeScript のバックエンド（調査の結果だけを報告に記録する）", "rename-symbol（import 文を作らない）"]
requirements: {
	"R-01": {
		title: "文全体のコメントを分割後のすべての文に写す"
		text:  "文全体のコメントは、開き括弧の後で最初の名前より前にあるコメント、閉じ括弧の後（文の終わりの後）の同じ行のコメント（1行の import の末尾のコメントを含む）。分割で生まれるすべての文に、同じ位置の種類（開き括弧の後、または文の末尾）で付ける。抑止コメント（# noqa、# ruff: ignore[...]、# type: ignore、# pyright: ignore など）もこの位置にあれば同じに扱う。"
		acceptance: [
			"開き括弧の行に # ruff: ignore[import-outside-top-level] がある関数内の複数名の import から1名を移すと、残る文と新しい文の両方の開き括弧の行に同じコメントが付く",
			"`from .a import keep, value  # noqa: F401` から value を移すと、残る文と新しい文の両方の末尾に # noqa: F401 が付く",
			"`)  # c` の閉じ括弧の後のコメントも、分割後のすべての文の末尾に付く",
		]
	}
	"R-02": {
		title: "名前ごとのコメントは従来どおりその名前に付ける"
		text:  "名前がその行の唯一の名前で、コメントがその名前の後にあり、文がその行で終わらないとき、コメントはその名前のもの（PR #56 の規則）。"
		acceptance: ["名前ごとのコメントだけを持つ既存のテストの例が変わらず通る。開き括弧または閉じ括弧の後のコメントを先頭または最後の文だけに残すことを期待していた既存の例（test_rewrite_keeps_each_name_trailing_comment の `# isort: skip` と `# noqa: I001` の2例、test_rewrite_splits_aliases_preserving_other_names_and_indent の `# retain`）は、R-01 に合わせて期待値を改める"]
	}
	"R-03": {
		title: "どちらにも分類できないコメントがあれば拒否する"
		text:  "単独の行のコメント、複数の名前が並ぶ行のコメントなど、文全体とも名前ごととも決められないコメントを含む import を分割する必要があれば、UNSUPPORTED_TARGET（import_not_rewritable）で拒否する（従来どおり）。"
		acceptance: ["拒否の既存のテストが通る"]
	}
	"R-04": {
		title: "変更したファイルからコメントが消えたら警告する"
		text:  "move-symbol と move-file の計画で、変更したファイルの元のコメントが変更後に見つからなければ、警告 COMMENT_REMOVED（path と消えたコメントの文字列）を計画に入れる。比較は、両方にあるファイルはファイルごと、move-symbol の移動元と移動先、および移動・作成・削除されたファイルはまとめて、コメントの文字列の多重集合で行う。"
		acceptance: [
			"Rope が import を作り直してコメントを落とす move-file の計画に COMMENT_REMOVED が出る",
			"移動先にあった移動元からの import（コメント付き）が不要になって消えると、COMMENT_REMOVED が出る",
			"コメントが保たれる、または写される計画では COMMENT_REMOVED が出ない",
		]
	}
	"R-05": {
		title: "一般の不変条件のテスト"
		text:  "import の分割の多様な形について、書き換え前のコメントがすべて書き換え後の文に残るか、拒否されることを、まとめて確かめるテストを持つ。"
		acceptance: ["形を列挙したテストが、各形でコメントの保存または拒否を確かめる"]
	}
	"R-06": {
		title: "文書"
		text:  "README と docs/reference.md に、文全体のコメントを写す規則と COMMENT_REMOVED を書く。"
		acceptance: ["README と reference に記載がある"]
	}
}
failures: {
	"F-01": {title: "コメントを含む import を TYPE_CHECKING の統合で書き換える必要があるときは、従来どおり import_not_rewritable で拒否する（末尾のコメントは置き換えた文の後に残る）。"}
}
decisions: [
	"閉じ括弧の後のコメントは、直前の名前と同じ行でも文全体のものとして扱う（文の終わりの後にあるため）。分割で複数の文に写るのは無害で、消えるより安全。",
	"名前の行にある抑止コメントは、PR #56 の契約どおり名前ごとのコメントとして扱う（ruff の import-outside-top-level などは文の先頭の行で判定され、名前の行の抑止は名前ごとの規則を指すため）。",
	"消失の検査は拒否ではなく警告にする。Rope が使われていない import を消すことは既存の IMPORT_REMOVED で警告しており、それに付くコメントの消失も同じ扱いにする。",
]
