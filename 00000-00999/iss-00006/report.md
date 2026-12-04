---
種別: レポート（Issue）
ID: "iss-00006"
関連GitHub: ["#6"]
最終更新: "2026-12-04"
依存: ["requirement.cue", "design.cue", "plan.cue"]
---

# Result Summary

詳細: [Report Guide](../../../docs/authoring/report.md)

## Outcome

- iss-00006 の S-01〜S-05 を実装した（ブランチ iss-00006、開始 03e2675、合格のコミット c4718a8da37b376c100a58a3ed8a84e0e3e4187d）。CLI の骨格と封筒・誤りの表、ChangePlan の検証（条件1〜4）、境界と衝突の規則、状態ディレクトリと save_plan、apply の前検証・退避・親の記述子に固定した書き込み・照合・日誌による戻し・root への flock、CI（ubuntu-latest と macos-latest、Python 3.11 と 3.14）、README の開発の節。
- 実装は Codex の GPT-6.2 Sol / medium（Orca の実装担当、dispatch ctx_3dad8500b6e8）。タスク担当（Opus 5.5 / high）は仕様・区切りのレビュー・最終品質ゲート・PR を行った。
- 手順とコミット: S-01 950c76c、S-02 214a613、S-03 53337d5、CP-1 の直し ff59305、S-04 3302cc0、S-05 9cd2244、最終品質ゲートの直し 70823db（試行1）、c4718a8（試行2）。各手順の記録（テスト先行の失敗と成功、実行したコマンド、逸脱と判断）は実装担当の report entries に書かれ、要点を下に写した。

## Verification

- 合格のコミット c4718a8 で `uv sync --locked`、`uv run ruff check`、`uv run ruff format --check`、`uv run pyright`（0件）、`uv run pytest`（191件成功、T-09 は macOS で実行され skip 0）、`git diff --check 03e2675` がすべて終了コード0（macOS、Python 3.11.10 と 3.14.10）。Linux は PR の CI で確かめる。
- PR #16（https://github.com/chemitaro/sem-refactor/pull/16）の CI（run 47270090634、pull_request、head c4718a8）は4つのジョブすべて success。macos-latest は Python 3.11・3.14 とも 191 passed（skip 0。T-09 が実行された）、ubuntu-latest は 179 passed・12 skipped（大文字・小文字を区別しないファイルシステムだけのテスト）。GitHub の状態は MERGEABLE・CLEAN。
- 最終品質ゲート（キャンペーン iss-00006-fqg1、3回目で合格）。詳細は下の `## レビュー記録`。

## Residual Risks / Follow-ups

- 置き換え直前の照合（内容と境界）の後の極めて短い間の、ほかのプロセスによる同じファイルの書き込みと途中のディレクトリの置き換えは保証の対象外（requirement の constraints、README）。
- 強化の候補（最終品質ゲートの P2/P3 と、P1 として反証した指摘。どれも受け入れ済みの契約の違反ではない）: 保存と前検証のハッシュを境界を確かめた親の記述子から読む、退避の内容を使う時点でハッシュを確かめる、一時ファイルの内容を置き換えの直前に確かめる、plan.json を非ブロックで通常ファイルとして開く、戻しの間の2回目の SIGINT を保留する、O_NOFOLLOW の歩みの退行を検出するテスト、状態ディレクトリが大文字・小文字を区別しないときの退避の衝突。

## レビュー記録

- 仕様のレビュー（spec-reviewer、Opus 5.5 / high、strict）：round 4 で合格（2026-12-04）。P0〜P3 0。結果は worktree の `.workbench/spec-review/iss-00006/round-4.json`（`round-4.check.json` は exit 0）。分析と直しの記録は `review-response.md`。
  - 経過：round 1 は不合格（P1 1、P2 2、P3 2）。round 2 は合格（P2 1、P3 1）。round 3 は合格（P2 2）。round 3 の P2 は、直さないと仕様とテストが食い違って実装が止まるので、合格の後に直した。round 4 は、上限の3回を超えた、直した文書の確認の回（新しい P0・P1 を受けて回したのではない）。
  - 固定：SpecDock のカタログ `spec-dock/canonical` c4e01bb6c2bf446ea5dae6bde81701801c08afac。sha256 は requirement.cue `e84e85774a1e50b76a75c5a1ebe1d4beb9232b2a5413c71c243e3bf5d0cc53bd`、design.cue `3324ba9baef73b6ffa89e2a79007a87b31a5d70b6a28ed87211b082e8d38de85`、plan.cue `fc70d51e0fdc6e6e1c0d046662b7ce852950c62bbb90690a58603865258bd13d`。
  - 途中で統括が epic-00002 の契約を直したので（存在の規則、root への flock、置き換え直前の境界の再確認、NAME_CONFLICT、INTERNAL_ERROR、D-02 の条件の code）、それに合わせた（統括の msg_edd40d174558、msg_ab657b5b30b8）。
- 仕様のレビューの2人目（chatgpt-spec-review-strict、Latest / Extra High）：round 1（b0a3f31）は不合格（P1 8）、round 2（256b174、followup）は不合格（P1 5、P2 1）。P1 はすべて正しいと判断して直した（review-response.md）。
  round 3 は取れなかった。followup は2回とも、保存した会話を読み込めずに止まった（resume-conversation）。新しい会話での送信は2回とも、入力欄が出ずに止まった（execute-browser「Prompt textarea did not appear before timeout」、session …-1641・…-1642）。どれも送信の前の失敗。ChatGPT は合否の条件ではないので、Claude の合格で進める。round 2 の followup では、モデルの選択の証拠が skipped（verified=no）だった。
- 仕様の直し 1（実装中、実装担当の質問 msg_8946e4de97ab による。D-03 の条件1と条件2の分け方、T-04）：spec-reviewer（Opus 5.5 / high）が新しい系列の round 1 で合格（2026-12-04、`.workbench/spec-review/iss-00006/change1-round-1.json`、P0〜P2 0、P3 1）。固定：カタログ 5eede753772d24efc48a5b548b7183a5e40e732c、sha256 は requirement.cue `e84e85774a1e50b76a75c5a1ebe1d4beb9232b2a5413c71c243e3bf5d0cc53bd`、design.cue `b6d784e09cc54c53370809cb9387c168c7d4ae95140fa54fe15678ad60552674`、plan.cue `86a40707a11587799284389102e1aa32df081f9a67c6a3ff0d0bc83f29e8ae9c`。
  P3（条件1(c) の正規の鍵が D-04 の字句の検査より先に解決され、NUL を含むパスが INTERNAL_ERROR になる）は、意味を変えない解釈として扱う：D-04 の1（字句）の検査を、条件1(c) より先に行う（実装担当に伝え、逸脱と判断に記録させる）。
- 区切りのレビュー CP-1（code-reviewer、Opus 5.5 / medium、strict。範囲 03e2675..53337d5、S-01〜S-03）：round 1 で合格（2026-12-04）。標準の観点と仕様の観点の2人とも P0〜P2 0、P3 1 ずつ。結果は worktree の `.workbench/code-review/iss-00006-cp1/round-1-standards.json` と `round-1-spec.json`（どちらも `.check.json` は exit 0）。
  - P3（標準）：`fsrules.destination_exists` が、移動元と同じ実体（ハードリンク）の移動先を、名前が畳んで等しいかを見ずに「存在しない」とみなす。別名のハードリンクへの移動が衝突にならず、rename が何もしない結果になりうる。直す：除外を、畳んだ名前が等しく文字列が違う場合（大文字・小文字だけの改名）に限る。
  - P3（仕様）：T-04 の条件1の違反と T-06 の一部が、save_plan の経路で「plans/ に何も増えない」ことを確かめていない。直す：`test_save_does_not_store_malformed_or_conflicting_plans` の parametrize に足す。
  - どちらも合否には関わらないが、直すのが小さく安全側なので、S-04 の前の直しのコミットとして実装担当に送った。直しは最終品質ゲートで確かめる。
- 実装の記録（実装担当の report entries の要点）:
  - S-01: 誤りの表、封筒、CLI、CI（actions/checkout v7、astral-sh/setup-uv v7 を `gh api` で実在を確認）。Ruff の対象を src/ と tests/ に限った（既存の SpecDock 配布スクリプトの整形の失敗は開始時の基準に記録）。手順の番号は commit message に入れず、番号と SHA の対応を記録に残した（タスク担当の判断）。
  - S-02: 条件1は字句の重複・前パスの組み合わせ・base_hashes のキー、条件2は正規の鍵。字句の検査を正規の鍵の解決より先に行う（仕様の直し 1 の P3 の解釈）。
  - S-03: 保存と状態ディレクトリ。macOS で状態ディレクトリの大文字・小文字の違いが文字列の比較をすり抜けることを再現し、同じ inode の判定を足した。CP-1 の直し ff59305 でハードリンクの先の扱いと保存の経路のテストを足した。入れ替え・連鎖は D-03・T-06 どおり拒否（タスク担当の指示の誤りを実装担当が指摘し、正本に従った）。
  - S-04: apply の正常の経路、大文字・小文字だけの改名の一時名の分岐。FileOps は fileops.py。
  - S-05: 日誌による戻し、root への flock、照合、SIGINT を書き込みと日誌の記録の間だけ保留する。
  - 最終品質ゲートの直し: 70823db（状態ディレクトリの実パスの一貫した使用、各書き込みの直前の親の再確認、書いたファイルの同一性、request.args.to の排他的な作成）、c4718a8（すべての日誌の親の同一性と戻しで作り直したディレクトリの対応、置き換え直前の一時ファイルの同一性、.git の中の --root の拒否、ENXIO・EOPNOTSUPP の扱い）。
- 最終品質ゲート（キャンペーン iss-00006-fqg1、開始 03e2675、strict、2人目の意見 chatgpt）：3回目（上限）の試行で合格（2026-12-04）。合格のコミット c4718a8da37b376c100a58a3ed8a84e0e3e4187d。closure は worktree の `.workbench/final-quality-gate/iss-00006-fqg1/closure.md`、分析は `review-response.md`。
  - 主レビュー（quality-gate-reviewer、Opus 5.5 / high）：試行1〜3とも合格。試行3は P0〜P2 0、P3 3、網羅は完全（`attempts/03/review.check.json` exit 0）。
  - テスト：試行1〜3とも6コマンドすべて終了コード0（`attempts/03/tests/manifest.check.json` exit 0）。
  - 2人目の意見（ChatGPT Latest / Extra High、モデルと推論の選択は各回 verified=yes）：試行1は P1 4（正しいと判断し 70823db で直した）、試行2は P1 3・P2 1（正しいと判断し c4718a8 で直した。D1 は C3 と同じ根本原因の取りこぼしで、日誌のすべての種類に一般化した）、試行3は P1 3・P2 1。試行3の P1 は、どれも受け入れ済みの契約に反する到達できる欠陥ではないと証拠で反証した（保存時のハッシュの読み取りは外へ書かず外に漏らさない、状態ディレクトリは利用者の私的な場所で脅威の対象外、一時ファイルの同じ inode への書き込みは constraints が対象外とする競合）。強化の候補として上に記録した。
  - 計画の観点 fail-closed-and-rollback-safety、public-oss-boundary、ci-portability はレビューの契約に定義がないので、reliability-recovery、security-baseline、repository-conformance に割り当て、確認の問いとして渡した。
