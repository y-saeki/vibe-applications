# draftpad の開発

draftpad をビルド・変更するための情報です。使い方やインストール方法は [README.md](./README.md) を参照してください。

フロントエンドは CodeMirror 6 で、比較ペインを開いたときの 2 ペイン表示は
[`@codemirror/merge`](https://github.com/codemirror/merge) の `MergeView` です。シェルは Tauri v2(Rust)です。
配布対象は macOS(Apple Silicon)と Windows(x64)の 2 つで、どちらも GitHub Actions でビルドします。

## 開発に必要なもの

| ツール | 備考 |
|---|---|
| [Rust](https://rustup.rs/)(stable) | `rustup` でインストール |
| Node.js 22 以降 | |
| [pnpm](https://pnpm.io/) 12 以降 | CI もこのバージョンを使います |
| macOS: Xcode Command Line Tools | `xcode-select --install` |
| Windows: Visual Studio Build Tools | 「C++ によるデスクトップ開発」を選択。Rust は MSVC ツールチェーンを既定にする |

詳細は [Tauri の Prerequisites](https://v2.tauri.app/start/prerequisites/) を参照してください。

## セットアップと実行

```sh
cd draftpad
pnpm install          # フロントエンドの依存を取得
pnpm tauri dev        # 開発モードで起動(フロントエンドを監視し、Rust 側を自動ビルド)
```

配布用ビルド:

```sh
pnpm tauri build
```

成果物は `src-tauri/target/release/bundle/` 以下に出力されます。

- macOS: `macos/draftpad.app`、`dmg/draftpad_<version>_aarch64.dmg`(Apple Silicon 向け)
- Windows: `nsis/draftpad_<version>_x64-setup.exe`

## 検証コマンド

```sh
pnpm typecheck                     # TypeScript の型検査(src/ と tests/)
pnpm lint:style                    # style.css がトークンだけで組まれているかの検査
pnpm build                         # フロントエンドのバンドル(dist/)
pnpm test:e2e                      # フロントエンドの E2E テスト
cd src-tauri && cargo fmt --check && cargo clippy --all-targets -- -D warnings && cargo test
```

`pnpm test:e2e` は初回だけブラウザの取得が必要です。

```sh
pnpm exec playwright install chromium webkit
```

## Pull Request のビルド

`draftpad/` を変更する Pull Request では、GitHub Actions が macOS / Windows の両方をビルドし、両方が成功すると
成果物へのダウンロードリンクを push のたびに新しいコメントで投稿します。ダウンロードには GitHub へのログインが
必要で、保持期限(コメントに書かれます)を過ぎるとリンクは無効になります。

## テスト

手元と CI で走るものは 2 つです。

| 対象 | 実行 | 場所 |
|---|---|---|
| フロントエンド(`src/`)の E2E | `pnpm test:e2e` | `tests/e2e/` |
| `state.json` の読み書き | `cargo test` | `src-tauri/src/state.rs` の `mod tests` |
| ウィンドウ位置を戻してよいかの判定と中央の計算 | `cargo test` | `src-tauri/src/window_position.rs` の `mod tests` |

### フロントエンドの E2E テスト

[Playwright](https://playwright.dev/) が `src/` をそのままブラウザで動かし、Rust 側だけを
`tests/e2e/harness/backend.ts` が `mockIPC` で差し替えます。`load_state` の返す状態・`platform`・`list_fonts`・
保存の失敗はテストごとに指定でき、アプリが呼んだ `invoke` は順番どおりに記録されます。

| Playwright の project | 実機での相手 |
|---|---|
| `chromium` | Windows の WebView2 |
| `webkit` | macOS の WKWebView |

`platform` を差し替えられるので、macOS 側の経路(メニューバーから届く `menu` イベント、`menu.spec.ts`)と
Windows 側の経路(アプリ内のキー処理、`shortcuts.spec.ts`)を Linux のランナー 1 台で確認できます。
比較ペインは `compare.spec.ts` で、開閉でウィンドウの大きさを変えないことは「`set_size` を呼ばない」ことで
確認します(ハーネスは `set_size` を知らないので、呼ばれれば失敗します)。

開発サーバは Content-Security-Policy を送らないので、ポリシー(`src-tauri/tauri.conf.json` の `csp`)が禁じる
読み込みはテストでは通り、インストールしたアプリでだけ失敗します。同じポリシーの下でページを開くのは
`tests/e2e/csp.spec.ts` だけなので、`data:` URI のような自分のファイル以外の読み込みを足したときはここに追います。

webview の外にあるものには届きません。次は実機で確認するしかなく、実機で見るべきものはこの一覧に絞られます。

- macOS のメニューバーそのもの、Windows のタスクバーメニュー(ジャンプリスト)
- 右クリックメニューそのもの(どちらもネイティブ)。webview の既定のメニューを止めたか、`show_context_menu` に
  何を渡したかまでは確認します。Windows 側の項目の絞り込みは届きません
- IME の未確定文字列と変換候補の位置
- 常に手前に表示・フルスクリーン・ウィンドウサイズが実際にどうなるか(`invoke` までは確認します)
- ウィンドウ位置が実際に戻るか、リセットでどこへ動くか(`state.json` に書く内容までは確認します)
- Windows のタイトルバーでの移動・ダブルクリックでの最大化・縁でのサイズ変更・最小化と最大化の結果
  (ボタンが `minimize` / `toggle_maximize` / `quit_app` を呼ぶことと、最大化ボタンの絵柄の切り替えまでは確認します)
- macOS の信号機ボタンが実際にどの高さにあるか(`load_state` の値に帯とボタンが合わせるところまでは確認します)
- 展開したドロップダウンの macOS での見た目。Playwright 同梱の WebKit は 26.0 で `appearance: base-select` は
  WebKit 27 からのため、該当テストは `CSS.supports()` を見て自分をスキップします。27 以降が同梱されれば自動で走ります
- コード署名していない配布物を各 OS が警告する挙動
- Windows インストーラの画面と挙動(`src-tauri/installer.nsi`)
- OS のクリップボードの中身(ハーネスが `plugin:clipboard-manager|read_text` を返し、挿入先までを確認します)

### CI

`draftpad.yml` のジョブは 3 系統が同時に走ります。`frontend`(E2E・型検査・`lint:style`。`ubuntu-latest`)、
`rust checks (macos-latest / windows-latest)`(`cargo fmt` / `clippy` / `cargo test`)、
`build (macos-latest / windows-latest)`(`pnpm tauri build` と成果物のアップロード。成果物リンクのコメントはこの後)です。
依存クレートは [`Swatinem/rust-cache`](https://github.com/Swatinem/rust-cache) でキャッシュし、Pull Request への
push でも書き込みます。E2E が落ちると run に `playwright-report` が添付されます。

失敗したテストは CI で 1 回だけ再実行します(1 回目の trace を残すため)。ただし `pnpm test:e2e` が
`--fail-on-flaky-tests` を渡すので、再実行で通ったものもジョブは赤になります。不安定なテストを緑の裏に隠さないためです。

バージョンの検査は別のワークフロー `.github/workflows/draftpad-version.yml` です。ラベルの付け外しでも走らせる必要があり、
`draftpad.yml` に足すとビルドまで巻き添えで走るためです。こちらは `paths` を書かず全 Pull Request で走り、
`draftpad/` 以下が変わっていなければ何もせずに通ります。スキップされたジョブはステータスを報告しないので、
required status check に指定してよいのはこちらだけです(`paths` で絞った `draftpad.yml` 側を指定すると、
対象外の Pull Request がマージできなくなります)。

## バージョニングとリリース

[セマンティック バージョニング](https://semver.org/lang/ja/)に従います。0.x の間は、ユーザーに見える機能の追加や
挙動の変更で minor を、修正だけなら patch を上げます。

バージョンの実体は `src-tauri/tauri.conf.json` の `version` の 1 箇所で、Release のタグ名・配布物のファイル名・
環境設定パネルの表示はここから決まります。`package.json` と `src-tauri/Cargo.toml` の `version` は参照されませんが、
同じ値に揃えます。`Cargo.toml` を書き換えたら `cargo update -p draftpad` で `Cargo.lock` も追随させてください。

`main` ブランチで `tauri.conf.json` の `version` が上がると、GitHub Actions が `draftpad-v<version>` タグの Release を
作り、上記の 2 つを添付します。上げずにマージするとタグが既にあるので Release は作られません。

Pull Request のビルドも、バージョンは Release と同じ `0.28.0` の形で、コミットのハッシュは付けません。
eleven-zip のインストーラが、ファイル名にハッシュを付けたときだけ Microsoft Defender に
`Trojan:Win32/Bearfoos.A!ml` として検出されたためです(#188)。どのコミットのビルドかは CI のコメントで確かめます。

### 上げ忘れを CI が止めます

`draftpad/` を変更する Pull Request は、次のどれかに当たると `draftpad-version.yml` が落とします。

- バージョンが base ブランチの先端と同じ、または古い
- `tauri.conf.json`・`package.json`・`Cargo.toml`・`Cargo.lock` のバージョンが食い違っている

リリースしない変更(ドキュメントだけ、CI だけ、など)には `no-release` ラベルを付ければ、据え置きでも通ります。
その場合、ビルド成果物のコメントが Release は作られないと警告します。

### 依存の更新

Dependabot の Pull Request の扱いはルートの `CLAUDE.md` のとおりです(`no-release` で自動マージし、
手で確かめる項目は次にこのアプリを変更する Pull Request でまとめて確認します)。draftpad 固有の点が 2 つあります。

- Tauri は Rust のクレートと npm のパッケージで major と minor が揃っていることを求めます。Dependabot では Rust 側の
  `tauri`・`tauri-*` と npm 側の `@tauri-apps/*` をそれぞれ `tauri` グループにしていますが、minor が変わる更新は
  片側だけ上がって落ちます。そのときは両側を同じ minor に揃える Pull Request を手で作り、マージ後に Dependabot の
  Pull Request へ `@dependabot recreate` とコメントします
- `webview2-com` と `windows` は Tauri(wry)が使うものと同じバージョンでなければ通らないので、Dependabot の対象から
  外し、Tauri を上げる Pull Request で合わせます。`cargo tree -d` でそれぞれ 1 つだけになっていれば合っています

### 署名していない配布物

配布物はコード署名・公証をしていないので、ダウンロードした macOS 版は初回に `com.apple.quarantine` 属性の解除が、
Windows 版はインストーラ実行時に SmartScreen の警告への対応が要ります(手順は README.md)。macOS Sequoia (15.0) 以降は
Control クリック →「開く」では回避できません。自分でビルドした `.app` には quarantine 属性が付かないので、開発中は不要です。

## アプリのアイコン

- `src-tauri/icon.svg`: `src-tauri/icons/` の PNG・`icon.icns`・`icon.ico` はすべてこの SVG の書き出しです。図柄は SVG を直して全部を書き出し直します。
- `src-tauri/icons/AppIcon.icon`: macOS 26 以降の Liquid Glass 用の Icon Composer のデータです。背景色と前景の 2 層(青い丸と白い I ビーム)を分けて持ち、光沢や透け感は OS に任せます。層の SVG は、`icon.svg` と同じ座標で角丸の枠だけを外したものです。

`bundle.icon` には `AppIcon.icon` を手元で変換した `src-tauri/icons/Assets.car` を入れています。`.icon` を渡すと Tauri がビルドのたびに `actool` を呼び、それが例外で落ちるためです([tauri-apps/tauri#15315](https://github.com/tauri-apps/tauri/issues/15315))。macOS 26 より前では `icon.icns` が使われます。

図柄を変えるときは `icon.svg` と `AppIcon.icon` の層の両方を直し、Xcode 26 以降が入った Mac の `draftpad/src-tauri/icons` で次を実行して `Assets.car` を差し替えてコミットします。

```sh
mkdir -p out && xcrun actool AppIcon.icon --compile out --output-format human-readable-text --errors \
  --output-partial-info-plist out/info.plist --app-icon AppIcon --include-all-app-icons \
  --enable-on-demand-resources NO --development-region en --target-device mac \
  --minimum-deployment-target 26.0 --platform macosx
mv out/Assets.car Assets.car && rm -r out
```

## 表示の設定(空白文字・インデントガイド・行番号)

3 つとも環境設定の項目で、`state.json`(`showWhitespace` / `showIndentGuides` / `showLineNumbers`)に残り、
`src/editor.ts` の Compartment で、エディタを作り直さずに差し替えます。どれも長さを持たず、本文のフォントサイズ
(設定項目)に合わせて伸び縮みするように作ってあります。

### 空白文字の表示

| 文字 | 付くクラス | 出どころ |
|---|---|---|
| タブ | `.cm-highlightTab` | `@codemirror/view` の `highlightWhitespace` |
| スペース (U+0020) | `.cm-highlightSpace` | 同上 |
| 全角スペース (U+3000) | `.cm-ideographicSpace` | `src/whitespace.ts` の `MatchDecorator` |

`highlightWhitespace` は全角スペースを通しません。日本語を書く道具でこれを落とすと、この設定を入れた人がいちばん
見つけたい文字が見えないままなので、同じ形の印を足しています。改行と文末には印を付けません(全行に並んでうるさいだけ、
[#79](https://github.com/y-saeki/vibe-applications/issues/79))。

印は `src/style.css` が描きます。点の半径と矢印の大きさは幅ではなく行の高さから取るので、半角と全角のスペースが
同じ大きさの点になります。`--whitespace` は半透明で、下にある地の色・検索の一致・選択範囲の色をわずかに受けます。
タブの矢印はスパンを切り抜いて描くので、スパンが子要素を持つと一緒に切り抜かれます。実際には空白文字の側が常に
内側ですが、その前提を `tests/e2e/preferences.spec.ts` が確かめています。

### インデントガイド

`src/indent-guides.ts` が、行頭の空白(スペースとタブだけ。全角スペースは数えません)の桁数を「インデント幅」で
割った商をその行の段数とし、段数を持たせた行デコレーションを付けます。端数は段を開きません。線は `tab-size` と
同じ位置に立ちます。

- **線は行の背景に描く**。文字側の飾り(`border-left` など)では高さが文字の高さになって破線になり、空の行には
  掛ける文字もありません。`src/style.css` が行の箱に繰り返しグラデーションで描き、渡すのは
  `--indent-guide-levels`(段数)と `--indent-guide-step`(1 段の桁数)の 2 つの数です。長さはスタイルシートが
  `ch` を掛けて作ります。等幅でないフォントでは `ch` とタブ・スペースの送り幅が揃わないぶん線がずれます
- **空の行**は前後にある「空白以外を含む行」のうち浅いほうの段数を取ります。その行自身の空白は消し忘れが多く、
  数えると線の本数が揺れるので数えません
- **折り返した行**にも線は同じ数だけ続きます。2 行目以降は字下げされない(CodeMirror の既定)ので、線が文字の後ろを通ります
- 組み立て直すのは表示中の行だけです

### 行番号

描くのは `@codemirror/view` の `lineNumbers()` で、自前では持ちません。CodeMirror の既定のガターが持つ地色と
本文との境の罫線は `src/style.css` で外し、列には数字だけを置きます。書体・太さ・サイズは `.cm-scroller` から継ぎます。

字の色 `--line-number` は `--whitespace` を参照で持ち、値を別に書きません。濃さの並びは
本文 > 行番号 = 空白文字の印 > インデントガイド です。Issue ([#88](https://github.com/y-saeki/vibe-applications/issues/88))
は「空白文字やインデントの可視化よりは強く」でしたが、実物を見比べて同値に決めました。数字は同じ値でも弱く見えますが、
それは承知のうえです。上げるときは印とガイドも一緒に動くので、3 つまとめて考えてください。

左右の余白は左が `--space-3`、右が `--space-1` です(列は一の位から読むので、狭いほうを本文側に置きます)。
頻繁に変えるものではないので、タイトルバーからは切り替えず、環境設定だけに置きます。

## 長い文字列の折り返し

本文は `EditorView.lineWrapping` で折り返しますが、ブラウザは他に折り返し位置がないときしか単語の途中で折らないので、
URL のような長い文字列が空白のあとに続くと丸ごと次の行へ送られます([#230](https://github.com/y-saeki/vibe-applications/issues/230))。
そこで `src/long-words.ts` が空白を含まない長い文字列に `.cm-longWord` を付け、`src/style.css` が
`word-break: break-all` を当てます。設定項目はなく常に有効です。

対象は空白以外の印字可能な ASCII 文字が 30 文字以上続く部分だけです(英単語より長く、URL より短い長さ)。
空白以外のすべての文字を対象にすると、空白のない日本語の文が丸ごと印に入り、文中の英単語まで途中で切れます。

`MatchDecorator` が調べるのは表示中の範囲と、編集した位置を含む文字列だけです。ヘッドレス Chromium での計測では、
URL を含む 3,000 行では差が出ず、空白のない約 40 万文字の 1 行で 1 文字の入力が約 48 ms から約 65 ms に増えました
(増えたのは印付けの分で、`word-break` のレイアウトではありません)。

## スクロールバー

縦のスクロールバーは draftpad が自分で本文の上に重ねて描きます(`src/overlay-scrollbar.ts`)。プラットフォームの
バーはレイアウトの一部で、出入りのたびに本文の幅と折り返し位置が動くためです
([#85](https://github.com/y-saeki/vibe-applications/issues/85))。重ねる指定はどのエンジンにもないので、
`src/style.css` がプラットフォームのバーを消します。消すのに `scrollbar-width` と `::-webkit-scrollbar` の 2 つを
書くのは、前者が Safari 18.2 以降のものだからです。

対象は下書き(1 ペインなら `.cm-scroller`、比較ペインの間は `.cm-mergeView`)と環境設定パネルです。ペインを
作り直すときは古いバーを `destroy()` で外し、新しい箱に付け直します。Windows で展開した `<select>` のリストは
webview のバーのままです。

### 横のバーは描きません

プラットフォームのバーは縦横まとめてしか消せないので、横に溢れる中身があると手が届きません。下書きは全行が
折り返し、環境設定パネルは入力欄の列を `minmax(0, 1fr)` にして横に溢れないようにしています(`1fr` だけだと
下限が入力欄の min-content 幅になり、最小のウィンドウ幅で行がパネルの外へ出ます)。

これは E2E テストで固定してあります。下書き側(`editing.spec.ts`)は `scrollWidth === clientWidth` を、
パネル側(`preferences.spec.ts`)は `tauri.conf.json` の `minWidth` で「どのコントロールもパネルの content edge を
越えないこと」を見ます。パネルで `scrollWidth` を使わないのは、WebKit がネイティブの `<select>` のところでパネルを
11px ほど広く測るためです。どちらかが溢れて CI が落ちたら、溢れないように直すか、横のバーを足します。

### 長さを決めるのはスタイルシート

`src/overlay-scrollbar.ts` が渡すのは `--scrollbar-cover`(見えている割合)と `--scrollbar-progress`(送った位置)の
2 つの数だけで、つまみの長さと位置は `src/style.css` が組み立てます。つまみは `--scrollbar-thumb-min` より短くしません。
この最小長を `style.css` が 2 回書いているのは、カスタムプロパティの中の `var()` が宣言した要素で解決され、`:root` に
まとめると割合が常に 0 になるためです。

バーは `position: fixed` で、`overlay-scrollbar.ts` が毎回置き直します。環境設定パネルのバーだけはダイアログの中に
入れます(トップレイヤーの上に描けるものはないため)。

### 出ている条件

- バーを出すのはスクロールだけで、止めてから `IDLE_MS` 後に消えます。出るときは 120ms、消えるときは 480ms の
  フェードです。`prefers-reduced-motion: reduce` ではフェードを切ります
- つまみにポインタが乗っている間は出したままにします。ポインタが対象の上にあること自体は条件にしません
  (書いている間ずっとそこにあるので、消えなくなります)
- ポインタを受け取るのは出ている間のつまみだけです。消えたバーの下にある行末の余白のクリックを奪わないためです。
  つまみはドラッグでき、溝のクリックには何も割り当てていません

## 比較ペイン

ペインのバー右端のボタン(`src/pane-bars.ts`)、メニューの「テキストを比較する」、`Mod+\` で右にペインが増えます。
1 ペインは素の `EditorView`、2 ペインは `MergeView` で、左が `a`、右が `b` です(`src/editor.ts`)。ペインの幅は
ウィンドウの半分ずつで固定です。

### 作り直しで切り替える

`MergeView` は自分で作った状態しか受け付けないので、開閉のたびにエディタを作り直し、残る側の文書・選択範囲・設定を
持ち越します。設定の `Compartment` は両ペインで共有し、変更は全ペインに dispatch します。

- 開くときは 1 ペインの履歴を左ペインへ持ち越します(`historyField.init`)。右ペインは左のコピーで、履歴は空から
  始まります。開いたこと自体は元に戻す対象にしません(戻しすぎで比較相手を失うため)
- 閉じたあとは、残ったペインの履歴が空で文書が閉じた時点と同じなら、「元に戻す」で 2 ペインを作り直します
  ([#94](https://github.com/y-saeki/vibe-applications/issues/94))。履歴は既定で 100 段で古い段を捨てるので、
  空かどうかだけでなく文書も比べます。控えは最後に閉じた 1 回分で、ペインを開くと捨てます
- `Mod+Z` は `historyKeymap` より前のキーで受け、作り直しは処理が終わってから(microtask)行います。そのキーを
  処理しているビュー自身を破棄するためです。メニューと右クリックの「元に戻す」も `Editor.undo` から同じ処理に入ります
- 開いた直後はキーボードを右ペインに移し(比較相手を貼る場所で、そのまま `Mod+W` で戻れます)、閉じたら残ったペインに戻します

### パネルはペインの中に

検索・置換パネルは CodeMirror の bottom パネルのまま、各ペインのエディタの中に付きます。パネルは `position: sticky` で、
いちばん近いクリップする祖先に対して効くので、`MergeView` が各ペインに付ける `overflow: hidden` を `style.css` で
`visible` に戻しています(幅の下限は `min-width: 0`)。パネルの高さはペインの末尾に足されるだけなので行の対応は
ずれません。ペインの外にパネルの行を出すと、開いていない側の下に常に空白が出ます。

検索パネルはキャレットのあるペインにだけ開きます。「大文字小文字を区別」「正規表現」は 1 つの設定で、片方で
切り替えるともう一方にも `setSearchQuery` で送ります(microtask の後。検索語はペインごと)。

### ウィンドウの大きさ

開いても閉じてもウィンドウの大きさは変えません。開閉でウィンドウの幅を 2 倍 / 半分に
する方式は、フルスクリーンや最大化中の扱いが決まらず、途中の描画の乱れも抑えきれないためやめました(#111)。

半分ずつをきっちり保つため、仕切りは `border` ではなく、バーの行とペインの箱それぞれの `::after` で描く 1px の線です
(`border` はどちらかのペインから 1px 減らし、右ペインの `box-shadow` はダークテーマで左ペインの面に隠れます)。
変更行の左端の帯も gutter(`gutter: false`)ではなく行の `box-shadow: inset` です。`compare.spec.ts` が両ペインと
本文の幅を見ています。

### 差分の計算と表示

`@codemirror/merge` の差分は文字単位なので、そのままだと末尾に足した行の向かいに空きが出ず、3 文字未満の共通行が
前後の変更に併合されます。そこで `src/linediff.ts` が VS Code と同じく、先に行同士を対応付け(各行を 1 文字に
置き換えて `diff` にかけます)、各ブロックの中で `presentableDiff` をかけて文字単位の印にします。区別できる行の種類が
63,488 を超えたときだけ、パッケージ本来の計算に戻します。

`MergeView` に chunk を差し込む口はないので、`installLineDiff` が `Chunk.build` / `Chunk.updateA` / `Chunk.updateB` を
差し替えます。パッケージの更新で呼び方が変わると黙って元の挙動に戻るので、`compare.spec.ts` の行アキのケースが番人です。
差し替え後は編集のたびに全文を計算しますが、似た 2 つのテキストなら大きくても数 ms から数十 ms です。

- **モード**。右ペインのバーの「行単位」「文字単位」は `highlightChanges` のオフ / オンで、計算は同じです。
  `state.json` の `diffMode` に `"line"` / `"char"` / `"preview"` で残ります
- **プレビュー**は塗りも斜線も出しません。chunk を 1 つも作らないと `MergeView` がスクロールに合わせて空きを挟むので、
  `wholeTexts` の印を付けた `diffConfig` で全文を 1 つの chunk にし、その塗りと spacer を `.diff-preview` の下で消します。
  `MergeView` は編集時しか chunk を計算し直さないので、プレビューの出入りでは `Editor.rebuildMerge` で作り直し、
  本文・キャレット・履歴・検索パネル・スクロール位置・キーボードの位置を引き継ぎます
- **打ち切り**。既定の `scanLimit: 500` では 1 行おきに変わる程度の 200 行でも 1 つの chunk に潰れるので外し、
  `DIFF_TIMEOUT_MS`(500ms)の時間で打ち切ります。この予算を行単位と各ブロックの文字単位で分け合い(`budget`)、
  超えたら残りを粗い計算で埋めます(README の制限事項の「大まかな色付け」)
- **`+N` / `−N`** は chunk ごとの右と左の行数の合計です(両側で変わった行は 1 行減って 1 行増えた、と数える git の
  numstat と同じ)。プレビューでは通常の `diffConfig` で `Chunk.build` を呼び直して数えます。更新の通知口がないので、
  左ペインの `updateListener` で `getChunks(state)` の配列が替わったかを見ます

### レイアウト

`MergeView` はスクロールを同期せず、各エディタを内容の高さまで伸ばし、chunk の高さの差を spacer(`.cm-mergeSpacer`)で
埋めて、外側の `.cm-mergeView` 1 つをスクロールさせます。spacer は空行と見分けが付くよう `--border` の斜線で塗ります。
短いほうのペインの下をクリックしてもキャレットが入るよう、`.cm-mergeViewEditor` を縦の flex にしています。

### キー

`Mod+\`(VS Code の「エディターの分割」)は開く専用です。閉じるキーは増やさず、`Mod+W` を「いちばん内側の閉じられる
ものを閉じる」にしてあります(2 ペインならキャレットのあるペイン、1 ペインなら終了)。環境設定パネルを開いている間は
ペインの開閉は何もしません。macOS のアクセラレータは `CmdOrCtrl+Backslash` です。

### `state.json` のフィールド

`compare`(2 ペインか)、`compareText`(右ペインの本文。1 ペインでは空)、`diffMode` の 3 つです。`text` は 2 ペインでは
左ペインで、左を閉じて右が残ったときは右の本文が `text` になります。3 つが無い古いファイルは 1 ペインで開きます。

## プラットフォーム固有の実装

キーボードショートカットは、macOS ではメニューバーのアクセラレータ、Windows(メニューバーなし)ではアプリ内の
キー処理で実装します(割り当ては「キーボードショートカットの割り当て」)。

元に戻す / やり直すだけは両方とも CodeMirror のキーマップが処理します。`historyKeymap` は `Ctrl+Shift+Z` を Linux にしか
割り当てないので `src/editor-keymap.ts` で明示しています。macOS の「編集」メニューの定義済み項目は WKWebView の undo
マネージャを動かしてエディタの履歴に触れないので、この 2 つはコマンド表へ転送する項目にしています。

「プレーンテキストとして貼り付け」(`⌘ ⇧ V` / `Ctrl + Shift + V`)は、`tauri-plugin-clipboard-manager` でクリップボードの
テキストを読んでエディタに挿入します(`capabilities/default.json` が許すのは `clipboard-manager:allow-read-text` だけ)。
`navigator.clipboard.readText()` は、WKWebView が確認の「ペースト」ボタンを、WebView2 が権限の確認を挟むので使いません。
macOS の定義済みの貼り付け項目は `⌘ V` 固定なので、「編集」に専用の項目を足しています。検索欄や環境設定の入力欄に
キーボードがある間は何もしません(`Editor.hasFocus`)。

Windows のジャンプリストの項目は draftpad をもう一度起動するショートカットで、起動済みなら 2 つ目のプロセスが引数を
既存のウィンドウへ渡して終了します(Windows 版は多重起動しません)。ジャンプリストは起動のたびにアプリ自身が登録し直すので、
インストーラは関与しません。

### ウィンドウの位置

位置は `state.json` の `windowX` / `windowY` に残り、起動時に `src-tauri/src/window_position.rs` が大きさの後に戻します。
値はプラットフォームの画面座標(macOS はポイント、Windows はピクセル)です。Tauri は macOS でもピクセルで返し、
倍率の違うディスプレイをまたぐとずれるので、macOS ではポイントに戻して記録・比較します。記録は `src/main.ts` の
`onMoved` で、最大化・フルスクリーン・最小化の間は記録しません(Windows は最小化したウィンドウを -32000 に置くため)。

戻すのは、タイトルバーの掴める分(幅 100・高さ 24)がどれかのディスプレイの作業領域に収まるときだけで、収まらなければ
中央に置きます。

「ウィンドウ位置をリセット」は、ポインタのあるディスプレイの作業領域の中央へ、大きさを変えずに動かします
(作業領域より大きければ左上を揃えます)。Windows ではジャンプリストの「設定」の下、macOS では「ウインドウ」メニューにあり、
どちらも Rust 側で処理します。Windows で起動していないときに押すと、リセット後の位置で起動します。

macOS の「ウインドウ」メニューは `set_as_windows_menu_for_nsapp` で AppKit に渡し、ウインドウの一覧と「移動とサイズ変更」
(macOS 15 以降)を AppKit に足させています。`⌘ M` はショートカットでは変更不可の側です。

### ウィンドウとメニューの細部

- **IME の位置(Windows)**。キャレットを持つ要素がないまま操作対象になると、変換候補が画面左上に出ます。そのため
  ウィンドウは `visible: false` で起動し、エディタにフォーカスを移してから `src/main.ts` が表示します(`lib.rs` には
  10 秒後に表示するフォールバックだけあります)。操作対象に戻ったときにフォーカスがなければエディタへ戻します
- **オートフィル(Windows)**。WebView2 は入力欄に「保存された情報」の候補を出すので、起動時に
  `IsGeneralAutofillEnabled` と `IsPasswordAutosaveEnabled` を false にします(`src-tauri/src/autofill.rs`)
- **「編集」メニュー(macOS)**。AppKit が Writing Tools・AutoFill・「音声入力を開始…」「絵文字と記号」を勝手に足すので
  外します(`src-tauri/src/edit_menu.rs`)。後ろ 2 つは `NSDisabledDictationMenuItem` / `NSDisabledCharacterPaletteMenuItem`
  を `registerDefaults` で登録し(設定ファイルには何も残りません)、前の 2 つは `RunEvent::Ready` で、draftpad 自身の
  最後の項目(「検索・置換」)より後ろを全部取り除きます

### 右クリックメニュー

出すのはテキストを編集できる場所(下書きと、検索・置換 / 環境設定のテキスト入力欄)だけです。Windows は
`ICoreWebView2ContextMenuTarget` の `IsEditable`、macOS はページ側で `contextmenu` の `target` を見て判定します。

- **Windows** は `ContextMenuRequested` で WebView2 自身のメニューの項目だけを差し替えます(`src-tauri/src/context_menu.rs`)。
  残すのは `undo` `redo` `cut` `copy` `paste` `selectAll` で、消す物ではなく残す物を並べているのは、Edge が後から足す
  項目を勝手に出さないためです。デバッグビルドでは `inspectElement` も残します(Windows で開発者ツールを開く手段はこれしかないため)。
  「検索・置換」は `CreateContextMenuItem` で足し、`CustomItemSelected` をコマンド表へ転送します
- **macOS** の WKWebView のメニューは項目単位で削れません(`WKMenuItemIdentifier` が「切り取り」「すべてを選択」
  「フォント」「サービス」などに付かないため)。そこで `src/context-menu.ts` が `contextmenu` を `preventDefault` し、
  Tauri のネイティブメニューを位置を渡さずに `popup` で出します(`src-tauri/src/menu.rs` の `show_context`)。
  切り取り・コピー・貼り付け・すべてを選択は定義済み項目ですが、muda のラベルは英語なので日本語のラベルを自分で書きます。
  定義済み項目は灰色にできません。元に戻す・やり直す・検索・置換は `show_context_menu` の 3 つの真偽値で灰色にします
- 「検索・置換」は Windows では常に押せるので、コマンド表の `openSearch` 自体が環境設定パネルの開閉を見ています
- macOS で選択範囲の外を右クリックすると単語が選択されるのは WebKit の標準どおりで、そのままにしています

### タイトルバー

「常に手前に表示」と環境設定のボタンはタイトルバーに置きます。

macOS は枠を残してタイトルバーを透明なオーバーレイにし(`titleBarStyle: "Overlay"` と `hiddenTitle`)、信号機ボタンが
乗る帯 `#titlebar` はページの一部です。2 つのボタンは右端で、ピンが外側です。信号機ボタンの縦位置はリリースで違うので、
`load_state` が閉じるボタンの中心の高さを返し(`src-tauri/src/traffic_lights.rs`)、`src/main.ts` が `--titlebar-height` を
その 2 倍にします。読めなければ `style.css` の 28px です。AppKit はメインスレッドでしか答えないので、`load_state` は
`async` にしません。

Windows にはオーバーレイの設定がないので、`lib.rs` の `set_decorations(false)` で枠を外し、タイトルバーを丸ごとページが
描きます(左端にピンと環境設定、右端に最小化・最大化・閉じる。アイコンとアプリ名は出しません)。`tauri.conf.json` の
`decorations` で外さないのは、macOS では枠が要るためです。

- **移動**。`data-tauri-drag-region="deep"` で帯のどこでもドラッグでき、ダブルクリックで最大化します
- **ウィンドウのボタン**。`src/titlebar.ts` が `minimize` / `toggle_maximize` を呼びます。閉じるボタンは `Ctrl + Q` と同じ
  終了処理で下書きを書き出します。最大化ボタンは `resize` のたびに `isMaximized` を聞き直して絵柄を替えます。3 つとも
  フォーカスを取りません
- **失うもの**。Windows 11 のスナップレイアウトはネイティブのボタンにしか出ません
- **環境設定パネル**を開いている間はタイトルバーも暗幕の下に入り、ボタンは押せません

### Windows インストーラ(NSIS)

自動アップデートがないぶん、手動の入れ直しが軽く済むようにインストーラへ手を入れています。`tauri.conf.json` の
`bundle.windows.nsis.template` で `src-tauri/installer.nsi` を指し、Tauri のテンプレートを置き換えています。

`src-tauri/installer.nsi` は Tauri の
[`installer.nsi`](https://github.com/tauri-apps/tauri/blob/tauri-cli-v2.12.2/crates/tauri-bundler/src/bundle/windows/nsis/installer.nsi)
(`@tauri-apps/cli` v2.12.2)の写しで、次の 4 点だけを変えています。変更箇所には `; draftpad:` で始まるコメントがあります。

| 変更 | 内容 |
|---|---|
| 更新方法の既定 | 旧バージョンを検出したときのラジオボタンで、「アンインストールしてから入れる」ではなく「上書きする」を最初から選んでおきます |
| 起動中の draftpad | 確認ダイアログを出さずに終了させます。インストーラ・アンインストーラのどちらも |
| インストール後 | ログの画面で止まらず、完了画面まで自動で進みます |
| デスクトップショートカット | 完了画面のチェックボックスは、上書きインストールのときだけ外した状態で出します。新規インストールと、アンインストールを挟んだときは従来どおり入った状態です |

写しているのは `installer.nsi` 1 ファイルだけです(`utils.nsh` や言語ファイルは Tauri が書き出すもの)。`@tauri-apps/cli` を
上げたときは上流の同ファイルと diff を取り、変更を取り込んでください。テンプレートが壊れていれば Windows の `build` ジョブが失敗します。

## UI の寸法と色

タイトルバー・ペインのバー・検索パネル・環境設定パネル・比較ペインの印は、`src/style.css` の `:root` にある
カスタムプロパティだけで組み立てます。UI ライブラリも別のデザインガイドラインもなく、トークンの一覧そのものが仕様で、
`pnpm lint:style` がそれを守らせます。値はここに書きません(CSS が唯一の出どころです)。

| ファミリ | トークン | 役割 |
|---|---|---|
| 文字サイズ | `--font-size-title` / `-body` / `-caption` | 環境設定の見出し / パネル本文 / ペインのバーとバージョン表示 |
| 書体 | `--ui-font`、`--font-mono` | UI 全体 / バージョン表示。数の段階ではないので、予算の数え方も他と別です |
| 余白 | `--space-1` 〜 `--space-5` | 4px 刻みの 5 段。コントロール同士、バーとパネルの内側、グループ同士 |
| 角丸 | `--radius-sm` / `-md` / `-lg` | 部品の大きさに対応した 3 段(チェックボックスとアイコンボタン / 高さ `--control-height` のコントロール / パネル) |
| 寸法 | `--control-height`、`--control-height-search`、`--checkbox-size`、`--toggle-width`、`--toggle-size-search`、`--glyph-size`、`--icon-size`、`--titlebar-icon-size`、`--icon-button-size`、`--bar-height`、`--titlebar-height`、`--caption-button-width`、`--scrollbar-size`、`--scrollbar-thumb-size`、`--scrollbar-thumb-min` | コントロールとバーの大きさ、Windows のタイトルバーのウィンドウボタンの幅、スクロールバーの溝とつまみ |
| レイアウト | `--field-width`、`--field-width-narrow`、`--field-width-search`、`--button-width-search`、`--label-width`、`--panel-width`、`--panel-inset`、`--language-width`、`--mode-width`、`--count-width`、`--count-width-narrow` | 入力欄・ラベル列・検索パネルと環境設定パネルの配置と、ペインのバーの 2 つのセレクタの下限幅、文字数・行数の数字を収める枠の幅 |
| パレット | `--bg`、`--fg`、`--muted`、`--muted-strong`、`--placeholder`、`--border` など | 色、影 2 段(`--shadow-panel` / `--shadow-popup`)、描き込む印 8 枚(✓ / シェブロン上下 / × / 横棒 / Aa / .* / タブの矢印)、空白文字の印(`--whitespace`)、インデントガイドの色(`--indent-guide`)、行番号の色(`--line-number`)、スクロールバーのつまみの色 2 段(`--scrollbar-thumb` / `--scrollbar-thumb-hover`)、Windows のタイトルバーの閉じるボタンの赤とその上の × の色(`--caption-close` / `--caption-close-fg`。どちらのテーマでも Windows 自身の色のままです)、比較ペインの印の色 6 つ(`--diff-a-line` / `-text` / `-mark` と `b` 側。左が赤系、右が緑系で、行の地色・文字の印・行端の帯と `+N` / `−N` の文字色)と、`src/indent-guides.ts` と `src/overlay-scrollbar.ts` が入れる 2 つずつの数(`--indent-guide-levels` / `--indent-guide-step`、`--scrollbar-cover` / `--scrollbar-progress`。色でも長さでもありませんが、ファミリにも入らないのでここで数えます) |

基準は Windows 11 のメモ帳のステータスバーで、寸法は両 OS で共通です。OS ごとに変えるときは
`:root[data-platform="macos"]` でトークンを上書きします(`--titlebar-height` がそうです)。タイトルバーの帯は
ペインのバーと同じ `--panel` で塗り、間に線を引かず 1 本に見せます。

エディタ本文のフォントサイズは設定項目なのでトークンに含めません。CodeMirror が描く部分の色は `src/dark-theme.ts` にあり、
構文ハイライトの色だけは意図的に直値です(パレットとは別の体系)。

### アイコンと淡い文字

- 擬似要素にしか届かない印(✓・シェブロン・×・横棒・Aa・.*)は CSS の画像、HTML から触れるもの(ピン・スライダー)は
  SVG です。×・「前へ」「次へ」・「Aa」「.\*」を文字で置かないのは、フォントによって字形の中心や送り幅が変わり、
  枠の中央に揃わないためです。CodeMirror が文字を書き込むボタンは文字を `font-size: 0` で畳んでマスクを被せ、
  消えた読み上げ名は `src/search-panel.ts` が `aria-label` に移します(トグルは `label` の文字が残るので不要)
- 印の線の太さは 16×16 の viewBox で 1.4〜1.5 に揃えます。1 枚だけ太くすると別の出どころに見えます
- タイトルバーのピンとスライダーだけは、Windows の自前のウィンドウボタン(1px の線)に合わせて太さ 1 の線だけで描き、
  `--titlebar-icon-size`(20px、viewBox も 20×20)で描きます。スライダーの横線は y を .5 に置いてにじませず、ピンは
  重心が上に寄るので 1px 下げています。スライダーのつまみは円の内側を透明にし、下地色の円で線を隠しません
  (ホバーで下地が変わるとつまみの中だけ色が残るため)
- シェブロンと `--close-icon` はマスクで `currentColor` で塗れますが、`--check-mark` と `--minus-mark` は `input` の
  擬似要素の背景なので色を焼き込み、テーマごとに 2 つずつ持ちます。`--check-mark` はチェックボックスとトグルで共用です
- `--muted-strong` は環境設定のグループ見出しだけに使います(`--muted` では沈み、`--fg` では項目名と同じ強さになる)。
  上下関係は文字サイズではなく太さと字間で示します
- プレースホルダは `--muted` ではなく `--placeholder` です(同じ色だと入力済みに見える)。どちらのテーマも背景に対して
  約 3.3:1 です

### 検索パネル

パネルは CodeMirror が組み立てるので、`src/search-panel.ts` が出来上がったパネルに後から手を入れます(足すのは件数の
`span` 2 つと「選択範囲」ボタンだけ)。

- **配置**は 2 行 2 列のグリッドで、`style.css` の `grid-area` だけで決めます。DOM と Tab の順序は CodeMirror のままです。
  ボタン 5 つは同じ幅で、「前へ」は「置換」の上、「次へ」は「選択範囲」の上に来ます。狭いときは 1 列に畳みます
- **大きさ**はパネル自身に `--font-size-caption` と `--control-height-search` を当てて一回り小さくします
- **件数**は `SearchQuery` のカーソルで数え、検索語かオプションが変わったときと入力が 100ms 止まったときだけ数え直します。
  「2 / 3 件」の左の数字は、選択範囲が一致とぴったり重なるときだけ出ます
- **一致なし**は書きかけの正規表現も含めて色を変えません
- **置換した件数**は「すべて」「選択範囲」のトランザクション(`userEvent` が `input.replace.all`)の変更範囲の数で、
  置換欄の右端に出し、下書きか検索語が変わったら消します
- **無効化**。一致が 0 件なら「前へ / 次へ / 置換 / すべて」を `disabled` にします。「選択範囲」は、選択範囲の中に
  一致が丸ごと 1 つ以上あるときだけ押せます(判定は数え上げ済みのリストへの包含で、数え直しません)
- **選択範囲だけの置換**は、`SearchQuery.getCursor(state, from, to)` で範囲内の一致を集め、1 つのトランザクションで
  置換します。`SearchQuery` の `test` で絞ると、`\n` を含む検索語の `MultilineRegExpCursor` が弾かれた一致を見つけ直して
  走査が止まるので使えません(@codemirror/search 6.7.2 時点)。置換文字列の規則(`\n` などのエスケープ、`$1` / `$&`)は
  取り出せないので `src/search-panel.ts` に同じものを書いてあります
- **置換後のフォーカス**。ボタンを押したときだけ下書きにキーボードを戻し、直後の取り消しが置換に掛かるようにします。
  置換欄での Enter では戻しません(次の Enter が下書きの改行になるため)

### ドロップダウン

`appearance: base-select`(Chromium 135 / WebKit 27 以降)で展開したリストを CSS で組めますが、**指定しているのは
Windows だけです**。`:root[data-platform="windows"]` で囲み、macOS は Safari が 27 以降になっても macOS 自身のメニューの
ままにします。囲まないと、OS を更新した人の手元で見た目が勝手に入れ替わります。

- 行の間隔は `option` の `margin-block`(`--space-1`)です。詰めるとフォーカス行とホバー行のハイライトが 1 つの
  ブロックに見えます。`::picker(select)` に `display` を書くと閉じたピッカーの `display: none` に勝ち、起動時から全部の
  リストが開いたままになるので `gap` は使えません(`dialog:not([open])` と同じ罠、`editing.spec.ts` が見ています)
- エンジンが未対応なら宣言ごと無視されてプラットフォームのメニューが開きます。`editing.spec.ts` は `CSS.supports()` ではなく、
  セレクトに base appearance が実際に乗ったかで判定します(前者は macOS でも true になるため)
- 矢印は `::picker-icon` に `--chevron-down` を `currentColor` でマスクして塗ります
- base-select は選択中のラベルの幅に縮むので、ペインのバーのセレクトに `--language-width` の下限を与えます(Windows だけ)

### `pnpm lint:style` が見ているもの

`lint-style.mjs`(依存なし)が `src/style.css` を読んで、次に当たると落ちます。

- `:root` の外に 3px 以上の長さが書かれている(罫線とフォーカスリングの 1〜2px だけは許します)
- `:root` の外に色が直接書かれている
- `:root` の外でトークンを宣言している(在庫が 2 つに割れるため)
- 宣言したのに使われていないトークンがある
- `var()` で参照しているのに宣言がないトークンがある(CSS は未定義のカスタムプロパティをエラーなしで無視するので、綴り間違いに気付けません)
- ファミリの値の規則から外れている。余白は 4 の倍数、文字サイズは 11〜18px の整数、角丸は 8px 以下の偶数、
  それ以外の長さは 4 の倍数
- ファミリの個数が予算を超えている

`--ui-font` と `--font-mono` はどの予算にも数えません。見ているのは px / em / rem だけで、`50vh` のようなビューポート基準の
値はトークンにせず直接書きます。検査が黙って通るようになるのを防ぐため、実行のたびにまず末尾のフィクスチャ(各ルールに
1 つずつ、報告されるはずの最小の CSS)に対してルールを走らせ、報告されなければ落ちます。ルールを変えたらフィクスチャも直します。

### トークンを足すとき

個数の予算は `lint-style.mjs` の先頭にあり、上限は現在の個数そのままなので、1 つ足すには予算も上げます。上げるのは
構いません。1 行の差分としてレビューを通ります。機械で決められないことが 3 つ残ります。

- **既存で足りないか。** 1〜2px の違いで新しい値が欲しくなったら、たいてい既存に寄せたほうが揃います。足す前に試してください
- **どのファミリか。** 段階のあるもの(文字サイズ・余白・角丸)は序数か大小で、役割が 1 つのもの(`--label-width` など)は用途で名付けます
- **1 箇所しか使わない値をトークンにするか。** します。ただし予算を食うので、既存で足りるならそちらが先です

## 環境設定パネル

環境設定は `<dialog>` を `showModal()` で開きます。トップレイヤーに置かれるので、CodeMirror の検索バー(`z-index: 300`)や
ツールチップ(`z-index: 500`)と `z-index` を競わずに済み、背面の操作不能もブラウザが保証します。`src/style.css` に
`z-index` が 1 つもないのはこのためです。

- `dialog:not([open]) { display: none }` は作成者スタイルの `display` に負けるので、`#preferences` の表示切り替えを明示しています
- 暗幕は `::backdrop` ではなくダイアログ自身の背景で描きます。`::backdrop` がカスタムプロパティを継承するのは Safari 17.4 からです
- `showModal()` は Safari 15.4 以降です。Safari を一度も更新していない macOS 11 では環境設定が開けません

9 項目は「編集」「表示」の 2 グループの `<fieldset>` + `<legend>` で、既定の枠線と余白を消し、間に区切り線を 1 本だけ描きます。
DOM の順序がタブ順なので、並べ替えは `preferences.spec.ts` のタブ順のケースが押さえています。

パネルは「一般」と「ショートカット」の 2 タブで、スクロールするのは `.panel-body` だけです(見出し・タブ・絞り込み欄・
「すべて初期設定に戻す」はスクロールの外。`#preferences[data-tab]` で出し分けます)。スクロールバーは `.panel-body` に付け、
中身の `.panel-content` の大きさも監視します(`.panel-body` の高さはタブを替えても変わらないことがあるため)。前回閉じたときの
タブで開き(起動中だけ)、キーボードは WAI-ARIA のタブのパターンです。

### 真偽値のコントロール

環境設定の真偽値はトグルで描きます。切り替えた瞬間に効く設定で、チェックボックスは「これから送信するもの」に見えるためです。
タイトルバーの「常に手前に表示」は押し込み式のボタンなので、トグルの規則は `#preferences` の中だけに掛けます。

中身は `<input type="checkbox">` のままで、`appearance: none` の枠と `::before` のノブで描くので、ラベル・`change`・
読み上げは素のチェックボックスと同じです。状態はノブの位置・色(`--toggle-knob` / `--accent`)・印(横棒 / ✓)の 3 つで示し、
「オン」「オフ」の文字は使いません。オフのノブが枠から浮いて見えることが条件で、ライトは `--border` の輪郭、ダークは
`--control-active` と `--control-bg` の明度差で担保します(ダークでノブを暗くすると穴に見えます)。ノブは `translate` で動かし
(`margin-inline-start: auto` は補間できない)、`prefers-reduced-motion: reduce` では遷移を切ります。

## キーボードショートカットの割り当て

一覧と既定のキーは `src/shortcuts.ts` の 1 箇所で、変更できるもの(`SHORTCUTS`)と見せるだけのもの(`FIXED`)があります。
環境設定のタブ・Windows のキー処理・macOS のメニューバー・CodeMirror のキーマップはどれもここから読みます。

変更できないのは次のどちらかです。

- クリップボード・すべてを選択・元に戻す / やり直す・カーソル移動・改行・削除・Tab。OS のどのテキスト欄でも同じに働くキーで、
  動かすと下書きを操作できなくなります
- macOS の定義済み項目(切り取り・コピー・貼り付け・すべてを選択・隠す・フルスクリーン)。muda はこれらのアクセラレータを
  差し替えられません(フルスクリーンは Windows (F11) では変更できます)

一覧にあるのは実際に何かが起きるキーだけです。複数選択を無効にしているので、CodeMirror 標準の `Mod-Shift-l` と
`Mod-Alt-ArrowUp` / `Down` はキーマップごと外しています。

### キーの表記

組み合わせは `src/keys.ts` の 1 つの形式で持ちます。修飾キーを `Ctrl` `Alt` `Shift` `Mod` の順に並べ、最後のキーと `+` で
つなぎます(`"Shift+Mod+V"` `"Alt+ArrowUp"` `"F11"`)。`Mod` は macOS では ⌘、それ以外では Ctrl で、`Ctrl` は macOS の
Control キーだけを指します。

- Shift は必ず明示し、記号は Shift を押さない側の文字で書きます(`⇧⌘\` は `"Shift+Mod+\"` で、`"Mod+|"` ではありません)。
  押されたキーの記号は `keyCode` の表(w3c-keyname の `base`)から引きます(macOS の Option は文字を変えるため)。
  Windows の Ctrl+Alt だけは AltGr と区別できないので、打たれた文字をそのまま使います
- 登録できるのは、Shift 以外の修飾キーを含む組み合わせか F1〜F12 です(muda は F12 までしか読めません)
- 同じ形式から表示(`⇧⌘V` / `Ctrl+Shift+V`)・CodeMirror のキー名(`Shift-Mod-v`)・muda のアクセラレータ
  (`CmdOrCtrl+Shift+V`)を作ります。muda は `+` で分割するので、記号は名前で書きます(`Comma` `Backslash` など)

### どこが処理するか

- アプリのコマンド(`src/commands.ts`)は、macOS ではメニューのアクセラレータ、Windows では `src/main.ts` の
  `keydown`(capture)が処理します
- エディタのコマンド(`src/editor-keymap.ts`)は Compartment に入れた CodeMirror のキーマップが処理します。標準の
  キーマップからは変更できるものを取り除いてユーザーのキーで付け直します。取り除くときはキーではなくコマンド関数で
  見分けます(標準のキーマップは同じコマンドを `mac:` / `win:` の別表記でも持つため)
- `searchKeymap` の `Mod-f` も外しています。残すと、キーを移したあとも古いキーで検索パネルが開きます

### macOS のメニューバー

起動時と割り当てが変わるたびに、ページが `set_menu_shortcuts` でメニュー項目の id ごとのアクセラレータ(外したものは `null`)を
渡し、Rust 側が `set_accelerator` で差し替えます。メニューは作り直しません(`edit_menu::trim` が起動時に 1 度だけ走るため)。
1 項目にアクセラレータは 1 つなので、キーが 2 つあるコマンド(`state.json` を直接書いたときだけ)は 1 つ目だけが載ります。

ショートカットタブがキーの入力を待つ間は、全項目のアクセラレータを外します。メニューのキーはページまで届かず、⌘Q を
登録しようとした時点で終了してしまうためです。Windows では環境設定パネルが `keydown` を `src/main.ts` より先に受けて止めます。

### 重複と `state.json` の `shortcuts`

1 つのキーは 1 つのコマンドにしか割り当てられません。他のコマンドのキーを押したとき、↺ で戻す既定のキーが他に移っていたときは、
確認してから置き換え、置き換えられた側からそのキーを外します。

`state.json` の `shortcuts` は、変更したコマンドだけを `{ id: キーの配列 }` で持ちます(空の配列は「外した」)。既定のままの
コマンドは項目を持たないので、後のバージョンで既定を変えれば触っていない人に届きます。`resolveBindings` が組み立てるとき、
ユーザーのキーは後のバージョンで別のコマンドの既定になっていても優先します。存在しない id、読めない組み合わせ、変更できない
キー、重複したキーは捨てます。

### テスト

`preferences.spec.ts` がショートカットタブ(変更・拒否・重複の確認・外す・↺・一括リセット・絞り込み)、`shortcuts.spec.ts` が
Windows のキー処理とエディタのキーマップ、`menu.spec.ts` が `set_menu_shortcuts` に渡す内容を確かめます。メニューバーが
実際にそのキーで反応するかは実機で確認します。

## 状態の保存

設定と本文(比較ペインが開いていれば右ペインの本文も)は 1 つの JSON にまとめます。一時ファイルに書いてから置き換えるので、
途中で落ちても壊れたファイルは残りません。壊れていた場合は `state.json.broken` に退避します。

- macOS: `~/Library/Application Support/com.ysaeki.draftpad/state.json`
- Windows: `%APPDATA%\com.ysaeki.draftpad\state.json`

ウィンドウのサイズも残ります。位置については「ウィンドウの位置」を参照してください。

## 依存関係の方針

配布物に入る依存のうち、Tauri 公式・CodeMirror 公式・Microsoft 公式以外は `font-kit`(フォント一覧の取得)だけです。
外す場合は `src-tauri/src/fonts.rs` と `list_fonts` コマンドを削除します。

| 依存 | 用途 | 外すとき |
|---|---|---|
| `tauri-plugin-clipboard-manager` / `@tauri-apps/plugin-clipboard-manager` | 「プレーンテキストとして貼り付け」 | `src/commands.ts` の `paste_plain` と `src-tauri/src/menu.rs` の同じ id の項目 |
| `windows`(Windows のみ) | ジャンプリストを作る Shell COM API | `src-tauri/src/jumplist.rs` と `lib.rs` の該当箇所 |
| `tauri-plugin-single-instance`(Windows のみ) | ジャンプリストから起動された 2 つ目のプロセスの引数を渡す | 同上 |
| `webview2-com`(Windows のみ。Tauri と同じクレート) | オートフィルを切る | `src-tauri/src/autofill.rs` |

テストのためだけの開発依存は `@playwright/test` と `@types/node`(`tests/` と `playwright.config.ts` の型付けだけ。`src/` には
`tsconfig.test.json` で分けて入れません)の 2 つです。ハーネスのバンドルは既存の `esbuild` を使い、Rust 側のテストは追加の crate を
使いません。

### 更新の運用(サプライチェーン対策)

- npm: `pnpm-workspace.yaml` の `minimumReleaseAge: 10080` により、公開から 7 日未満のバージョンは解決しません。
  `pnpm-lock.yaml` をコミットし、更新は `pnpm update` を明示的に実行したときだけ行います
- npm(インストールスクリプト): `pnpm-workspace.yaml` の `allowBuilds` で許可したものだけが走り、挙動を決めていない依存が
  現れると install が失敗します。新しい依存を足したら `allowBuilds` に `true` / `false` を書いてください。現在は
  `esbuild: false` だけです(バイナリは pnpm が optional な依存として入れるため不要)
- Cargo: 同等の設定は未実装です(RFC 3923 `registry.global-min-publish-age` が承認済みで、クライアント側の実装待ち)。
  `Cargo.lock` をコミットし、`cargo update` を自動では実行しません。安定したら `.cargo/config.toml` に設定を追加してください

## ディレクトリ構成

```
draftpad/
  build.mjs               esbuild によるバンドル(dist/)。--serve で開発サーバー
  lint-style.mjs          style.css がトークンだけで組まれているかの検査(pnpm lint:style)
  playwright.config.ts    E2E テストの設定(chromium / webkit の 2 project)
  tsconfig.test.json      tests/ 用。Node の型を足すためだけに分けてある
  tests/e2e/
    fixtures.ts           アプリを起動する launch フィクスチャと共通のロケータ
    global-setup.ts       harness/backend.ts を harness/dist/ へバンドル
    harness/backend.ts    偽の Rust 側(mockIPC)。invoke を記録し、状態を返す
    *.spec.ts             起動 / 編集 / 比較 / 環境設定 / ショートカット / メニュー / 右クリック / CSP
  src/
    main.ts               起動処理と各部品の配線
    editor.ts             CodeMirror の構成(Compartment で動的切替)。1 ペインの EditorView と 2 ペインの MergeView の作り直し
    linediff.ts           MergeView の差分を行単位で対応付ける差し替え
    languages.ts          言語一覧と遅延ロード
    modes/                Batch / Solidity / PHP の自作ハイライト(簡易的なパーサ)
    state.ts              永続化する状態と保存のデバウンス
    commands.ts           コマンド表(メニュー・ショートカット共用)
    shortcuts.ts          ショートカットの一覧と既定のキー、state.json の割り当てからの組み立て
    keys.ts               キーの組み合わせの表記
    editor-keymap.ts      エディタのキーマップ
    shortcut-list.ts      環境設定のショートカットタブ
    preferences.ts        環境設定パネル
    pane-bars.ts          各ペインの上のバー
    titlebar.ts           タイトルバー
    theme.ts              ライト / ダークの解決
    overlay-scrollbar.ts  本文に重ねて描く縦スクロールバー
    style.css             バー・パネル・比較ペインの印のスタイル。寸法と色のトークンもここ
  src-tauri/
    src/lib.rs            Tauri Builder。起動時のウィンドウサイズ復元、Windows の枠の取り外し
    src/state.rs          state.json の読み書き(原子的書き込み)
    src/commands.rs       フロントエンドから呼ぶコマンド
    src/menu.rs           macOS のメニュー
    src/jumplist.rs       Windows のタスクバーメニュー(ジャンプリスト)
    src/autofill.rs       Windows の WebView2 オートフィル抑止
    src/traffic_lights.rs macOS の信号機ボタンの縦位置の読み取り
    src/fonts.rs          フォント列挙
    installer.nsi         Windows インストーラ(NSIS)のテンプレート
    tauri.conf.json       ウィンドウ・バンドル設定
    capabilities/         webview に許可する API
```
