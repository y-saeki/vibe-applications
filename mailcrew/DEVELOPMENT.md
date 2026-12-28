# Mail Crew の開発

Mail Crew をビルド・変更するための情報です。使い方やインストール方法は [README.md](./README.md) を参照してください。

Mail Crew は SwiftUI の macOS アプリです。Gmail との通信、ログイン、メール本文の解析とサニタイズは Rust のクレート（`core/`）が受け持ち、アプリは UniFFI のバインディングを通してそれを呼びます。画面に出すこと、ブラウザやファイルを開くことは Swift の側（`MailCrew/`）が受け持ちます。

配布対象は macOS（Apple Silicon）だけで、GitHub Actions でビルドします。`core/` の Windows 向けのコード（資格情報マネージャーへの保存など）は、Windows のアプリを作るときのために残しています。

## 開発に必要なもの

| ツール | 備考 |
|---|---|
| [Rust](https://rustup.rs/)（stable） | `rustup` でインストール。`rustup target add aarch64-apple-darwin` |
| Xcode | アプリ（`MailCrew/`）と、Swift から Rust を呼ぶ部分（`core/swift/`）に使います |
| [XcodeGen](https://github.com/yonaskolb/XcodeGen) | Xcode のプロジェクトを `project.yml` から作ります。`brew install xcodegen` |

動かして確かめるには、README の「初回の準備」で作る OAuth クライアントも要ります。

## セットアップと実行

Xcode のプロジェクト（`MailCrew.xcodeproj`）はコミットしないので、最初に一度作ります。作り直すのは、`project.yml` が変わったときだけです。

```sh
cd mailcrew
xcodegen generate         # project.yml から MailCrew.xcodeproj を作る
open MailCrew.xcodeproj   # Xcode で開き、⌘R で実行、⌘U でテスト
```

ふだんは、pull したら Xcode で ⌘R を押すだけです。

- スキームのビルド前の処理が `core/swift/build.sh` を呼び、Rust のライブラリとバインディングを作ります。Rust 側が変わっていなければ数秒で終わります。
- Xcode から呼ばれるときは PATH に cargo がないので、`build.sh` は `~/.cargo/bin` を足し、それでもなければ `rustup which cargo` で探します。Homebrew の rustup は cargo を PATH に置かないためです。
- ビルド前の処理は失敗してもビルドを止めません。そのため `build.sh` は失敗の出力を `core/target/xcode-build.failed` に残し、アプリのターゲットの最初のビルド フェーズ（Check the Rust build）がそれをエラーとして出します。
- `build.sh` は、生成したバインディングのうち中身が変わったファイルだけを書き換えます。同じ中身で書き直すと、毎回パッケージがビルドし直されるためです。
- `MailCrew/` と `MailCrewTests/` は同期フォルダ（Xcode 16 の synchronized folders）です。Swift のファイルを足したり消したりしても、`xcodegen generate` は要りません。

配布用のビルドは、CI と同じく次のとおりです。

```sh
xcodebuild build -project MailCrew.xcodeproj -scheme MailCrew -configuration Release \
  -destination 'generic/platform=macOS' -derivedDataPath build/DerivedData
```

アプリは `build/DerivedData/Build/Products/Release/Mail Crew.app` にできます。CI はこれと「アプリケーション」フォルダへのリンクを `hdiutil` でディスクイメージ（`Mail Crew_<version>_aarch64.dmg`。Tauri 版と同じ名前の形）にまとめます。Release に添付すると、ファイル名の空白は GitHub が `.` に置き換えます。

アプリの名前（「Mail Crew」）は `project.yml` の `PRODUCT_NAME` と `CFBundleDisplayName` が決めます。識別子として使う所は `mailcrew` のままです。

アイコンは Icon Composer のデータ `MailCrew/AppIcon.icon` で、Xcode に入っている Icon Composer で編集します。白い封筒と、その後ろに扇のように重なる 3 枚のカードを別々の層（1024 × 1024 の SVG、`Assets/`）で持ちます。光沢や透け感は描き込まず、macOS 26 の Liquid Glass に任せます。ビルドのたびに `actool` が `Assets.car`（macOS 26 以降）と `AppIcon.icns`（それより前）に変換するので、変換の結果はコミットしません。

## 検証コマンド

```sh
cd core && cargo fmt --check && cargo clippy --all-targets --features ffi -- -D warnings && cargo test --features ffi
```

Swift から Rust を呼ぶ部分と、アプリのテストは次のとおりです。

```sh
cd core/swift
./build.sh                                        # Rust の静的ライブラリと Swift のバインディングを作る
swift test -Xlinker -L"$(./build.sh --lib-dir)"   # Swift から呼んで確かめる
cd ../..
xcodebuild test -project MailCrew.xcodeproj -scheme MailCrew -destination 'platform=macOS,arch=arm64'
```

## 構成

| 場所 | 役割 |
|---|---|
| `core/src/auth.rs` | Google へのログイン（OAuth 2.0、ループバックのリダイレクトと PKCE）、トークンの取得と更新 |
| `core/src/credentials.rs` | アカウント情報の保存と、以前の保存の形からの移し替え |
| `core/src/accounts.rs` | ログイン中のアカウントの一覧と、全アカウントの受信トレイを 1 つの列にまとめる処理 |
| `core/src/gmail.rs` | 1 アカウント分の Gmail API の呼び出し |
| `core/src/views.rs`、`image_senders.rs`、`preferences.rs` | カスタムビュー、画像を常に表示する差出人、設定の保存（設定ディレクトリの `views.json`、`image-senders.json`、`preferences.json`） |
| `core/src/card.rs` | スレッドから 1 枚のカードに載せる内容を組み立てる |
| `core/src/mime.rs` | MIME 構造の読み取り。本文の選択、文字コード、RFC 2047 のヘッダー |
| `core/src/sanitize.rs` | HTML 本文のサニタイズ（ammonia）と、`cid:` の `data:` URL への置き換え |
| `core/src/attachments.rs` | 添付ファイルの書き出し。ファイル名、上書きしない書き出し先、開いてよい種類 |
| `core/src/service.rs` | アプリができることの一覧（`Core`）。バインディングはここを呼ぶ |
| `core/src/links.rs` | アプリの外で開いてよいリンク（http、https、mailto） |
| `core/src/authres.rs` | Gmail が付けた `Authentication-Results` から SPF・DKIM・DMARC を読む |
| `core/src/bimi.rs`、`core/bimi-roots/` | BIMI のレコードとマーク証明書（VMC・CMC）の検証と、そのルート証明書 |
| `core/src/ffi.rs` | Swift から呼ぶためのバインディング（UniFFI） |
| `core/swift/` | `core/` を Swift から使うためのパッケージ（`MailCrewCore`）と、そのテスト |
| `project.yml` | Xcode プロジェクトの定義（XcodeGen）と、アプリのバージョン |
| `MailCrew/AppModel.swift` | アプリの状態。`MailCrew`（Rust 側）を呼ぶのはここだけ |
| `MailCrew/SignInView.swift`、`InboxView.swift`、`CardView.swift`、`CardToolbar.swift` | 画面。ログイン、サイドバーとカードの列、カード、カードの下のボタンの行 |
| `MailCrew/PullToRefresh.swift` | 引っ張って再読み込み |
| `MailCrew/SettingsView.swift` | 設定のウィンドウ（⌘,） |
| `MailCrew/TrustRow.swift` | 件名の下の検証結果と、BIMI のロゴを描く WKWebView |
| `MailCrew/MessageFrame.swift`、`MessageWebView.swift` | HTML 本文の表示。文書と CSP、`WKContentRuleList`、遷移の判定、テキスト本文のリンク、高さと縮小 |
| `MailCrewTests/` | アプリの単体テスト |

### Rust の中身と Swift からの呼び出し

`core/` は画面に関わらない処理をまとめたクレート（`mailcrew-core`）で、入口は `Core` です。ブラウザを開く、ファイルを OS に渡す、ダウンロード フォルダを探すといった OS の機能だけはアプリが受け持ちます。たとえばログインでは、`startSignIn` が返す `SignIn` の `url()` をアプリがブラウザで開き、`finish()` を待ちます。

設定ファイルとアカウント情報（`accounts.json`）を置くディレクトリは `Core::new` に渡します。アプリは Tauri 版と同じ `~/Library/Application Support/com.ysaeki.mailcrew` を渡し、Tauri 版の設定をそのまま引き継ぎます。

`core/src/ffi.rs` は `ffi` フィーチャーを付けたときだけビルドされ、[UniFFI](https://mozilla.github.io/uniffi-rs/) が Swift のバインディングを生成します。

- `MailCrew` が `Core` にあたるオブジェクトです。メソッドは Swift の `async throws` になり、Rust 側で持つ Tokio のランタイムで動きます。失敗は `MailCrewError` で返ります。
- 受け渡す型は `ffi.rs` の中で別に定義し、Rust の型から変換します。添付ファイルの取得元やメールの差出人のように、Rust の中でだけ使う値は Swift に渡しません。

`core/swift/build.sh` は `core/` を Apple Silicon 向けの静的ライブラリ（`libmailcrew_core.a`）としてビルドし、C のヘッダーと Swift のソースを生成します。生成したファイルはコミットしません。`core/` のバージョンは `0.0.0` のままです。単独では配布しないためで、リリースのバージョンは `project.yml` が決めます。

### アプリ

プロジェクトの形式は、同期フォルダを使うために `xcode16_0` にしています。Apple Silicon 向けだけで、対応する macOS は 14 以降です。`build.sh` も Rust のライブラリを macOS 14 向けにビルドします。バンドル識別子は `com.ysaeki.mailcrew` で、証明書では署名せずアドホック署名でビルドします。

`MailCrewCore` の `View` と `Label` は、SwiftUI の同じ名前の型と衝突します。そのため画面のファイルは `MailCrewCore` を読み込まず、Rust 側を呼ぶのは `AppModel` だけにしています。画面が使う型（`Card` など）には、`AppModel.swift` で別名を付けています。

### 引っ張って再読み込み

列を先頭のカードより右へ引っ張って離すと再読み込みします。引っ張りとして扱うのは、先頭のカードの位置で始まり、最初に右へ動いた操作だけです。指の状態はスクロールのイベントの `phase` で見て、`phase` のないマウスのホイールは数えません。古いメールから勢いよく戻って先頭を越えても、跳ね返るだけです。

- `NSScrollView` の端のバウンスは数十ポイントで止まり、引っ張るには短すぎます。そのため引っ張っている間は、イベントのモニターがスクロールのイベント（慣性のイベントも）を `NSScrollView` に渡さず、カードを自分でずらします。ずらす量は 784 ポイントに近づくほど遅くなります。
- `began` と `ended` は `NSScrollView` にも渡します。始まりだけを見せると、`NSScrollView` が操作の途中だと思い続けるためです。
- カードの位置はクリップ ビューの `bounds.origin.x` に `contentInsets.left` を足して求めます。列の上にサイドバーが浮いているため、先頭のカードの位置でも `bounds.origin.x` はサイドバーの幅だけマイナスになります。
- 336 ポイント以上引っ張って離すと再読み込みします。届くとアクセントの色の表示に変えてトラックパッドを振動させ（`NSHapticFeedbackManager`）、戻して届かなくなったときも弱く振動させます。再読み込みの間はすき間を 120 ポイント開けたままにします。
- 矢印は SF Symbols の `arrow.clockwise` ではなく `ReloadArrow` で描きます。`arrow.clockwise` は枠の中心が円の中心からずれていて、回すと軸がぶれて見えるためです。

### ログインとアカウント情報

OAuth クライアントは利用者が自分の Google Cloud プロジェクトで作ったものを使い、配布物には何も埋め込みません。ログインは「インストール型アプリの OAuth 2.0」の流れで、`127.0.0.1` の空いているポートで待ち受けます。PKCE（S256）と `state` を使い、5 分で待ち受けをやめます。スコープは `gmail.modify` の 1 つです。

クライアント ID、クライアント シークレット、リフレッシュトークン、メールアドレスは、アカウントごとに 1 つの JSON にまとめます。

- macOS: 全アカウント分を配列にして、設定フォルダの `accounts.json` に入れます。権限 0600 で作り、隣に書いてから置き換えるので、途中で落ちても前の内容が残ります。暗号化はしません（マスターパスワードのない Thunderbird とほぼ同じ守り方です）。
- Windows（今は配布していません）: 資格情報マネージャー（サービス名 `com.ysaeki.mailcrew`）に入れます。1 項目 2,560 バイトの制限があるので、アカウントごとに `google-account:<メールアドレス>` に入れます。項目の一覧は問い合わせられないため、追加した順のメールアドレスの一覧を `accounts` に入れます。

macOS でキーチェーンを使わないのは、Apple が発行した証明書で署名していないからです。Apple が発行していない証明書の署名は cdhash で区別されるので、自分で作った証明書で署名しても、更新のたびにキーチェーンがパスワードを求めます。Developer ID で署名するようになったら、キーチェーンに戻すかを考え直します。

古い保存の形からの移し替えは起動時に行います。macOS で `accounts.json` がなければ、キーチェーンの `all-accounts`（0.4〜0.8.0）か Windows と同じ形の項目（0.3 まで）を読み、`accounts.json` に書いてから消します。このとき確認が 1 回だけ出ます。消せなかった項目は残りますが、`accounts.json` ができたあとは読みません。アカウントを全部外しても `accounts.json` は空の配列として残ります。Windows では `accounts` がなく 0.1 までの `google-account` があれば、新しい形へ移して消します。

設定からアカウントを追加するとき、クライアント ID とシークレットが空欄なら、Rust 側は最初のアカウントのクライアントを使います。クライアントは Swift の側に渡しません。

アクセストークンはアカウントごとにメモリにだけ持ち、期限の 1 分前か、API が 401 を返したときに取り直します。Google がリフレッシュトークンを受け付けなくなる（`invalid_grant`）と、Rust 側は `SignedOut` を返し、そのアカウントを期限切れとしてメモリに記録します。切れたのはリフレッシュトークンだけで、クライアントは再ログインに使うので、`accounts.json` のアカウントの情報は消しません。消すのは、設定でアカウントを削除したときだけです。記録はトークンを取り直せたときに外れます。

アプリは期限切れのアカウントを `expiredAccounts()` で調べ、カードを外して「再ログイン」を表示します。すべてのアカウントが切れてもログイン画面には戻りません。「再ログイン」は `startSignInAgain` を呼び、Rust 側は保存してあるクライアントを使って、メールアドレスを `login_hint` で Google に渡します。別のアカウントでログインしたときは、何も保存せずにエラーを返します。

### 受信トレイとボタン

`list_inbox` は、対象のアカウント（ビューで選んだもの。「受信トレイ」と「あとで読む」のタブなら全アカウント）ごとに、`threads.list`（50 件。ビューの検索条件は `q` に渡す）で並びを取ります。続いて各スレッドを `threads.get`（`format=metadata`、`From` と `Subject` だけ）で 8 件ずつ並行して取ります。アカウントどうしも並行して取り、全アカウントのカードを新しい順に並べて 50 件に切ります。各アカウントの新しい 50 件をそろえてから切るので、全体の新しい 50 件が漏れません。`labelIds` は「あとで読む」のタブなら `SetAside`、それ以外は `INBOX` です。`SetAside` ラベルがないアカウントは、ラベルを作らずに空の一覧を返します。カードには下書きを除いた最新の 1 通の送信者・件名・日時と、スレッドの既読やスターの状態、どのアカウントのスレッドか（`account`）を載せます。

本文と添付ファイルの一覧は、カードが画面に近づいたときにアプリが `get_message`（`messages.get`、`format=full`）で取ります。取るまではスニペットを出し、取った本文はアカウントごとに 200 通までメモリに持ちます。

Gmail API の上限は 1 ユーザーあたり 1 分に 6,000 単位です（[Usage limits](https://developers.google.com/workspace/gmail/api/reference/quota)）。`threads.get` は `format=full` だと 120 単位で、50 件を本文ごと取るとそれだけで上限を超えます。`format=metadata` なら 40 単位なので、一覧の読み込みは `threads.list` の 10 単位と合わせて 2,010 単位です。本文の `messages.get` は 1 通 60 単位です。

アカウントごとに、取ったカードを `historyId` と一緒にメモリに持ち（1 アカウント 1,000 件まで。超えたら直近の一覧にないものを捨てる）、`threads.get` は `historyId` が変わったスレッドにだけ呼びます。

上限で断られたとき（429、または理由が `rateLimitExceeded` か `userRateLimitExceeded` の 403）は、Usage limits のページが勧めるとおり、1、2、4 秒と倍に延ばした間（それぞれ最大 1 秒を足し、32 秒で頭打ち）を置いて 6 回まで送り直します。それでも断られたら、少し待ってから再読み込みするよう知らせます。

一部のアカウントだけが失敗したときは、ほかのアカウントのカードと、失敗したアカウントとその理由（`failures`）を一緒に返し、アプリが知らせに出します。

ボタンの操作はカードの `account` に送ります。まとめて完了はアカウントごとに `archive` を呼び、一部が失敗したら受信トレイを読み込み直してから知らせます。タグの一覧には、カードと同じアカウントのラベルが並びます。ボタンは、カードを読み込んだときのメッセージ ID に `messages.batchModify` を呼びます。`threads.modify` を使うと、表示中に届いた返信まで受信トレイから外れるためです。

| ボタン | 付けるラベル | 外すラベル |
|---|---|---|
| 完了 / まとめて完了 | なし | `INBOX`、`UNREAD`（「あとで読む」のタブでは `SetAside` も） |
| タグ | 選んだラベル | `INBOX`（「あとで読む」のタブでは `SetAside` も） |
| あとで読む | `SetAside` | `INBOX` |
| スター（付ける） | 表示中の 1 通に `STARRED` | なし |
| スター（外す） | なし | スレッドの全メッセージから `STARRED` |

「あとで読む」のタブではカードに「あとで読む」のボタンを出しません。アプリは `archive` と `apply_label` に、カードを読み込んだタブの `mailbox`（`inbox` か `setAside`）を渡します。ボタンを押した時点でカードを消し、Rust 側が失敗を返したら元の位置に戻します。

### 添付ファイルと埋め込み画像

添付ファイルの一覧に載るのは、ファイル名があるパートのうち、HTML 本文が `cid:` で表示している画像を除いたものです。`Content-Disposition: inline` で一律に除くと、本文が表示しない画像まで見えなくなるため、本文が実際に参照しているかで分けます。各項目はパート ID（`partId`）で区別します。

埋め込み画像は `get_message` の中で、HTML 本文が `cid:` で参照する `image/*` のパートを `messages.attachments.get`（1 回 20 単位）で取り、`data:` URL にしてサニタイズのときに `src` と `background` を置き換えます。本文と一緒に中身が返ったパートは追加で呼びません。1 通につき 20 枚、合わせて 5 MB までで、超えた画像と取れなかった画像は表示しません。取れなかった画像があれば本文をメモリに残さず、次に表示したときに取り直します。

添付ファイルを開くとき（`open_attachment`）と保存するとき（`save_attachment`）は、Rust 側がメモリにある本文から添付ファイルを探して中身を取ります。ファイル名は `safe_file_name` で、パスの区切りや OS が受け付けない文字を `_` にし、先頭と末尾の `.` と空白を取り除きます。末尾の `.` や空白は Windows がエラーを出さずに取り除くので、残すと拡張子が変わるためです。

- 開く: 一時ディレクトリの `mailcrew-attachments/<乱数>/` に書き出し、アプリが `NSWorkspace` で OS に渡します。このディレクトリは起動のたびに消します。開けるのは `OPENABLE` にある拡張子だけです（理由と除く種類は `mailcrew/CLAUDE.md`）。
- 保存: ダウンロード フォルダに書き出します。同じ名前があれば `名前 (2).pdf` のように番号を付け、上書きしません。

### 本文の文字コード

パートのヘッダーの `charset` は、Gmail API が返すバイト列の文字コードと一致するとは限りません。Gmail API が UTF-8 に変換して返したのにヘッダーは `ISO-2022-JP` のまま、ということがあり、ヘッダーどおりに読むと日本語がすべて置換文字になります。文字コードの宣言がない、`us-ascii` と書いてある、ブラウザが知らない名前（`cp932` など）を使う、といったメールもあります。

そのため `mime.rs` の `decode_text` は次の順に試し、エラーなく読めた最初のものを使います。

1. パートのヘッダーの `charset`（`us-ascii` は宣言なしとみなす）
2. HTML の `<meta>` が宣言する文字コード
3. エスケープシーケンスがあれば ISO-2022-JP
4. UTF-8
5. [chardetng](https://crates.io/crates/chardetng)（Firefox の文字コード推測）の結果

どれでもエラーなく読めなければ、1 の文字コード（なければ UTF-8）で置換文字を入れて読みます。

### HTML 本文の安全対策

HTML 本文は 2 段階で守ります。

1. Rust 側（`sanitize.rs`）で、実行や送信につながるもの（`script`、イベントハンドラ、`form`、`iframe`、`object`、`embed`、`meta`、`base`、`link`、`svg`、`javascript:` のリンク、相対 URL）を取り除きます。レイアウトに要る `style` 要素と `style` 属性、表組みの属性は残します。外部画像を読み込むかどうかもここで判定し、取っていない画像の `cid:` は取り除きます。
2. アプリ側（`MessageFrame.swift`、`MessageWebView.swift`）で、残りを WKWebView に入れます。

WKWebView には次の決まりがあります。

- `allowsContentJavaScript` を切ります。高さを測るスクリプトはアプリのもので、別のコンテンツワールドで動きます。
- 文書には CSP（`default-src 'none'; style-src 'unsafe-inline'; img-src data:`）と `no-referrer` を付け、さらに `WKContentRuleList` で文書（`about:`）と `data:` 以外の読み込みを止めます。どちらか一方だけでも外部の読み込みは止まります。画像を許可したときは、`img-src` に `https:` と `http:` を加え、http と https の画像だけを通すルールに替えて読み込み直します。ルールの正規表現には `|` が使えないので、許す URL は 1 つずつ別のルールにします。
- 読み込んでよいのはアプリが `loadHTMLString` で渡した文書（`about:blank`）だけで、ほかの遷移はすべて止めます。クリックしたリンクは `is_openable_link` が通した http、https、mailto だけを既定のアプリで開きます。新しいウィンドウは作りません。
- Force Touch のリンクのプレビューはリンク先を読み込むので切ります。データストアは `nonPersistent()` で、許可した画像が送った Cookie はアプリの終了で消えます。
- WebView はスクロールしません。スクロールのイベントはカードの本文に渡し、WebView を本文の高さまで伸ばします。カードより幅の広いメールは CSS の `zoom` で縮め、横にはスクロールさせません。高さは本文の最後に置いた目印の位置で測ります。`html` や `body` に `height: 100%` があっても高くなりすぎないようにするためです。

### 画像を常に表示する差出人

「この差出人は常に表示」は差出人のメールアドレスごとに覚えます（Gmail の Web 版と同じ）。ドメインごとにすると、`gmail.com` のようなドメインでは 1 人の許可で全員の画像が読み込まれるためです。アドレスは小文字にそろえて比べ、全アカウントで 1 つの一覧を共有します。

`From` は送り主が自由に書けるので、許可したアドレスを名乗るメールでも画像は読み込まれます。画像の判定では SPF や DKIM を見ません。その場合に送り主に伝わるのは開封したことと IP アドレスで、スクリプトは動きません。

### 送信元の検証と BIMI

件名の下には 5 つの検証結果を並べます。SPF・DKIM・DMARC は Gmail の判定、BIMI と VMC は Mail Crew が自分で確かめた結果です。

SPF・DKIM・DMARC は `Authentication-Results` ヘッダー（RFC 8601）から読みます。このヘッダーは送り主も書けるので、受け取ったサーバーが先頭に追加したいちばん上の 1 つだけを、認証サービスの識別子が `mx.google.com` のときだけ読みます。DKIM の署名が複数あれば、1 つでも合格なら合格とします。

BIMI は `get_brand` で確かめます。アプリは Gmail の DMARC の判定が `pass` のときだけこれを呼び、それ以外は「DMARC の条件を満たさないため確認していません」と出します。Rust 側はメモリにある本文を使うので、Gmail API の使用量は増えません。手順は draft-brand-indicators-for-message-identification-15 の 7 章と、draft-fetch-validation-vmc-wchuang-12 に沿っています。

1. `From` のアドレスが 1 つだけのメールに限ります。差出人のドメインの DMARC レコードを引き、ポリシーが `reject` か、`pct=100` の `quarantine` であることを確かめます。
2. `default._bimi.<ドメイン>` の BIMI レコードを引き、なければ組織ドメイン（Public Suffix List で決める）のものを引きます。`lps=` があれば、ローカルパートから作ったセレクタのレコードも引きます。`BIMI-Selector` ヘッダーは読みません。仕様はこのヘッダーが DKIM の署名に含まれることを求めていますが、Gmail の判定からは署名の対象が分からないためです。
3. `a=` の証明書を HTTPS で取り、BIMI のルート証明書までの連鎖、有効期間、証明書と発行元の CA の BIMI の拡張鍵用途（1.3.6.1.5.5.7.3.31）、CRL での失効、SAN にレコードのドメインがあることを確かめます。
4. ロゴは証明書の logotype 拡張に埋め込まれた SVG です。`l=` の SVG は取りに行かず、証明書のない BIMI レコードではロゴを出しません。

`subject:markType` が `Registered Mark` か `Government Mark` なら VMC、それ以外なら CMC と表示します。Certificate Transparency の証明は確かめていません。

ロゴは `data:` URL でアプリに渡し、アプリは WKWebView の `<img>` で描きます（`TrustRow.swift` の `LogoFrame`）。AppKit のドキュメントには、`NSImage(data:)` が読める形式として SVG が挙がっていないためです。この WKWebView も本文と同じく JavaScript を切り、`WKContentRuleList` と CSP で自分の文書と `data:` のほかは読み込ませません。`data:image/svg+xml` で始まらない URL はロゴとして扱いません。設定で BIMI がオフなら、件名の下には SPF・DKIM・DMARC だけを出し、Rust 側は DNS にも証明書のサーバーにも問い合わせません。

結果は差出人のアドレスごとに、証明書の検証結果は URL ごとに、1 時間メモリに持ちます。DNS が答えなかったときと、証明書や CRL を取れなかったときは持たず、次に表示したときに確かめ直します。

ルート証明書は、AuthIndicators Working Group の [Mark Certificate Issuer Information](https://bimigroup.org/vmc-issuers/) にある DigiCert、Entrust、GlobalSign と、SSL.com の ECC と RSA の 5 つを `core/bimi-roots/` に置いています。一覧が変わったら、このディレクトリの PEM と `bimi.rs` の `ROOTS` を合わせて変えます。

## Pull Request のビルド

`mailcrew/` を変更する Pull Request では、GitHub Actions が配布用のディスクイメージを作り、成功すると成果物へのダウンロードリンクをコメントします。push のたびに新しいコメントを投稿し、前のコメントは outdated として畳みます。ダウンロードには GitHub へのログインが必要で、保持期限（コメントに書かれます）を過ぎるとリンクは無効になります。

## テスト

| 対象 | 実行 | 場所 |
|---|---|---|
| Rust 側の単体テスト | `cargo test --features ffi`（`core/`） | 各ファイルの `mod tests` |
| Swift から Rust を呼ぶ部分 | `swift test`（`core/swift/`） | `core/swift/Tests/` |
| アプリ | `xcodebuild test` | `MailCrewTests/` |

- `cargo test` は、ネットワークを使わない部分を確かめます。`accounts.json` の保存と読み出し、権限が 0600 になることもここで見ます。
- `swift test` は、生成したバインディングを通して Swift から Rust を呼べること、Rust のエラーが `MailCrewError` として届くことを確かめます。Google とキーチェーンには触れません。
- アプリのテストは、`AppModel` を Rust 側の代わり（`MailCrewTests/FakeCore.swift`）につなぎ、Rust 側に何を頼んだかを確かめます。`MessageWebViewTests` だけは本物の WKWebView に本文を入れ、この Mac の上に立てた HTTP サーバーに届いた読み込みを数えます。許可するまで何も届かないこと、許可すると画像だけが届くこと、スクリプトが動かないこと、高さと縮小を確かめます。

どの変更でどのテストを直すかは `mailcrew/CLAUDE.md` の表にあります。

届かない範囲もあります。

- 本物の Google とのやりとり。ログイン画面（`SignIn` はブラウザと Google を待つ。設定からの追加と再ログインも同じ）、トークンの発行と更新、Gmail API の応答とエラー
- キーチェーンからの移し替えとそのダイアログ、以前のバージョンからのログインの引き継ぎ
- 既定のブラウザやメールアプリでリンクが開くこと、添付ファイルが既定のアプリで開くこと、ダウンロード フォルダに保存されること
- 本物の DNS や、証明書と CRL を置いたサーバーとのやりとり。DigiCert や Entrust が発行した本物のマーク証明書の検証。WebKit が描いたロゴ
- 画面の見た目と、スクロールの動き（トラックパッドで引っ張ったときの動き、振動、再読み込みを含む）
- コード署名していない配布物を macOS が警告する挙動

これらは実機で確かめるしかありません。リリースの前には少なくとも次を手で確かめます。

1. 初回のログインから受信トレイが表示されるまで
2. 完了、タグ（既存と新規）、あとで読む、スターの結果が Gmail の Web 版に反映されること
3. まとめて完了で次の 50 件が表示されること
4. ニュースレターなど HTML のメールのレイアウトと、「表示する」で外部画像が出ること
5. 本文中のリンクが既定のブラウザで開くこと
6. アプリを終了して起動し直しても、ログイン、ビュー、画像を常に表示する差出人が続いていること
7. 前のバージョンから更新して起動しても、ログインが続いていること。0.8.0 からの更新ではキーチェーンの確認が 1 回だけ出て、`accounts.json` ができ、キーチェーンの `com.ysaeki.mailcrew` の項目が消えていること。その次の更新では確認が出ないこと
8. 設定から 2 つ目のアカウントを追加すると、両方のメールが新しい順に 1 つの列に並び、それぞれのボタンが正しいアカウントに反映されること
9. ビューのアカウントと検索条件で、並ぶメールが絞り込まれること
10. 0.1 のバージョンでログインしていた環境で、ログインし直さずに受信トレイが表示されること
11. Gmail の Web 版でロゴが出る差出人のメールで、件名の下の検証結果がすべて緑になり、名前の横に同じロゴが出ること。設定で「BIMI のロゴを表示する」をオフにすると、ロゴと BIMI・VMC の項目が消えること
12. PDF や画像の添付ファイルが「開く」で既定のアプリで開き、「保存」でダウンロード フォルダに入ること。同じものをもう一度保存すると、番号の付いた別のファイルになること
13. 署名の画像やロゴを本文に埋め込んだメール（Outlook や Apple Mail から送ったものなど）で、画像が本文の中に表示されること
14. 先頭のカードの位置で列を右へ大きく引っ張って離すと再読み込みし、古いメールから勢いよく戻ってきたときやマウスのホイールでは再読み込みしないこと
15. [Google アカウントのサードパーティ製アプリの一覧](https://myaccount.google.com/connections)でアクセス権を外したあと、アプリを起動し直すと「再ログイン」が表示されること。クライアント ID とシークレットを入力せずに再ログインでき、メールが表示されること。別のアカウントでログインするとエラーになること

### CI

`mailcrew/` を変更する Pull Request では、2 系統のジョブが同時に走ります。`rust checks (macos-latest / windows-latest)`（`core/` の `cargo fmt`、`clippy`、`cargo test`）と、`app (macos-latest)`（`swift test`、`xcodebuild test`、Release のビルドとディスクイメージの作成とアップロード）です。Windows で `core/` を確かめるのは、Windows 向けのコードをビルドできる状態に保つためです。

バージョンの検査は別のワークフロー `.github/workflows/mailcrew-version.yml` です。ラベルの付け外しでも走らせる必要があり、`mailcrew.yml` に足すとビルドとテストまで走ってしまうためです。

## バージョニングとリリース

[セマンティック バージョニング](https://semver.org/lang/ja/)に従います。0.x の間は、ユーザーに見える機能の追加や挙動の変更で minor を、修正だけなら patch を上げます。

バージョンの実体は `project.yml` の `MARKETING_VERSION` で、`CFBundleShortVersionString` と `CFBundleVersion` はこれに従います。

`main` で `MARKETING_VERSION` が上がると、GitHub Actions が `mailcrew-v<version>` タグの Release を作り、ディスクイメージを添付します。上げずにマージすると、タグが既にあるので Release は作られません。

上げ忘れは `mailcrew-version.yml` が止めます。バージョンが base ブランチと同じか古いと落ちます。リリースしない変更（ドキュメントだけ、CI だけなど）には `no-release` ラベルを付けてください。

依存ライブラリは Dependabot が週に 1 回確かめます（`.github/dependabot.yml`。対象は `core/` の Cargo）。流れはリポジトリの `CLAUDE.md` のとおりです。
