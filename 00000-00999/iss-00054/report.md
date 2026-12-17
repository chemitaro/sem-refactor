---
種別: レポート（Issue）
ID: "iss-00054"
関連GitHub: ["#54"]
最終更新: "2026-12-17"
依存: ["requirement.cue", "design.cue", "plan.cue"]
---

# Python move-symbol の適用前検査

## 結果

5件を合成入力で再現し、[PR #55](https://github.com/chemitaro/sem-refactor/pull/55) にまとめた。基点 7a40be6、型依存と構文 bf5ae48、同一 import の統合と定義順 0054def。記録は SpecDock のみに保存。マージとインストールの更新は未実施。

## 検証

Python は E2E 込みで 1214 件合格。大文字小文字を区別しない環境で 2 件スキップ。TypeScript 173 件合格。[CI 49963630730](https://github.com/chemitaro/sem-refactor/actions/runs/49963630730) の初回は Ubuntu・macOS の Python 3.11 と 3.14、および両 OS の E2E の計 6 ジョブすべてが成功した。マージ可否は READY。外部 CheckRun は監視対象外。

## 最終品質ゲート合格
開始 7a40be60a84a320e8dbf194c2cc785fc33f4036a
合格 0054def29b1e967d0b697129f37b1cb8ae2237d2（追加の記録専用コミットなし）
- 主審 anthropic claude-opus-5-5 medium subscription。attempts/01/review.json、review.meta.json、review.check.json。coverage_complete、P0/P1 なし。
- 追加 Gemini は queue_timeout。期限後の回答は個別に追跡する。secondary は計画なし。
- 全試験 attempts/01/tests/manifest.json、manifest.check.json 合格。
- P2 入れ子の内包表記、P3 パッケージ初期化時の __path__ で安全側の誤拒否があり得る。
- SEM_REFACTOR_E2E=1 uv run --locked pytest -q → 0
- cd backends/typescript && npm exec --yes --package=pnpm@10.34.5 -- pnpm run check → 0
- uv run ruff check → 0
- uv run ruff format --check → 0
- uv run pyright → 0
- git diff --check 7a40be6 HEAD → 0


## 実装と審査の履歴

### レビュー記録
仕様初回の主審は P1 1 件 P2 2 件、この時点では未合格。
### ベースライン
7a40be60a84a320e8dbf194c2cc785fc33f4036a Python E2E 込み 1145 passed, 2 skipped、TS 173 passed、ruff check/format、pyright、git diff --check 成功。詳細は .workbench/future/baseline.log。
Gemini 初回は送信済み STALLED。登録から30分で回収も混雑待ちのため queue_timeout。recover のみ継続し、未解決の同一系列への再送なし。
### レビュー記録
仕様再審査 round-2.check.json valid pass 7a40be6、主審 anthropic claude-opus-5-5 high subscription。P1 解消。P2 星印は D-04 に従う。
45a9edfee8031994bbc51810e35c880d46f267e0efd612075069740dab4da8b3  spec-dock/initiatives/00000-00999/iss-00054/design.cue
1c4be3dc7ada61386d9a6c0c5c155f0ba2c7c37494f5421b8289d48d18a2d139  spec-dock/initiatives/00000-00999/iss-00054/plan.cue
896777017f2a33fb9b6756a9c377802b0a6e614cf9ef3d14fa580207e7eca307  spec-dock/initiatives/00000-00999/iss-00054/requirement.cue
初回追加 Gemini は STALLED 後 recover が late / worktree_changed、follow_up 空、検証済み回答なし。実行記録を保持し再送なし。
### 実装
- S-01 test_move_symbol_keeps_future_first は修正前 b.py 4行目で SyntaxError。修正後は移動元、移動先、参照元を確認し2例合格。
- S-02 test_check_result_rejects_invalid_python_only_in_rewrites は8例を見逃していた。変更後のバイト列をコンパイルして8例合格。
- S-03 test_move_symbol_keeps_type_only_imports 3例が実行時 import または衝突。Rope の候補から除き、型ガード内に依存先から追加して合格。文字列注釈、デコレータ、衝突も検証した。
- S-04 欠落、型専用、再公開先欠落、別名ガード、スタブのみを拒否。誤った再公開の試験は、先に元ファイルで拒否されたため、元の import を変更前から置き、追加した参照元で拒否することを確かめた。import 関連55件合格。既存の例外・競合注入3件は追加引数を渡して復旧した。
拡張仕様 imports/round-2.check.json valid pass bf5ae48 指摘0件。主審 anthropic claude-opus-5-5 high subscription。追加は初回 worktree_changed 送信前停止、再審査 STALLED から回収待ちで queue_timeout。
bbf0867733e443c16cb34ce4e342efd9b4f9452c83a0313336b58ca98fd74bc6  spec-dock/initiatives/00000-00999/iss-00054/design.cue
09164dabae5315883a146f8aa43add890598987569da341742c9ae157192dcec  spec-dock/initiatives/00000-00999/iss-00054/plan.cue
8175719d466940904616143b4a9339b0b3fcb95a5e1cd7c473ea0a9f8499984a  spec-dock/initiatives/00000-00999/iss-00054/requirement.cue
- S-05 旧版は合成した日付関数の移動で circular_import。型ガード移送後は許可。日付を通常 import にする場合は同じ型専用名との destination_name_collision が発生し、同じ依存だけを統合して解消した。count は iss-00010 F-04 の既存契約に沿って他の問題数を維持し、エラー文に総数を追加。名前が異なるものは拒否する。型専用 import の移動先での再利用、自己 import 回避も確認。
- S-06 従来は複数型に依存するクラスを早く置き NameError。配置を定義時の依存全体に一般化した。順序違反21例が拒否されなかったのを確認。依存が循環する試験の二重定義を除き、静的検査で拒否を確認した。遅延、ジェネリック、星印経由の不明な束縛と後続の既知定義、通常の代入・関数・クラスも確認。
- 拡張仕様の Gemini は queue_timeout 後の回収が late worktree_changed で follow_up 空。前の組に保留された回答は再送せず、合格には含めていない。


## 制限

静的検査のため外部ライブラリや動的な定義、任意の関数内部、条件の真偽は保証しない。future annotations を付けると移動先にもともとある注釈に作用する。future 文のない注釈は Python 3.11 互換で判定する。
