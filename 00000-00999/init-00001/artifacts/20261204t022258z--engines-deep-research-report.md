sem-refactor 向け Rope / tsserver セマンティック・リファクタリング調査（2026-12-04）
本調査の結論は、sem-refactor の「言語エンジンには変更案だけを計算させ、対象リポジトリには書き込ませない」という設計は、TypeScript の classic tsserver ではかなり直接的に実現でき、Rope では一部操作について shadow copy を併用する設計が最も堅実です。Rope は get_changes() で ChangeSet を返すため通常の rename/move は適用前に取得できますが、「まだ存在しない Python module/package への MoveGlobal/MoveModule」は filesystem 上の存在を前提とする経路があり、完全な in-memory planning を Rope の公開 API だけで一貫して行うのは難しいです。一方 classic tsserver は file rename、symbol rename、Move to file を text edits として返し、クライアント側がそれを適用するモデルなので preview backend に適しています。TypeScript 7 は 2026-12-04 時点で classic TSServer protocol ではなく native Go LSP が主系統となっており、TS6 backend と同一視すべきではありません。
調査対象として Rope は PyPI の 1.16.0、2026-11-28 公開、publishing commit 8f4fd259acb395dc820caaa40c1ae3a919d495c4 を最新 1.x と確認しました。GitHub の検索インデックスには一部 1.16.0 tag のソースが十分露出しなかったため、現行 master と 1.13/1.14 の配布ソースを、互換性が確認できる API の補助根拠として使用しています。
TypeScript については Microsoft の現行ソース、VS Code の公式 TypeScript extension 実装、TypeScript 7 の公式発表、typescript-go の現行ソースを参照しました。Microsoft/TypeScript と AndyLiner13/ts-mcp-server について root AGENTS.md も確認していますが、本調査ではリポジトリ変更を行っていません。ローカルで Rope/tsserver を実行する検証テストは実施していません。以下で「確認済み」とする内容は、ソース・公式文書・Issue 等を実際に参照して確認したものです。
Rope の Project(..., ropefolder=None) と書き込み抑止
確認済み。 rope.base.project.Project は通常 .ropeproject を作成しますが、公式 library docs は ropefolder=None を渡すと Rope folder を作らないと明記しています。現行 project.py でも ropefolder property は _ropefolder_name is None の場合 None を返し、_init_ropefolder() は self.ropefolder is not None の場合にしか directory を作成しません。したがって、既に存在する対象 repository root に Project(root, ropefolder=None, ...) を開くだけなら .ropeproject は作成されません。
注意点として、Project の root 自体が存在しない場合は Rope が project directory を生成し得るため、「対象リポジトリに一切書かない」という契約では、呼び出し前に root が既存 directory であることを sem-refactor 側で検証すべきです。これは .ropeproject の有無とは別の write path です。
Rope の persistent object information/history は .ropeproject を格納先にします。Project.close() 自体は self.data_files.write() を呼ぶため、表面的には close 時 write が存在しますが、Rope docs は object information/history が rope folder に保存されることを説明しており、ropefolder=None はその保存領域自体を無効にする手段です。したがって ropefolder=None は write suppression の第一防衛線です。
__pycache__ については、通常の static refactoring の get_changes() が対象モジュールを Python import/execute するという根拠はありません。Rope の dynamic object analysis は PyCore.run_module() のような明示的な実行経路で module を走らせて型情報を収集します。したがって dynamic execution を使わなければ、対象 repository に Python 実行由来の __pycache__ を作る理由はありません。逆に run_module()、test runner、外部 plugin 等を使えば別です。
sem-refactor 用には、次の設定を明示的に固定することを推奨します。
python
Copy
project = rope.base.project.Project(
repo_root,
ropefolder=None,
perform_doa=False,
save_objectdb=False,
automatic_soa=False,
soa_followed_calls=0,
validate_objectdb=False,
save_history=False,
)
各項目の意味は次のように整理できます。perform_doa=False は module/test execution に伴う Dynamic Object Analysis を無効化します。automatic_soa=False は変更後 scope に対する automatic Static Object Analysis を無効化します。soa_followed_calls=0 は SOA の call-follow depth を 0 にしますが、これ単独で SOA 全体を止める設定ではありません。save_objectdb=False、save_history=False は persistent object DB/history を止め、validate_objectdb=False は persistent DB validation を避けます。公開された default config の例では save_objectdb=True, perform_doa=True, validate_objectdb=True, save_history=True, soa_followed_calls=0 が確認できます。
ただし、automatic_soa=False にしても、コードが明示的に libutils.analyze_module() / analyze_modules() を呼べば static analysis は行われます。これは通常 in-memory analysis なので write prohibition とは別問題ですが、「dynamic/static analysis を最小化する」というポリシーなら backend 自身がこれらを呼ばないことも必要です。Rope docs も SOA を明示操作として説明しています。
設計判断: ropefolder=None を必須にしたうえで上記 prefs を固定し、対象 repository root が既存 directory であることを事前検証するのが適切です。さらに OS レベルの read-only mount または filesystem sandbox をテスト時に使えば、将来の Rope 変更や plugin 由来の write regression も検知できます。
Rope の ChangeSet、Rename、MoveModule、MoveGlobal と Change 型
確認済み。 Rope の基本モデルは「refactoring object の get_changes() が rope.base.change.Change を返し、Project.do(changes) を呼んだときだけ filesystem に適用する」です。公式 docs は preview では changes を直接調べられるとしています。したがって sem-refactor では Project.do() を呼ばず、get_changes() の結果だけを変換すればよいです。
Rename は典型的には次の形です。
python
Copy
from rope.refactor.rename import Rename
refactoring = Rename(project, resource, offset)
changes = refactoring.get_changes(
new_name,
docs=False,
)
# project.do(changes) は呼ばない
現行 rename.py では symbol occurrences ごとに ChangeContents(resource, new_contents) を ChangeSet に追加し、resource 自体が module/package の rename なら MoveResource(resource, new_location) も追加します。つまり module rename は「imports/references の content edits + filesystem move」という複合 ChangeSet になります。
move は factory を使うのが安定した入口です。
python
Copy
from rope.refactor.move import create_move
mover = create_move(project, resource, offset)
changes = mover.get_changes(destination)
公式 docs でも create_move(project, resource, offset) → mover.get_changes(destination) が推奨 API です。offset=None は module/package move に使われ、top-level global の位置なら MoveGlobal が選択されます。
明示的に MoveModule を作る場合も get_changes(destination) が preview の境界です。MoveGlobal も同様です。重要なのは、ChangeSet を受け取った時点では filesystem operation はまだ実行されていないことです。
ChangePlan 変換に必要な Change の公開データ構造は、少なくとも Rope 1.13.0 source で以下のとおりで、1.14 の tests でも同じ constructor 形が継続しています。
python
Copy
ChangeSet
.changes: list[Change]
.description: str
.time
ChangeContents(resource, new_contents, old_contents=None)
.resource
.new_contents
.old_contents
MoveResource(resource, new_location, exact=False)
.project
.resource
.new_resource
CreateResource(resource)
.resource
CreateFile(parent, name)      # CreateResource subclass
.resource
CreateFolder(parent, name)    # CreateResource subclass
.resource
RemoveResource(resource)
.resource
MoveResource.new_resource は「destination directory」ではなく、move 後の resource そのものです。例えば foo.py を pkg/ に移す場合、変換時に欲しい最終 path は change.new_resource.path です。
ChangeContents.old_contents は preview 時点では None のことがあります。do() 時に初めて resource.read() して埋める実装だからです。したがって ChangePlan.base_sha256 を作る際に old_contents を信頼してはいけません。対象 repo の現行 bytes を sem-refactor が明示的に read し、その bytes の SHA-256 を取るべきです。
さらに ChangeSet は単なる bag ではなく 順序付きの操作列です。例えば Rope の tests には CreateResource の直後に ChangeContents を置く ChangeSet があり、順次適用されます。したがって ChangePlan 化するときは、単純に type ごとに grouping するのではなく、in-memory VFS 上で changes 順にシミュレートするのが安全です。
推奨する変換モデルは次です。
text
Copy
initial repository snapshot
│
▼
virtual filesystem
│
├─ ChangeContents → virtual file contents replacement
├─ MoveResource   → path remap
├─ CreateFile     → empty virtual file
├─ CreateFolder   → virtual directory
└─ RemoveResource → virtual deletion
│
▼
final virtual tree
│
└─ diff initial ↔ final
→ moves / creates / deletes
→ full final contents
→ base SHA-256 for every pre-existing touched file
この方式なら Rope の low-level operation sequence を sem-refactor の安定した ChangePlan schema に正規化できます。また、「move した file に対する content edit」が old path/new path のどちらで現れても、path remapping を通せます。
Rope の未作成 destination、既存ツール、shadow copy
この点は Rope backend の最重要制約です。
確認済み。 Rope の filesystem abstraction は、まだ実在しない path に対する Resource object 自体を表現できます。しかし Move 系 refactoring は analysis 中に destination module/package の semantic information や内容を参照するため、「Resource object を作れる」ことと「未作成 destination に MoveGlobal/MoveModule を計算できる」ことは同義ではありません。古い MoveGlobal implementation では destination が存在しなければ明示的に Move destination does not exist と拒否する実装があり、現行 Rope でも existing wrappers が destination の実在を前提にしています。
未確認部分: Rope 1.16.0 の MoveGlobal.get_changes() について、「string module name を指定すれば完全に未存在の .py を自動的に synthetic destination として扱える」という挙動は、本調査で 1.16.0 tag の該当 source を一次情報として十分に取得できず、確認できませんでした。したがってそれを前提に設計すべきではありません。
既存 wrapper の挙動も、この制約を裏付けます。brian-yu/python-rope-refactor は Rope 1.14 系を前提とし、module move の destination package は disk 上に存在し、__init__.py を持つ必要があると説明しています。
pylsp-rope では Move action 自体が別 feature request として追跡されており、LSP の create/rename/delete resource operation を完全に扱う問題も残っています。
niqodea/ropify は move-symbol / move-module を提供しますが、本調査で取得できた一次ソースからは「未作成 destination をどう扱うか」までは確認できませんでした。
したがって 新しい destination module/package を含む Rope refactor は shadow copy が最も実装リスクの低い方法です。ただし「Rope が公式に shadow-copy strategy を推奨している」という一次情報は見つかっていません。これは Rope の filesystem-oriented architecture から導いた設計上の推論です。
推奨フローは次です。
text
Copy
target repository (read-only)
│
├─ snapshot + SHA-256
│
└─ copy/reflink → temporary shadow tree outside repository
│
├─ create planned target package/module
├─ run Rope refactoring
├─ apply Rope ChangeSet only in shadow
├─ run second Rope operation if composition needed
│     e.g. move module → rename module
└─ final tree diff against original snapshot
│
▼
ChangePlan
この方法では target repository には一切書かず、Rope には「destination が本当に存在する filesystem」という、Rope が自然に扱える世界を見せられます。
特に move + rename module は一つの Rope refactor に無理に合成するより、shadow 上で第一操作を apply して resource graph を更新した後、第二操作を計算する方が堅実です。Rename は同一 parent 内で module/package resource を MoveResource に変換でき、MoveModule は package 間移動を処理するため、この二段階を最後に filesystem diff へ畳み込めます。
shadow copy で重要な落とし穴は module resolution です。Rope は prefs["python_path"] + sys.path を module search に使い、source folders も project model に影響します。したがって単純に source tree だけを /tmp に copy すると、target repository で利用していた .venv/site-packages や src/ layout の解決結果が変わる可能性があります。
そのため shadow backend は少なくとも次を維持すべきです。
python
Copy
Project(
shadow_root,
ropefolder=None,
python_path=[
"/absolute/path/to/original/.venv/lib/pythonX.Y/site-packages",
# 必要ならその他の explicit path
],
# source_folders 相当も target と同じ意味になるよう設定
)
.venv 自体を shadow にコピーする必要は通常ありません。むしろ absolute python_path を original environment に向けるか、sem-refactor 自体を target の interpreter/venv で実行する方が軽量です。ただし symlink、editable install、workspace package が original repository の実 path を指している場合は、shadow file と original file が混在する可能性があるので、resolution tracing をテストすべきです。
directory move についても、Rope の MoveModule は「任意 directory mover」ではなく Python module/package semantic operation として扱うのが妥当です。単なる非-Python directory move は Rope に委譲せず safe core の filesystem plan として扱う方が明確です。
Rope の relative import、__init__.py re-export、新構文
Rope 1.16.0 release には 「relative import から参照される module を move する test」(#916) が追加されています。したがって relative import を伴う module move は現行 maintenance 対象であり、少なくとも regression test が追加されたことは確認できます。
ただし import rewrite の 形式保存 は保証されません。Rope には古くから「move refactoring により from ... import ... の形が別形式へ変わる」という issue があり、Rope の import machinery は semantic correctness を目標に import statements を再構成します。ChangePlan の preview では、意味上正しくても stylistic diff が広がる可能性を想定すべきです。
__init__.py re-export については注意が必要です。Rope は package/module を semantic object として認識し、Rename でも package resource を特別扱いしますが、barrel-style re-export の public API 契約まで完全に保存する保証は確認できませんでした。例えば次のようなコードです。
python
Copy
# pkg/__init__.py
from .impl import PublicClass
__all__ = ["PublicClass"]
PublicClass を別 file に動かす場合、direct references と imports が更新されても、__all__、dynamic import、string-based API、framework registry 等は Rope の occurrence analysis が必ず追従できるとは限りません。これは Rope に限らず static refactoring の境界です。sem-refactor では __init__.py を touched/unmodified の双方で inspection 対象に含め、plan 後に import-resolution/test validation を別フェーズで行うべきです。
syntax compatibility は 2026 年にかなり改善しています。Rope 1.15.0 release では PEP 695 の class/type alias type parameters、patched AST の TypeAlias / TypeVar / ParamSpec、match pattern の MatchOr, MatchSequence, MatchStar, MatchSingleton 等の対応が追加されています。
1.16.0 でも patched AST、Python 3.14 t-string rename offset、tokenizer 等に修正が継続しています。
それでも Rope runtime interpreter より新しい Python syntax を安全に扱えるとは考えるべきではありません。Rope は Python AST を基礎に解析しており、runtime の parser 自体が認識できない grammar は Rope が上位で補う前に parse failure になります。例えば PEP 695 syntax を Python 3.11 runtime で parse することはできません。したがって sem-refactor の Python backend は「target の syntax level 以上の Python interpreter で Rope を動かす」ことを要求するのが安全です。Rope の AST layer が Python の AST に依存することは現行 source から確認できます。
ここから導く推奨ルールは、pyproject.toml 等から target Python version が判断できるなら、backend runtime がそれ未満の場合に refactor を拒否することです。version が不明なら parser probe を read-only で実施し、対象 file を Rope が解析できない場合は plan を生成しない方が安全です。
classic tsserver の正確な protocol と Move to file
TypeScript 5.x/6.x の classic tsserver は stdin/stdout 上の JSON protocol を提供し、VS Code の TypeScript extension も getEditsForFileRename, rename, getApplicableRefactors, getEditsForRefactor を明示的に protocol command として扱っています。
file または directory の rename/move 用 request は次の形です。
json
Copy
{
"seq": 1,
"type": "request",
"command": "getEditsForFileRename",
"arguments": {
"oldFilePath": "/repo/src/old.ts",
"newFilePath": "/repo/src/new.ts"
}
}
oldFilePath / newFilePath は file path だけでなく directory path にも使用できます。返るのは import path や config 等を更新する FileCodeEdits[] であり、この request 自体が file/directory を物理的に rename するわけではありません。したがって sem-refactor の ChangePlan には engine response とは別に明示的な move(oldPath,newPath) operation を足す必要があります。VS Code でも filesystem rename と import-edit の適用は client 側 workflow です。
symbol rename は request 自体には newName が入りません。
json
Copy
{
"seq": 2,
"type": "request",
"command": "rename",
"arguments": {
"file": "/repo/src/a.ts",
"line": 10,
"offset": 17,
"findInStrings": false,
"findInComments": false
}
}
返る rename locations に対してクライアントが desired newName を埋め込みます。このため sem-refactor rename --to NewName は「tsserver に locations を問い合わせる」と「newName で edits を materialize する」を分ける必要があります。既存の ts-mcp-server も rename 系を rename-full → renameLocations-full の wrapper として扱っています。
providePrefixAndSuffixTextForRename は rename request の field ではなく UserPreferences です。import alias 等で rename location に prefixText / suffixText を返せるよう、事前 configure で有効にするのが適切です。
json
Copy
{
"seq": 3,
"type": "request",
"command": "configure",
"arguments": {
"preferences": {
"providePrefixAndSuffixTextForRename": true,
"allowTextChangesInNewFiles": true
}
}
}
Move to file は interactive refactor です。現行 VS Code implementation は getApplicableRefactors に includeInteractiveActions を付け、TS API version 5.20 以上で interactive actions を取得しています。
json
Copy
{
"seq": 4,
"type": "request",
"command": "getApplicableRefactors",
"arguments": {
"file": "/repo/src/a.ts",
"startLine": 20,
"startOffset": 1,
"endLine": 35,
"endOffset": 2,
"triggerReason": "invoked",
"includeInteractiveActions": true
}
}
適用可能であれば、実際の edits は次の request で取得します。
json
Copy
{
"seq": 5,
"type": "request",
"command": "getEditsForRefactor",
"arguments": {
"file": "/repo/src/a.ts",
"startLine": 20,
"startOffset": 1,
"endLine": 35,
"endOffset": 2,
"refactor": "Move to file",
"action": "Move to file",
"interactiveRefactorArguments": {
"targetFile": "/repo/src/new-target.ts"
}
}
}
これは VS Code の公式 extension が現在使っている request shape と一致します。VS Code は target selection 後、refactor: 'Move to file', action: 'Move to file', interactiveRefactorArguments: { targetFile } を直接 getEditsForRefactor に渡しています。
interactiveRefactorArguments を省略すると、少なくとも TS 5.6 系では No interactive refactor arguments available という server error が報告されています。したがって legacy examples の「action 名だけ指定する」実装は避けるべきです。
新規 destination file への text edits を許可するため、allowTextChangesInNewFiles: true も明示設定するのが安全です。typescript-language-server も Move-to-file support を明示的な client capability として扱っています。
FileCodeEdits の conceptual shape は次です。
ts
Copy
interface FileCodeEdits {
fileName: string;
textChanges: CodeEdit[];
isNewFile?: boolean;
}
新しい file への refactoring edit は isNewFile: true で表されます。classic tsserver の過去の diagnostic にも「new files の場合だけ isNewFile が期待される」という invariant が現れており、これは server 内部の edit mapping と整合します。
ただし defensive implementation としては、isNewFile だけを信頼するより、
text
Copy
new_file := edit.isNewFile === true || !snapshot.exists(edit.fileName)
とし、その path が snapshot では存在しないことを確認して ChangePlan の create に変換する方が安全です。existing file に isNewFile:true が返るような矛盾は engine error として拒否すべきです。
また TypeScript issue #62446 によると Move to file は interactive refactor であるにもかかわらず action の isInteractive flag を設定しないケースがあり、classic TSServer に新しい refactors は追加しない方針も明言されています。したがって discovery で isInteractive の真偽を gating condition にせず、action/refactor 名と includeInteractiveActions を基準にすべきです。
classic tsserver の disk/network I/O と project 選択
classic tsserver の通常の language-service/refactor request は source files を client に代わって直接 rewrite する設計ではありません。ただし、「tsserver process を起動するだけで絶対に disk/network side effect がない」とみなすのは危険です。
最も重要なのが Automatic Type Acquisition (ATA) です。ATA は JavaScript project 等で不足する @types packages を npm から取得し、user cache に保存できます。Microsoft の説明でも automatic type acquisition が npm から @types を fetch すること、cache が user profile 下に置かれることが確認できます。
したがって process 起動時に必ず:
text
Copy
--disableAutomaticTypingAcquisition
を付けるべきです。typescript-language-server もこの option を公開しています。
tsserver logging も disk write です。Microsoft の公式 wiki によれば TSS_LOG で -logToFile / -file 等を設定でき、file 未指定時にも default log path が使われます。よって child process env から TSS_LOG を明示的に削除し、--logFile や tracing options を付けないことが必要です。
.tsbuildinfo については、通常の language-service/refactoring request が incremental compiler build を実行して .tsbuildinfo を書くという一次情報は確認できませんでした。これは compiler/build output であり、通常の rename / getEditsForFileRename / getEditsForRefactor path とは別です。ただし sem-refactor では compiler emit/build command を一切送らず、refactor/query subset のみ allowlist するのが安全です。これは source model からの設計上の推論です。
さらに compilerOptions.plugins や global language-service plugins は tsserver process 内で任意 Node.js code をロードし得ます。厳密に「network/write なし」を保証するなら、単なる tsserver option だけでは不十分で、process sandbox で repository を read-only mount、network namespace を deny、writable temp/cache を隔離する方が確実です。
project selection は別の難所です。tsserver は通常 tsconfig.json / jsconfig.json を ancestor から discovery して configured project を構築します。1 file が複数 project に属する場合、editor 上で active project が利用者の期待する config と一致する保証はありません。TypeScript 自身でも ownership/config selection は継続的な問題領域です。
特に tsconfig.test.json のような arbitrary filename の config を「この request では必ずこれを使え」と普通の open request だけで強制する方法は弱いです。したがって sem-refactor は explicit --tsconfig を一級の入力にする方がよいです。
推奨 policy は二段階です。
text
Copy
default:
open(file)
projectInfo(file)
verify returned configFileName
explicit --tsconfig:
parse selected config with the same TypeScript version
construct an external project / project service context
verify projectInfo/root files before refactoring
「config が期待値と違ってもそのまま続ける」は避け、fail closed にするべきです。特に test config と production config で paths, types, moduleResolution, project references が異なる repository では rename result が変わり得ます。
また project indexing が完全でないと rename/file-move の cross-file coverage が不足することがあります。mcp-refactor-typescript は tsserver の project file list が不足すると projectInfo を使って追加 files を open し、indexing 不完全時には warning を返す実装を採っています。これは一次 Microsoft 実装ではありませんが、実運用上の pitfall を示す先行例です。
TypeScript 7、TypeScript 6 と backend の検出規則
2026-12-04 時点では、TypeScript 7 を classic tsserver.js backend の単なる次版として扱うべきではありません。
Microsoft は 2026 年 7 月の TypeScript 7.0 発表で、TypeScript 7 を Go による native port とし、editor foundation は Language Server Protocol (LSP) に移行したと説明しています。また 7.0 は programmatic API を提供せず、7.1 で新しい API を予定するとしています。
2025 年末の公式 progress report でも 7.0 は custom TSServer protocol ではなく standard LSP を使うと明記されています。
したがって TS7 の typescript package に lib/tsserver.js があると仮定してはいけません。
Microsoft は移行用に @typescript/typescript6 を公開し、TypeScript 6.0 API と tsc6 を提供しています。公式 TypeScript 7 announcement は side-by-side usage のためこの package を推奨しています。
しかし GitHub issue #64094 では、この compatibility package に node_modules/typescript/lib/tsserver.js が存在せず、typescript-language-server が起動できないことが具体的に報告されています。別 issue でも 6.0 compat package が lib/typescript.js, lib/typescript.d.ts, lib/tsc.js の少数ファイルのみを持つ状況が記録されています。
したがって「major version が 6 なら tsserver.js がある」という検出も不十分です。package identity と executable existence を実測すべきです。
TypeScript 7 native 側の file rename/move parity は進展しています。元の typescript-go issue #2244「update imports on file rename/move」は TypeScript 7.0 RC milestone で追跡され、現在は closed です。現行 source には internal/ls/file_rename.go の LanguageService.GetEditsForFileRename() が存在し、tsconfig と imports を更新しています。
さらに実利用では LSP workspace/willRenameFiles が動いていることが performance issue #4610 からも確認できます。
ただし parity は完全ではありません。composite projects で別 subproject の import が更新されない issue も 2026 年に報告されています。
Move to file の native TS7 parity はさらに慎重に扱う必要があります。2026 年 7 月時点の native LSP refactoring tracker では、interactive “Move to file” が issue #2468 に紐づいた未完項目として列挙されていました。Microsoft/TypeScript 側にも「TS6 の Move to file refactoring を port する」ための issue #63788 が存在します。
本調査で 2026-12-04 時点の source から、その feature が完全に実装・ship 済みであることまでは確認できませんでした。したがって TS7 native backend の move-symbol support は capability probe を通るまで unsupported と扱うのが妥当です。
sem-refactor での検出規則は semver ではなく capability ベースにすべきです。
text
Copy
Classic backend candidate:
1. resolve selected TypeScript package
2. resolve actual lib/tsserver.js
3. require that file to exist
4. spawn it with ATA/logging disabled
5. protocol probe:
configure
projectInfo
getApplicableRefactors
6. feature probe:
getEditsForFileRename support
Move to file action presence when needed
Native TS7 candidate:
1. detect native LSP executable/capabilities
2. use separate LSP backend implementation
3. probe workspace/willRenameFiles
4. probe code-action/refactor support independently
つまり typescript.version.startsWith("6.") や >=5 && <7 のような判定は 補助 metadata に留め、support decision には使わない方がよいです。@typescript/typescript6 の事例だけでも semver-only detection が破綻するためです。
当面の現実的な support matrix は、「classic lib/tsserver.js が実在し、必要 command を protocol probe できる TS5/TS6 distribution」を正式 backend とし、TS7 native は別 experimental backend とする構成です。
先行実装からの示唆と sem-refactor 推奨設計
AndyLiner13/ts-mcp-server は本件にかなり近い先行例です。同 repo は「native tsserver の thin wrapper」を標榜し、renameFileOrDirectory を getEditsForFileRename-full、moveSymbol を getEditsForRefactor-full、symbol rename を rename-full → renameLocations-full に対応付けています。
root AGENTS.md では send, open, writeEdits, applyRefactor 等に責務を分け、preview path と apply path を持つ構造が確認できます。ただし sem-refactor では、そのうち write/apply responsibility を backend から完全に切り離すのが重要です。
README には「target file が存在しなければ tsserver が作る」と表現されていますが、protocol model 上はより正確には tsserver が new-file edits を返し、wrapper/client が file を生成すると理解すべきです。実際 typescript-language-server のような client は refactor edits を受けた後に ensureFile 相当の処理をしてから workspace edit を適用します。したがって既存 client の apply layer を流用すると、preview-only 契約を簡単に破ります。
Stefan-Nitu/mcp-refactor-typescript も tsserver.js を spawn し、file mover を getEditsForFileRename にマップする構成を採っています。また project indexing/cwd のずれを明示的に処理しており、coding-agent 向け tool では「現在 directory」と「TypeScript project root」の混同が実際の failure mode になることが分かります。
sem-refactor の backend contract は、Rope/tsserver 固有の Change 型をそのまま外へ出さず、次のような engine-neutral VFS transaction に正規化するのが適切です。
ts
Copy
type PlannedFile = {
path: string;
baseSha256: string | null; // null only for genuinely new files
newContents: string | null; // null for deletion
};
type PlannedMove = {
from: string;
to: string;
baseSha256: string;        // source bytes in target repository
};
type ChangePlan = {
engine: {
kind: "rope" | "tsserver" | "typescript-lsp";
version: string;
executableOrPackage?: string;
};
files: PlannedFile[];
moves: PlannedMove[];
creates: string[];
deletes: string[];
};
重要なのは engine-native edits をそのまま apply core に渡さず、preview backend 内で最終 file contents まで materialize することです。これにより safe core は Rope offsets、tsserver line/offset、FileCodeEdits、prefix/suffix rename 等を知る必要がなくなります。
TypeScript の edit materialization は、各 file の元 content に対して textChanges を 後ろから前へ適用すると offset shift を避けられます。複数 response が同一 file を触る composite operation の場合は、一回目の virtual result に二回目を適用するか、engine operation 自体を一回にまとめます。Move to file の新規 file も実 filesystem には作らず VFS に作ります。
Rope は前述のとおり ChangeSet.changes を順に VFS へ適用します。特に MoveResource の前後で path identity が変わるので、resource path を immutable key として扱うのではなく VFS inode 相当の identity/path mapping を維持するのが安全です。
file/directory move の TypeScript backend では、getEditsForFileRename が返すのは 参照側 text edits です。物理 move 自体は ChangePlan に別途追加します。directory move なら subtree の各 source file について base hash と destination mapping を確定し、returned edits が old/new path のどちらを指すかを snapshot mapping で正規化します。
symbol rename では providePrefixAndSuffixTextForRename:true を有効にし、各 location を概念的に:
text
Copy
replacement =
(prefixText ?? "") +
requestedNewName +
(suffixText ?? "")
として materialize します。findInComments / findInStrings は CLI option として明示的に expose し、default false を推奨します。文字列・コメント rename は semantic rename と textual rename の境界を広げるためです。
主要な pitfalls と推奨事項は以下に集約できます。
対象 repo への write prohibition は engine の「通常動作」に依存させない方がよいです。 Rope は ropefolder=None と write-related prefs を固定し、classic tsserver は ATA と logging を無効化します。その上で child process を read-only repository mount + network deny で sandbox すれば、将来の engine/plugin regression にも耐えます。
Rope の未作成 destination は shadow copy を正式 fallback にすることを推奨します。 pure VFS adaptation は Rope 内部の exists(), directory listing, module resolution 等まで偽装する必要があり、maintenance cost が高いです。shadow tree なら Rope が期待する filesystem semantics をそのまま利用できます。
shadow tree は resolution environment をコピーするのではなく再現する必要があります。 python_path, target interpreter, .venv site-packages, src source roots、editable install を考慮しないと Rope の symbol identity が変わります。
Rope の ChangeSet と tsserver の edits は「plan」ではなく engine-specific deltas です。 safe core へ渡す前に、最終 full contents、moves、creates、deletes、original bytes の SHA-256 へ正規化する方が concurrency safety と auditability が高いです。
base SHA-256 は engine が提供する old text ではなく、対象 repository snapshot の raw bytes から計算すべきです。 apply 時には現在 bytes を再 hash して mismatch なら atomic に拒否します。Rope の old_contents は preview 時未設定の場合があります。
TypeScript project identity を検証してください。 projectInfo の config が期待する tsconfig と異なるなら refactor を続行せず、--tsconfig / external-project path に切り替えるべきです。複数 tsconfig が同じ file を含む repository ではこれは correctness condition です。
TS7 は classic tsserver の version bump として扱わないでください。 legacy backend は lib/tsserver.js の実在と protocol capability で検出し、native TS7 は LSP backend として別実装にします。@typescript/typescript6 に tsserver.js がない実例があるため semver-only 判定は不適切です。
TS7 の file rename は native LSP に実装済みですが、Move-to-file parity は 2026-12-04 の本調査では完成を確認できません。 workspace/willRenameFiles は capability probe 可能ですが、top-level symbol move は native backend で action を実際に発見できた場合だけ enable するのが安全です。
Rope の syntax/runtime version mismatch は fail-fast にしてください。 PEP 695 等の Rope support 自体は 2026 年に改善しましたが、runtime parser より新しい grammar は別問題です。target syntax level 以上の Python runtime を backend prerequisite にする設計が安全です。
import rewrites は semantic correctness と diff minimality を分けて評価すべきです。 Rope では import style が変わる既知例があり、TS 側でも composite/project-reference 境界で file rename coverage の issue があります。preview では全 touched file を見せ、apply 後の validation を別工程にするべきです。
最終的な推奨構成は、Planner Backend → In-memory/Shadow VFS → canonical ChangePlan → independent Safe Apply Core です。Python/Rope backend は通常操作では get_changes() のみ、未作成 destination や composite move+rename では target 外 shadow tree を使用します。TypeScript classic backend は tsserver.js に query/refactor requests のみを送り、返された edits を VFS 上で full contents 化します。TypeScript 7 は classic backend の自動 fallback にはせず、native LSP の capability が確認できた feature だけを別 backend で提供する構成が、2026-12-04 時点の upstream 状況に最も整合しています。
