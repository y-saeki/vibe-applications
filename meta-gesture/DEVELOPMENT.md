# meta-gesture の開発

meta-gesture をビルド・変更するための情報です。使い方やインストール方法は [README.md](./README.md) を参照してください。

ジェスチャーの判定、設定ファイル、設定画面の編集中データなど、動作を決める部分は OS に触れない Rust のライブラリです。
Windows 版はこのライブラリを使う単一の exe で、常駐部分は [`windows`](https://crates.io/crates/windows) クレート、
設定画面は [`windows-reactor`](https://crates.io/crates/windows-reactor)(Rust から WinUI 3 を使うクレート)で組んでいます。
macOS 版は同じライブラリを [UniFFI](https://mozilla.github.io/uniffi-rs/) で Swift から呼ぶアプリです。構成とビルド・署名の
仕組みは winwin と同じです。配布するのは Windows (x64) と macOS (Apple シリコン) です。

## 開発に必要なもの

| ツール | 備考 |
|---|---|
| [Rust](https://rustup.rs/)(stable、1.95 以降) | `windows-reactor` が 1.95 以降を求めます |
| Windows: Visual Studio Build Tools | 「C++ によるデスクトップ開発」を選択。Rust は MSVC ツールチェーンを既定にする |
| macOS: Xcode のコマンドラインツール | Swift 5.9 以降 |
| [NSIS](https://nsis.sourceforge.io/) 3 | インストーラを作るときだけ |
| [PowerShell](https://learn.microsoft.com/powershell/) 7(`pwsh`) | インストーラを作るときだけ |

Windows での初回ビルドは Windows App Runtime のパッケージを nuget.org からダウンロードします。

ライブラリは Windows でも macOS でもない環境でビルド・テストできます。Win32 側の型検査は次のように行えます(リンクはできません)。

```sh
rustup target add x86_64-pc-windows-msvc
cargo clippy --target x86_64-pc-windows-msvc --all-targets -- -D warnings
```

## ビルドと実行

```sh
cd meta-gesture
cargo run                   # Windows: デバッグビルドで起動(終了はトレイメニューから)
cargo run -- --settings     # Windows: 設定画面だけを起動
cargo build --release       # Windows: 配布用ビルド
macos/build.sh              # macOS: macos/meta-gesture.app を作る
```

インストーラはリリースビルドのあとに同梱ファイルの一覧(`payload.nsh`)を書き出してから作ります。

```sh
cd meta-gesture/installer
pwsh payload.ps1 -Dir ../target/release -Out payload.nsh
makensis /INPUTCHARSET UTF8 /DVERSION=0.1.0 /DPAYLOAD=payload.nsh /DOUTFILE=../target/release/meta-gesture_0.1.0_x64-setup.exe installer.nsi
```

`macos/build.sh` が UniFFI で書き出す Swift のバインディングとヘッダーはコミットしません。

## 検証コマンド

```sh
cargo fmt --check
cargo clippy --all-targets -- -D warnings
cargo test
cargo test --features ffi
```

CI(`.github/workflows/meta-gesture.yml`)は `windows-latest` でこれらとリリースビルド、インストーラの作成を、
`macos-latest` で `ffi` 付きのテストと `.app`・`.dmg` の作成を行います。`meta-gesture/` を変更する Pull Request には
ビルドに成功したインストーラと `.dmg` へのダウンロードリンクがコメントされます。

## macOS 版の署名

### 証明書が要る理由

macOS はアクセシビリティの許可を、許可した時点のアプリの署名の要件(designated requirement)と結び付けて記録します。
アドホック署名では要件がアプリのハッシュ(`cdhash`)になるため、ビルドし直すと許可が効かなくなります。システム設定では
オンのままなのに、イベントタップが動きません。

そこで、配布するアプリは自己署名の証明書で署名します。要件はバンドル ID と証明書
(`identifier "io.github.y-saeki.meta-gesture" and certificate leaf = H"…"`)になり、同じ証明書で署名する限り変わりません。
Apple Developer Program は使わず公証もしないので、隔離属性を外す手順は変わりません。

### リポジトリ共通の証明書

証明書は、このリポジトリの macOS アプリすべてで共通の 1 つを使います(ルートの `CLAUDE.md`)。シークレットの名前は、
最初に使った winwin のものです。

| シークレット | 値 |
|---|---|
| `WINWIN_MACOS_CERTIFICATE_P12` | `.p12` を base64 にした文字列 |
| `WINWIN_MACOS_CERTIFICATE_PASSWORD` | `.p12` のパスワード |

要件にはアプリごとのバンドル ID が入るので、あるアプリの許可がほかのアプリに効くことはありません。鍵が漏れればすべての
アプリに影響しますが、シークレットはどのワークフローからも読めるため、証明書をアプリごとに分けても漏れる経路は同じです。

### CI での署名

- 「Signing certificate」のステップが証明書を一時的なキーチェーンに読み込み、その SHA-1 ハッシュを
  `META_GESTURE_SIGN_IDENTITY` に入れます。`macos/build.sh` はこの値で `codesign` します
- 「Signature」のステップが `codesign -d -r-` で読んだ要件をジョブのサマリに書きます。証明書を読み込んだのに要件に
  `certificate leaf` がなければ失敗します
- シークレットを読めない Pull Request(フォークと Dependabot)はアドホック署名でビルドします。`main` への push で
  シークレットがなければ、アドホック署名のアプリをリリースしないようジョブを失敗させます
- キーチェーンはジョブの最後に削除します

### 証明書の作り方

シークレットが登録済みなら不要です。初めて作るときと作り直すときの手順です。

1. OpenSSL 3 以降で、コード署名用の自己署名証明書と鍵を作ります。有効期限は 20 年(7300 日)です

   ```sh
   openssl req -x509 -newkey rsa:2048 -noenc -days 7300 \
     -subj "/CN=vibe-applications code signing" \
     -addext "basicConstraints=critical,CA:false" \
     -addext "keyUsage=critical,digitalSignature" \
     -addext "extendedKeyUsage=critical,codeSigning" \
     -keyout signing.key -out signing.crt
   ```

2. 証明書と鍵を `.p12` にまとめます。途中で聞かれるパスワードを決めて入力します。既定の AES-256 の形式は macOS の
   `security import` が読めないので、`-certpbe`・`-keypbe`・`-macalg` で 3DES と SHA-1 の形式を指定します

   ```sh
   openssl pkcs12 -export -certpbe PBE-SHA1-3DES -keypbe PBE-SHA1-3DES -macalg sha1 \
     -name "vibe-applications code signing" \
     -inkey signing.key -in signing.crt -out signing.p12
   ```

3. `.p12` を base64 の 1 行にします

   ```sh
   base64 < signing.p12 | tr -d '\n'
   ```

4. GitHub のリポジトリの「Settings」→「Secrets and variables」→「Actions」で、「New repository secret」から
   `WINWIN_MACOS_CERTIFICATE_P12` に手順 3 の出力を、`WINWIN_MACOS_CERTIFICATE_PASSWORD` に手順 2 のパスワードを
   登録します。すでにあるときは、それぞれの「Update」から書き換えます

5. `signing.key` と `signing.p12` とパスワードは、パスワードマネージャーなどに保管し、リポジトリには入れません。
   シークレットは登録後に読み出せないので、なくすと作り直すしかありません

### 手元のビルドを署名する

`signing.p12` をダブルクリックし、手順 2 のパスワードを入れて「ログイン」キーチェーンに読み込みます。そのうえで証明書の
名前(手順 1 の `CN`。キーチェーンアクセスの「自分の証明書」に出ます)を指定してビルドすると、許可を保ったまま入れ替えられます。

```sh
META_GESTURE_SIGN_IDENTITY="<証明書の名前>" meta-gesture/macos/build.sh
```

指定しなければアドホック署名になり、ビルドのたびに許可し直すことになります。

### 証明書を作り直すとき

作り直すのは、有効期限が近づいたときや鍵が漏れたときなどに限ります。要件が変わるので、すべての macOS アプリの利用者が
一度だけ許可し直す必要があります。作り直したあとの各アプリのリリースでは、リリースノートにそのことを書いてください。
README の「更新・アンインストール」節は、リリースノートの案内に従うよう書いてあります。

## 構成

OS に依存しない部分は `src/` 直下のモジュール(`gesture`・`config`・`keys`・`vk`・`mac`・`preset`・`menu`・`editor`・
`art`・`icon_res`)です。`src/editor.rs` は設定画面の編集中データで、Windows の画面が直接、macOS の画面が `src/ffi.rs`
(`ffi` フィーチャー)越しに使います。Windows 版は `src/win/`、macOS 版は `macos/`、Windows のインストーラ(NSIS)は
`installer/` にあります。

## 設定ファイル

Windows は `%APPDATA%\meta-gesture\config.toml`、macOS は `~/Library/Application Support/meta-gesture/config.toml` です。
設定画面で編集するもので手書きは想定していませんが、読めない内容は理由とともに知らせます。

```toml
os = "windows"

[[common]]
name = "ウィンドウを閉じる"
gesture = "↓→"
keys = "Ctrl+W"

[[sets]]
name = "ブラウザ"
apps = [
  { id = "chrome.exe", name = "Google Chrome" },
  { id = "firefox.exe", name = "Firefox" },
]

[[sets.commands]]
name = "戻る"
gesture = "←"
keys = "Alt+Left"
apps = { "firefox.exe" = "Alt+Left" }
```

- `os` は `windows` か `macos`。アプリの見分け方とキーの意味が OS ごとに違うので、違う OS のファイルは読み込みもインポートも拒否します
- アプリの `id` は Windows では実行ファイル名(小文字)、macOS ではバンドル ID です。大文字と小文字は区別しません
- `common` はすべてのアプリに効くコマンドです。アプリのセットに同じジェスチャーのコマンドがあれば、そちらが優先されます
- コマンドの `keys` はセットの既定、`apps` はアプリごとのキーです。アプリごとのキーがなければ既定を送ります
- `gesture` は `←↑→↓` の並び(`LURD` でも読めます)で、同じ方向を続けず 6 つまでです
- キーの修飾キーは Windows では `Win`・`Ctrl`・`Alt`・`Shift`、macOS では `Ctrl`・`Option`・`Shift`・`Cmd` と書きます
- `menu` は macOS だけで使えます。`keys` の代わりに、メニューバーの項目から実行する項目までのタイトルを順に並べて書きます(`menu = ["ファイル", "閉じる"]`)。アプリごとには `{ menu = [...] }` と書きます。Windows の設定ファイルに `menu` があれば読み込みを拒否します
- `preset` は、そのコマンドの元になったプリセットのコマンドの名前です。セットにアプリを足したとき、
  このコマンドにそのアプリのキーを入れるのに使います
- 1 つのアプリが入れるセットは 1 つまでです。セット名と、セット内のジェスチャーは重複できません

## 実装メモ

### ジェスチャーの判定

右ボタンを押した位置から 10pt 動くとジェスチャーとして扱い、以後ポインタが 24pt 動くたびに縦横の多い方で方向を 1 つ
決めます。直前と違う方向なら並びに足し、7 つ目が出たらジェスチャーとしません。Windows のフックの座標は物理ピクセルなので、
ポインタのあるモニターの DPI で pt に直します。

### 右ボタンの横取り

右ボタンが下りた時点で、ポインタの下のアプリにジェスチャーがあるときだけボタンを横取りします。ジェスチャーにならなければ
右クリックを送り直します。送り直したイベントには目印(Windows は `dwExtraInfo`、macOS は `eventSourceUserData` に
`0x4D475354`)を付け、自分では追いません。

Windows の低レベルマウスフックは、応答が遅いと Windows に外されます。フックではポインタを追って結果を残すだけにし、
判定の続きとキーの送信はメインウィンドウへ `WM_APP_GESTURE` を投げてから行います。

### キーの送信

Windows は、ジェスチャーを始めた位置のトップレベルウィンドウを前面に出してから `SendInput` で送ります。
`SetForegroundWindow` が拒まれたら、前面のウィンドウのスレッドに入力を一時的につないでやり直し、それでも駄目なら送りません。
矢印や Home などは拡張キーとして送ります。

macOS は、ポインタの下のアプリを `activate` してから HID のイベントタップへキーを送ります。0.3 秒待っても前面に来なければ、
そのプロセスへ直接送ります。

### プリセット

プリセットから作ったコマンドは、あとからセットに足したアプリにもそのアプリのキーを入れますが、手で設定したキーは上書き
しません。セットの既定のキーは入れないので、プリセットが知らないアプリにはキーを送りません。

ブラウザのキーは、各ブラウザの公式のショートカット一覧に載っているものだけを `src/preset.rs` に書き、出典はファイルの
冒頭に置きます。一覧にないコマンドは、そのブラウザでは未設定のままにします。

- Firefox の公式の一覧(support.mozilla.org)はボット対策のページを返して読めないので、Mozilla のリポジトリにある
  キーの定義(`browser-sets.inc.xhtml` と `browserSets.ftl`)から読んでいます
- Vivaldi のヘルプは次のタブを Ctrl+Page Up、前のタブを Ctrl+Page Down と書いており、そのとおりにしています

アプリは ID ではなく、設定画面に出る名前に含まれる語(`chrome`、`edge` など)で見分けます。ID は OS ごと、ベータ版などの
ビルドごとに違うためです。

`[`・`]` を使うキー(macOS の Edge と Safari の「戻る」「進む」、Vivaldi のタブの切り替え)は US 配列の位置で送るので、
JIS 配列の Mac では違うキーになる可能性があります。

### メニューの読み取りと実行(macOS)

メニューはアクセシビリティ API で読みます。項目ごとにアプリへ問い合わせるので、設定画面ではメインスレッドの外で読みます。

- ショートカットは文字・キーコード・`AXMenuItemModifiers` から組み立てます。矢印キーなど、文字でもキーコードでも
  決まらない項目はショートカットなしとします。`kAXMenuItemCmdGlyphAttribute` のグリフの番号の一覧は Apple の現行の
  ドキュメントで確かめられなかったので、使いません
- 項目の実行では `AXUIElementPerformAction` の `kAXErrorCannotComplete` を成功として扱います。アプリの応答がタイムアウトより
  遅かっただけで、失敗とは限らないためです(同 API のドキュメント)
- 項目が見つからないときと選べないときは、コマンド名の表示で知らせます

### 設定画面

Windows の設定画面は `meta-gesture.exe --settings` の別プロセスで動かします。WinUI は最後のウィンドウが閉じると
メッセージループを終え、同じプロセスでは再開できないためです。常駐部分は、設定画面のプロセスが終わったら設定ファイルを
読み直します。

## テスト

`cargo test` で、OS に依存しないモジュールの単体テストが走ります。`ffi.rs` のテストは `cargo test --features ffi` で
走ります。どの変更でどのテストを直すかは `CLAUDE.md` にあります。

| モジュール | 確かめていること |
|---|---|
| `gesture.rs` | 表記の読み書きと不正な並びの拒否、クリックとジェスチャーの区別、方向の読み取り(ぶれ・短い移動・DPI・多すぎる方向) |
| `config.rs` | 読み書きの往復、別の OS のファイルの拒否、読めない値の場所と理由、保存前の検証、コマンドの優先順とアプリごとのキー、ジェスチャーのないアプリを追わないこと、`menu` の扱い |
| `keys.rs` | キーの組み合わせの読み書きと OS ごとの書き方、キーキャップの並び、押されたキーの記録 |
| `vk.rs` / `mac.rs` | キーと OS のキーコード・修飾キーの相互変換、拡張キー、メニュー項目のショートカットの読み取り(`mac.rs`) |
| `preset.rs` | ジェスチャーとキーが読めて重複しないこと、名前でのブラウザの見分け、OS ごとに一覧にあるキーだけを返すこと |
| `menu.rs` | タイトルの並びの表示、検索とその並び順 |
| `editor.rs` | セット・コマンド・アプリ・キー・ジェスチャーの編集と検証、並べ替えと削除、インポート、プリセットからのセット作成とキーの補完 |
| `ffi.rs` | 押下からの結果(キー、メニュー項目、未設定、未登録、クリック)、メニュー項目の検索、設定画面の編集・保存が常駐部分に届くこと |
| `art.rs` / `icon_res.rs` | アイコンの絵とリソースファイルの対応 |

`src/win/` と `macos/` は CI でビルドと clippy を通すだけで、動作は手で確かめます。

- Windows: 低レベルマウスフックで右ボタンを横取りし、ジェスチャーのないアプリでは横取りしないこと
- Windows: クリックの送り直しで、エクスプローラーやブラウザのコンテキストメニューが開くこと
- Windows: 背面のウィンドウの上で描いたジェスチャーで、そのウィンドウが前面に来てキーが届くこと
- Windows: 矢印・Home などの拡張キーと修飾キーの組み合わせが、狙いどおりに届くこと
- Windows: 実行ファイルの説明(`FileDescription`)からアプリ名を取ること、起動中のアプリの一覧
- Windows: コマンド名の表示が DPI の違うモニターで崩れず、フォーカスを奪わないこと
- Windows: 設定画面(WinUI 3)の表示・入力・保存、キーを記録するダイアログ、エクスポート・インポート・実行ファイルの選択ダイアログ、閉じるボタンでの確認
- Windows: 通知領域アイコンとメニュー、自動起動のレジストリ、二重起動で設定画面が開くこと、インストーラとアンインストーラ
- macOS: 初回起動でアクセシビリティの許可を求め、許可すると起動し直さずにジェスチャーが使えること、自己署名のビルドを入れ替えても許可が残ること
- macOS: イベントタップでの右ボタンの横取りとクリックの送り直し、背面のアプリの前面化とキーの送信
- macOS: コマンド名の表示、設定画面(SwiftUI)の表示・入力・保存、キーを記録するシート(Command を含む組み合わせ)、ログイン時の起動
- macOS: 「メニューから選ぶ...」で、Safari・Chrome・Finder・テキストエディットなど作りの違う複数のアプリのメニュー項目とショートカットが一覧に出ること、矢印キーや Delete などのショートカットの読み取り、ショートカットを送るキーにしたコマンドとメニュー項目を実行するコマンドが背面のアプリで動くこと、見つからない項目・選べない項目のコマンド名の表示

## バージョニングとリリース

[セマンティック バージョニング](https://semver.org/lang/ja/)に従います。0.x の間は、ユーザーに見える機能の追加や
挙動の変更で minor を、修正だけなら patch を上げます。

バージョンの実体は `Cargo.toml` の `version` です。書き換えたら `cargo update -p meta-gesture` で `Cargo.lock` も
追随させてください。

`main` ブランチで `version` が上がると、GitHub Actions が `meta-gesture-v<version>` タグの Release を作り、
`meta-gesture_<version>_x64-setup.exe` と `meta-gesture_<version>_macos-arm64.dmg` を添付します。

上げ忘れると Release ジョブは何も知らせずにスキップするので、`meta-gesture-version.yml` が Pull Request を赤くします。
リリースしない変更では、Pull Request に `no-release` ラベルを付けてください。

依存ライブラリの更新は Dependabot が週に 1 回確かめて Pull Request を作り(設定は `.github/dependabot.yml`)、`no-release`
ラベル付きで、ビルドとテストがすべて通れば `.github/workflows/dependabot-merge.yml` がマージします。手で確かめる項目は、
次にこのアプリを変更する Pull Request でまとめて確認します。
