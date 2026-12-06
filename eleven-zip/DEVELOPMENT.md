# eleven-zip の開発

eleven-zip をビルド・変更するための情報です。使い方やインストール方法は [README.md](./README.md) を参照してください。

Rust で書いた単一の exe です。設定画面は [`windows-reactor`](https://crates.io/crates/windows-reactor)(Rust から WinUI 3 を
使う Microsoft のクレート)で、それ以外は [`windows`](https://crates.io/crates/windows) クレート(Win32 API のバインディング)で
組んでいます。WinUI 3 を動かす Windows App Runtime は exe と同じフォルダに置いて配布します(self-contained)。
配布対象は Windows (x64) だけで、GitHub Actions の `windows-latest` でビルドし、[NSIS](https://nsis.sourceforge.io/) で
インストーラを作ります。

7-Zip は同梱せず、実行時に eleven-zip が GitHub の [ip7z/7zip](https://github.com/ip7z/7zip)(7-Zip の作者による公開先)
から取得して、ユーザーごとのフォルダに置きます。

## 開発に必要なもの

| ツール | 備考 |
|---|---|
| [Rust](https://rustup.rs/)(stable、1.95 以降) | `rustup` でインストール。`windows-reactor` が 1.95 以降を求めます |
| Windows: Visual Studio Build Tools | 「C++ によるデスクトップ開発」を選択。Rust は MSVC ツールチェーンを既定にする |
| [NSIS](https://nsis.sourceforge.io/) 3 | インストーラを作るときだけ。`makensis` が使えればよく、Linux のパッケージでも構いません |
| [PowerShell](https://learn.microsoft.com/powershell/) 7(`pwsh`) | インストーラを作るときだけ。同梱するファイルの一覧を書き出します |

Windows でのビルドは、初回に Windows App Runtime のパッケージを nuget.org からダウンロードします
(`%LOCALAPPDATA%\windows-reactor-setup` にキャッシュされます)。

Windows 以外でも、`win/` 以外のモジュールはそのままビルド・テストできます。Win32 側の型検査は
`x86_64-pc-windows-msvc` ターゲットで行えます(リンクはできません)。

```sh
rustup target add x86_64-pc-windows-msvc
cargo clippy --target x86_64-pc-windows-msvc --all-targets -- -D warnings
```

## ビルドと実行

```sh
cd eleven-zip
cargo run                               # 設定画面(デバッグビルドはコンソールも開きます)
cargo run -- --extract C:\path\to\a.zip # 展開
cargo run -- --register                 # エクスプローラーへの登録(--unregister で解除)
cargo build --release                   # 配布用ビルド: target/release/eleven-zip.exe と、横に置かれる Windows App Runtime
```

`--register` はレジストリに実行した exe のパスを書きます。`cargo run` で登録すると右クリックメニューが
`target/debug/eleven-zip.exe` を指すので、試したあとは `--unregister` で消すか、インストールし直してください。

インストーラはリリースビルドのあとに同梱するファイルの一覧(`payload.nsh`)を書き出してから作ります。

```sh
cd eleven-zip/installer
pwsh payload.ps1 -Dir ../target/release -Out payload.nsh
makensis /INPUTCHARSET UTF8 /DVERSION=0.1.0 /DPAYLOAD=payload.nsh /DOUTFILE=../target/release/eleven-zip_0.1.0_x64-setup.exe installer.nsi
```

## 検証コマンド

```sh
cargo fmt --check
cargo clippy --all-targets -- -D warnings
cargo test
```

CI(`.github/workflows/eleven-zip.yml`)は `windows-latest` でこの 3 つとリリースビルド、インストーラの作成を実行します。
`eleven-zip/` を変更する Pull Request では、成功するとインストーラへのダウンロードリンクを Pull Request にコメントします。

## リリース

`main` に push されたとき、`Cargo.toml` の `version` に対応するタグ `eleven-zip-v<version>` の Release がまだなければ、
CI が作ったインストーラを添えて作成します。バージョンを上げずにマージしても Release は作られません。

Pull Request のビルドも、バージョンは Release と同じ `0.1.2` の形にし、コミットのハッシュを付けません。ファイル名に
ハッシュを付けたときだけ、インストーラが Microsoft Defender に `Trojan:Win32/Bearfoos.A!ml` として検出されたためです(#188)。

Pull Request では `.github/workflows/eleven-zip-version.yml` が、`eleven-zip/` を変更しているのにバージョンが base ブランチと
同じままなら失敗します。リリースしない変更には `no-release` ラベルを付けてください。バージョンを上げたら
`cargo update -p eleven-zip` で `Cargo.lock` も合わせます。

Dependabot の Pull Request はバージョンを上げずにマージされ、次のリリースに含まれます。手で確かめる項目は次にこのアプリを
変更する Pull Request でまとめて確かめ、その本文に取り込んだ更新を書きます。

## 構成

```
eleven-zip/
├── build.rs              # Windows App Runtime の配置、マニフェストと exe のアイコンの埋め込み
├── eleven-zip.manifest   # DPI 対応などの宣言
├── icon.svg              # アイコンの原画
├── installer/            # installer.nsi(NSIS)と、同梱ファイルの一覧を書き出す payload.ps1
└── src/
    ├── cli.rs, config.rs, archive.rs, release.rs, store.rs, shell.rs, title.rs  # 挙動を決めるロジック
    ├── art.rs, icon_res.rs  # icon.svg を描き、.res にする。build.rs が使う
    └── win/              # Win32・ネットワーク・7-Zip に触れる部分。Windows でだけビルドされる
```

## 設定ファイル

`%APPDATA%\eleven-zip\config.toml` です。設定画面でスイッチを切り替えるたびに書き込まれ、それまではファイルがなくても
初期値で動きます。書かれていない項目は初期値になります。

```toml
open_in_explorer = true      # 展開が終わったら展開先をエクスプローラーで開く
unwrap_single_item = true    # 中身が 1 つのフォルダー(またはファイル)だけなら、書庫の横にそのまま展開する
trash_archive = false        # エラーも警告もなく展開できたら、書庫(分割書庫ならすべての巻)をごみ箱に入れる
context_menu = true          # 右クリックメニューに「eleven-zip で展開」を出す
auto_update = true           # 1 日 1 回、新しい 7-Zip を確認して入れる
```

## 実装メモ

### 起動のされ方

eleven-zip は常駐しません。exe は起動のされ方で 4 つの役を持ちます(`cli.rs`)。

| コマンドライン | 誰が起動するか | すること |
|---|---|---|
| なし | スタートメニュー、インストーラの完了画面 | 設定画面を開く。すでに開いていれば前に出す |
| `--extract <書庫>` | エクスプローラー(右クリックメニュー・ダブルクリック) | 展開する。オプションなしで渡されたファイル(exe へのドラッグ&ドロップ)も同じ |
| `--register` | インストーラ | エクスプローラーへの登録 |
| `--unregister` | アンインストーラ | 登録の解除 |

エクスプローラーは選ばれた書庫 1 つにつき 1 つのプロセスを起動します。

### 展開

- 7-Zip がまだなければ取得します。別の eleven-zip が取得中なら、最大 2 分待ちます。
- `7z.exe l` で一覧を取るときは、ダミーのパスワード(`-p`)を渡します。ファイル名まで暗号化された書庫でパスワードの
  入力待ちにならないようにするためで、一覧に失敗した書庫は書庫名のフォルダに展開します。
- 展開先は `archive::plan` が決めます。中身が 1 つの名前の下にまとまり、書庫の横に同名のものがなければ書庫の横へ、
  それ以外は書庫名から拡張子(2 段のものを含む)を除いた名前のフォルダへ展開し、同名があれば ` (2)` などを付けます。
- 展開は `7zG.exe` で行い、進み具合・パスワード・上書きの確認・エラーは 7-Zip 自身のウィンドウに任せます。
- 終了コード 0(成功)か 1(警告)ならエクスプローラーで開きます。書庫をごみ箱に入れるのは 0 のときだけで、警告付きの
  ときは展開できなかったファイルがあるかもしれないので残します。ごみ箱は `FOF_ALLOWUNDO` で元に戻せるようにし、
  ごみ箱のないドライブでは `FOF_WANTNUKEWARNING` でエクスプローラーに確かめさせます。
- 自動更新の確認は展開のあとに行い、何も表示しません。

### 7-Zip の取得と更新

`https://api.github.com/repos/ip7z/7zip/releases/latest` から 64 ビット版の MSI を探します。ダウンロード URL が
`https://github.com/ip7z/7zip/releases/download/` で始まらなければ拒み、アセットに `digest`(`sha256:...`)があれば
照合します。

MSI は `msiexec /a <msi> /qn TARGETDIR=<dir>`(管理者用インストール)で中のファイルを取り出すだけで、インストールは
しません。管理者権限も要りません。ファイルは `<dir>\Files\7-Zip` に出てきます。

置き場所は `%LOCALAPPDATA%\eleven-zip\7-Zip` です(`store.rs`)。

```
7-Zip\
├── 26.04\        # 版ごとのフォルダ(7z.exe、7zG.exe、7z.dll など)
├── current       # 使う版("26.04")
├── last-check    # 最後に最新版を確認した時刻(Unix 秒)
└── update.lock   # 更新中だけある。10 分より古いものは中断された更新の残りとして無視する
```

新しい版は `staging-<版>` に取り出してから版のフォルダへ移し、`current` を一時ファイル経由の rename で書き換えます。
古い版のフォルダは消せるものだけ消し、展開中の 7-Zip が使っていて消せなければ次の確認のときに消します。

通信は WinHTTP で、Windows のプロキシ設定と証明書ストアを使います。GitHub の API は認証なしで 1 時間に 60 回までなので、
確認は 1 日 1 回と、設定画面の「更新を確認」のときだけにしています。

### エクスプローラーへの登録

すべて HKEY_CURRENT_USER に書きます(`shell.rs`)。

| キー | 内容 |
|---|---|
| `Software\Classes\eleven-zip.archive` | ProgID。`shell\open\command` が `"<exe>" --extract "%1"` |
| `Software\Classes\.<拡張子>\OpenWithProgids` | 値 `eleven-zip.archive`。「プログラムから開く」に eleven-zip が出る |
| `Software\Classes\SystemFileAssociations\.<拡張子>\shell\eleven-zip.extract` | 右クリックメニューの「eleven-zip で展開」。既定のアプリが何であっても出る |
| `Software\eleven-zip\Capabilities`、`Software\RegisteredApplications` の値 `eleven-zip` | Windows の「既定のアプリ」に eleven-zip のページを作る |
| `Software\Classes\Applications\eleven-zip.exe` | 「プログラムから開く」での表示名 |

既定のアプリ(`UserChoice`)は Windows がユーザー本人の操作でしか変えられないようにしているため、eleven-zip は設定しません。
設定画面の「Windows の設定を開く」は `ms-settings:defaultapps?registeredAppUser=eleven-zip` を開きます。

設定画面を開くたびと、右クリックメニューのスイッチを切り替えたときに登録し直すので、exe の場所が変わっても登録が
追従します。書いたあとは `SHChangeNotify(SHCNE_ASSOCCHANGED)` でエクスプローラーに知らせます。

### 設定画面

WinUI 3 の画面で、Windows 11 の設定アプリにならってカードを縦に並べています。スイッチは切り替えた時点で設定ファイルに
書き込み、保存ボタンはありません。WinUI のスイッチは値を設定し直しただけでも変更イベントを出すので、値が変わった
ときだけ書き込みます(`Settings::change`)。

開いたとき、7-Zip がまだないか、自動更新が有効で確認の時期なら、別スレッドで更新を確認します。

タイトルにはバージョンが入ります(`eleven-zip の設定 - v0.1.2`)。二重起動を防ぐため、クラス名
`WinUIDesktopWin32WindowClass` のウィンドウのうち、タイトルが `eleven-zip の設定` だけか `eleven-zip の設定 - v` で
始まるものを設定画面とみなして前に出します(`title.rs`)。バージョンの違う eleven-zip の画面も見つかります。

### Windows インストーラ(NSIS)

`installer/installer.nsi` は winwin のインストーラ(`winwin/installer/installer.nsi`)を元にしています。

| 項目 | 内容 |
|---|---|
| インストール先 | ユーザー単位(`%LOCALAPPDATA%\eleven-zip`)。管理者権限を求めません。前回のインストール先があればそちらを既定にします |
| 旧バージョンがあるとき | 確認せずに上書きします |
| 開いている設定画面 | 確認せずに閉じます(設定画面と同じくタイトルで探して `WM_CLOSE`)。前のバージョンの画面も閉じます。インストーラ・アンインストーラのどちらも |
| 同梱するもの | `eleven-zip.exe` と Windows App Runtime のファイル一式(`payload.ps1` が `target/release` から一覧を作る)。WebView2 用の `Microsoft.Web.WebView2.Core.dll` と、`ja-JP`・`en-US` 以外の言語のフォルダは入れません |
| インストール後 | `eleven-zip.exe --register` を実行します。完了画面の「eleven-zip の設定を開く」で設定画面が開き、7-Zip を取得します |
| スタートメニュー | `eleven-zip` のショートカットを置きます |
| アンインストール | 「設定」→「アプリ」に登録します。`eleven-zip.exe --unregister` を実行してからファイル(一覧にあるものだけ)とショートカットを消し、`%LOCALAPPDATA%\eleven-zip\7-Zip` も消します。`%APPDATA%\eleven-zip` の設定は、消すかどうかを聞きます(既定は残す。サイレント実行では残します) |

スクリプトは BOM 付きの UTF-8 にします。BOM がないと Windows の `makensis` がシステムの文字コードで読み、
日本語が文字化けします。CI はさらに `/INPUTCHARSET UTF8` を渡しています。

### アイコン

原画は `icon.svg` で、`build.rs` が 16〜256px の 8 サイズに描いて .res にし、リンカに渡します。`rc.exe` も .ico も
要らず、resvg はビルドとテストでだけ使い、exe には入りません。設定画面のタイトルバーも実行時に exe のアイコンを
読み込んで付けます。

## テスト

`cargo test` で走るのは、`win/` 以外の 9 つのモジュールの単体テストです(Windows 以外でも走ります)。

| モジュール | 確かめていること |
|---|---|
| `cli.rs` | 引数の読み分け、オプションなしのファイルを展開すること |
| `config.rs` | 初期値、ファイルがなければ初期値で読みファイルを作らないこと、読み書きの往復、壊れたファイルのエラー |
| `archive.rs` | 書庫名からのフォルダ名(2 段の拡張子、分割書庫)、展開先の決め方と番号の付け方、`..` などを展開先にしないこと、一覧と終了コードの読み方、分割書庫の巻の集め方 |
| `release.rs` | 版の比較、最新リリースと MSI の選び方、配布元以外の URL の拒否、SHA-256 の照合、確認の間隔 |
| `store.rs` | 版の配置と切り替え、7-Zip の入っていないパッケージやファイルが消えた版を使わないこと、古い版と残骸の削除、更新のロック |
| `shell.rs` | 登録する値、オフで右クリックメニューだけを消すこと、解除で登録したものがすべて消え共有のキーは丸ごと消さないこと |
| `art.rs` | `icon.svg` が描け、各部の色と小さいサイズでの不透明さが保たれること |
| `icon_res.rs` | リソースファイルの各アイコンとグループの対応、行が下から並ぶこと |
| `title.rs` | タイトルにバージョンと Pull Request のコミットが入ること、どのバージョンの設定画面も見分け、ほかのタイトルを見分けないこと |

届かない範囲もあります。`win/` 以下は CI でビルドと clippy を通すだけで、動作は手で確かめます。

- GitHub の API と MSI のダウンロード(WinHTTP、プロキシ、タイムアウト)
- `msiexec /a` での取り出しと、取り出したファイルの配置(`Files\7-Zip`)
- 7z.exe での一覧と 7zG.exe での展開、パスワード付きの書庫、展開後にエクスプローラーで開くこと、書庫をごみ箱に入れること
- レジストリへの書き込みと、エクスプローラーの右クリックメニュー・「プログラムから開く」・既定のアプリの設定
- 設定画面(WinUI 3)の表示、スイッチ、更新の確認、二重起動の防止
- インストーラとアンインストーラ(CI は `makensis` が通ることまでを確かめます)

手で確かめるときは、少なくとも次を通してください。

- インストールの完了画面から設定画面を開くと 7-Zip が取得され、バージョンが表示される
- zip を右クリックして「eleven-zip で展開」で展開でき、展開先がエクスプローラーで開く
- 1 つのフォルダーだけを含む zip が、フォルダーを二重にせず書庫の横に展開される。同じ zip をもう一度展開すると、既存のものと重ならない名前のフォルダに展開される
- 複数のファイルを含む 7z が書庫名のフォルダに展開される
- `.gz` 1 つのファイルが書庫の横に展開され、そのファイルが選ばれた状態でフォルダが開く
- パスワード付きの zip と、ファイル名まで暗号化した 7z で 7-Zip がパスワードを聞き、展開できる
- 7-Zip のウィンドウで中止すると何も開かない
- 「展開したらエクスプローラーで開く」をオフにすると開かない
- 「展開したら書庫をごみ箱に入れる」をオンにすると、展開した zip がごみ箱に入り、元に戻せる。`.7z.001`・`.7z.002` の分割書庫はすべての巻が入る。パスワードを間違えて失敗したときと、7-Zip のウィンドウで中止したときは残る
- 右クリックメニューをオフにすると消え、オンで戻る
- 「プログラムから開く」で eleven-zip を選び「常に使う」にすると、ダブルクリックで展開される
- 「Windows の設定を開く」で既定のアプリの eleven-zip のページが開く
- `current` を古い版に書き換え、`last-check` を消してから展開すると、展開のあとで新しい版に入れ替わり、古い版のフォルダが消える
- 設定画面を開いたまま eleven-zip をもう一度起動すると、同じウィンドウが前に出る
- 設定画面のタイトルにバージョンが出る
- 0.1.1 の設定画面を開いたまま新しいインストーラを実行すると、その画面が閉じる
- アンインストールで右クリックメニュー・関連付け・`%LOCALAPPDATA%\eleven-zip` が消える
