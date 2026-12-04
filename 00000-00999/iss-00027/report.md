---
種別: レポート（Issue）
ID: "iss-00027"
関連GitHub: ["#27"]
最終更新: "2026-12-04"
依存: ["requirement.cue", "design.cue", "plan.cue"]
---

# Result Summary

詳細: [Report Guide](../../../docs/authoring/report.md)

## Outcome

## Verification

### S-01 差分の見出しの引用

- コミット `036c52d4bdc71e506b6e542a987dfb1eb6413172`。
- T-01 は追加した Git 比較8件が修正前に `git_quote` 未定義で失敗し、実装後は8件通過。T-02 は引用前の `git apply --check` が終了コード128で拒否し、実装後は適用とバイト比較まで通過。T-03 の既存の期待値も維持し、`uv run pytest tests/test_preview.py` は31件通過。
- `uv sync --locked`、`uv run ruff check`、`uv run ruff format --check`、`uv run pyright`、`uv run pytest`、`git diff --check 20faa5c` はすべて終了コード0。全体は895件通過、e2e 1件スキップ、既存の Rope 警告2件。追加で入れた TypeScript fixture の144件を含む。
- 判断。空白を含む引用済みの名前にも TAB を付けることを実際の Git の出力で確認。仕様の逸脱なし。

### S-02 残りの参照の名前の境界

- コミット `583981669cdb7b96dc29c75b85c654c1680f06a0`。
- T-04 は修正前に `foo`・`pkg.mod`・`-x` の境界に関する3件が期待との差で失敗し、部分一致を保つケースなど2件は通過。修正後の `uv run pytest tests/test_leftover.py` は、既存6件を含め11件通過。
- `uv sync --locked`、`uv run ruff check`、`uv run ruff format --check`、`uv run pyright`、`uv run pytest`、`git diff --check 20faa5c` はすべて終了コード0。全体は900件通過、e2e 1件スキップ、既存の Rope 警告2件。
- 判断。パターンの端ごとに ASCII 識別子規則を適用し、スラッシュを含むパターンは既存の部分一致を維持。仕様の逸脱なし。

## Residual Risks / Follow-ups

## レビュー記録

- 仕様のレビュー（spec-reviewer、Opus 5.5 / high、strict）：round 2 で合格（2026-12-04）。P0〜P3 0。結果は worktree の `.workbench/spec-review/iss-00027/round-2.json`（`round-2.check.json` は exit 0）。分析と直しの記録は `review-response.md`。
  - 経過：round 1 は合格（P0・P1 0、P2 1、P3 3）。P2・P3 は実装担当が迷う記述なので直し（既存テストの書き換えの範囲、`_write_backup` の書き込みの手段、T-13(c) の注入、F-01 の題名）、round 2 で同じレビュアーが確かめた。
  - 2人目（chatgpt-spec-review-strict、Latest / Extra High）は得られなかった。セッション required-strict-github-connector-verificati-1653・-1654（カタログ bb7da7d）は、どちらも送信の前に `Prompt textarea did not appear before timeout` で失敗した（`promptSubmitted: false`、会話なし）。入力と環境が変わらないので3回目は送らず、二重のレビューではない。
  - 固定（sha256）：requirement.cue `7d2d9218230a2dfd990ccda66c5a7d81b6eca9fe52162388b551b22cc88e9bbe`、design.cue `545c3b93e0db791104b991e1751547f6238e54e4e72fae843b9ecf4e3de926de`、plan.cue `0ad6f4ddb51168ff1eee2f66548b3b81552cc5cf9fc2224c657b05ccbc76934a`。

## 逸脱と判断

- 統括の回答 msg_58f80f5e68e6（2026-12-04）により、backend.py の作業ディレクトリの作成と片付けの部分を範囲に含めた（design D-06）。epic R-02 の「計画の下」は状態ディレクトリの tmp を含むと解釈した。
