# myaku の開発

myaku をビルド・変更するための情報です。使い方やインストール方法は [README.md](./README.md) を参照してください。

[hmarr/vitals](https://github.com/hmarr/vitals)(macOS 専用、開発終了)の機能を、macOS と Windows の両方向けにゼロから書き直したものです。

## 構成の方針

共通部分は Rust のライブラリで、その上に OS ごとのネイティブな UI を載せます。winwin と同じ形です。

| 部分 | 技術 | 選んだ理由 |
|---|---|---|
| 履歴・並べ替え・表示する値・OS の出力の解析・アイコンの絵 | Rust(`src/` のライブラリ) | 両 OS で同じ動きにするため。OS に触れないので Linux でもテストできる |
| macOS の UI | Swift(AppKit の `NSStatusItem` と `NSMenu`、中身は SwiftUI) | Vitals と同じく、メニューの中に一覧を描く。メニューの見た目・動きは OS 標準のまま |
| Windows の UI | Win32 と Direct2D・DirectWrite(`windows` クレート) | 通知領域から開くフライアウトを、Windows 11 の標準のもの(DWM の半透明の背景、角丸、アクセントカラー)に合わせて自前で描く |
| Rust と Swift の橋渡し | [UniFFI](https://github.com/mozilla/uniffi-rs) 0.32 | Swift のバインディングを `ffi.rs` から生成する |

次の 2 つは採っていません。

- Tauri・Electron などの Web ベースの UI: 常駐アプリには重く、見た目を OS に合わせにくい
- Windows の UI に WinUI 3: Windows App Runtime の同梱で配布物とメモリが大きくなる。一覧は 1 画面だけなので、Direct2D と DWM の背景で同等の見た目を作れる

### プロセスの読み方

1 秒ごとに全プロセスの CPU 時間とメモリを読み、CPU 使用率は前回との差を経過時間で割って出します。

- macOS: `/bin/ps` の出力を読みます。`ps` は set-user-ID root なので、他のユーザーのプロセスも読めます(libproc の `proc_pid_rusage` は一般ユーザーには自分のプロセスの分しか返しません)。メモリは RSS です
- macOS のネットワーク: 「ネットワークの使用量を測る」がオンのときだけ、`nettop` でプロセスごとの累計バイト数を読み、前回との差を使用量にします。累計が減ることがあるので、減った分は 0 にします(Vitals と同じ)
- Windows: `NtQuerySystemInformation(SystemProcessInformation)` で、管理者権限なしに全プロセスを読みます。メモリはタスクマネージャーと同じプライベートワーキングセットで、アイドルプロセス(PID 0)は除きます
- Windows のネットワーク: 測りません。プロセスごとの通信量を得る ETW や `GetPerTcpConnectionEStats` は、管理者権限が要るためです

### 一覧の作り方

プロセスごとに直近 60 回分の値を持ちます。

- 並び順: 選んだ指標の 60 回分の合計が大きい順。上位 20 件を表示します
- 終了したプロセス: 値が欠けたまま残し、60 回分がすべて欠けたら消します。表示は斜体で薄くします
- 同じ PID で名前が変わった、または CPU 時間が減ったときは、PID が使い回された別のプロセスとして測り直します
- グラフの高さ: CPU は 1 コア、メモリは 512 MB、ネットワークは 1 MB/秒で 1 段です。1 段を超えた分は濃い色で重ね、4 段で頭打ちにします(Vitals と同じ)。メモリも、どの行も同じ尺度で比べられるよう固定の量にしています
- メモリの対数表示(「メモリを対数で表示」): 段を重ねずに、16 MB から 16 GB を 1 段の高さに対数で割り付けます(512 MB でちょうど半分)。段を重ねる表示では 1 段を超えたプロセスがどれも満杯の帯になり、数 GB 級のプロセス同士を見分けにくいためです。見出しは「メモリ(対数)」になります。設定は macOS では `UserDefaults` の `logMemoryScale`、Windows では `HKEY_CURRENT_USER\Software\myaku` の `MemoryScale` に残します

### 画面に表示し続ける

メニューの「画面に表示し続ける」をオンにすると、一覧はフォーカスが移っても閉じず、ほかのウィンドウより手前に出たままになります。オンのまま終了すると、次の起動で開き直します。閉じるボタンで閉じるとオフになります。

- macOS: メニューとは別の `NSPanel` に同じ `ContentView` を入れます。クリックしても手前のアプリからフォーカスを奪わず(`.nonactivatingPanel`)、操作スペースを切り替えても付いてきます。オンかオフかは `UserDefaults` の `keepListOnScreen` に残します。一覧はメニューかこのウィンドウが開いている間だけ更新します
- Windows: フライアウトそのものを開いたままにし、フォーカスが移ったときと `Esc` では閉じません。見出しに閉じるボタンが加わり、見出しのボタン以外をドラッグすると動きます。位置は `HKEY_CURRENT_USER\Software\myaku` の `PinnedX`・`PinnedY` に物理ピクセルで、オンかオフかは `KeepOnScreen` に残します。起動時に開くときはフォーカスを奪いません
- 残した位置がモニターの取り外しなどで画面の外にあれば、いちばん近い画面の作業領域の内側に戻します(`place.rs`)。一度も動かしていなければ、アイコンの近くに開きます

## 開発に必要なもの

| ツール | 備考 |
|---|---|
| [Rust](https://rustup.rs/)(stable) | `rustup` でインストール |
| Windows: Visual Studio Build Tools | 「C++ によるデスクトップ開発」を選択。Rust は MSVC ツールチェーンを既定にする |
| macOS: Xcode のコマンドラインツール | Swift 5.9 以降 |
| [NSIS](https://nsis.sourceforge.io/) 3 | Windows のインストーラを作るときだけ |

Windows 以外でも、ライブラリ(`src/` のうち `main.rs` と `win/` 以外)はそのままビルド・テストできます。
Win32 側の型検査は `x86_64-pc-windows-msvc` ターゲットで行えます(リンクはできません)。

```sh
rustup target add x86_64-pc-windows-msvc
cargo clippy --target x86_64-pc-windows-msvc --all-targets -- -D warnings
```

## ビルドと実行

### Windows

```sh
cd myaku
cargo run                   # デバッグビルドで起動(コンソールが開き、終了は通知領域のメニューから)
cargo build --release       # 配布用ビルド: target/release/myaku.exe
```

インストーラはリリースビルドのあとに作ります。

```sh
cd myaku/installer
makensis /INPUTCHARSET UTF8 /DVERSION=0.1.0 installer.nsi
```

### macOS

```sh
myaku/macos/build.sh        # myaku/macos/myaku.app ができる
open myaku/macos/myaku.app
```

`build.sh` はライブラリを静的ライブラリとしてビルドし、UniFFI で Swift のバインディングを書き出し、アプリをリンクして `.app` にまとめます。バインディング(`macos/Sources/Myaku/Generated/`)と C のヘッダー(`macos/Sources/myakuFFI/myakuFFI.h`)は生成物なので、コミットしません。`.icns` の絵は Windows 版と同じ `art.rs` のものです。

macOS 26 以降は Icon Composer のデータ `macos/AppIcon.icon` から作る Liquid Glass のアイコンを使います(それより前の OS は `.icns`)。光沢や透け感は OS が付けるので、絵には描き込みません。`actool` は Xcode にしかないため、変換した `macos/Assets.car` をコミットしてあります。

層の SVG は `art.rs` の座標を 1024 倍して書き写したものです。図柄を変えるときは両方を直してください(座標と線の太さが合っているかは `art.rs` のテストが確かめます)。`AppIcon.icon` を変えたら、Xcode 26 以降の Mac で次を実行して `Assets.car` を差し替えます。`actool` には絶対パスを渡してください。相対パスはカレントディレクトリとは別の場所を基準に解決されることがあります。

```sh
cd myaku/macos
mkdir -p out && xcrun actool "$PWD/AppIcon.icon" --compile "$PWD/out" --output-format human-readable-text --errors \
  --output-partial-info-plist "$PWD/out/info.plist" --app-icon AppIcon --include-all-app-icons \
  --enable-on-demand-resources NO --development-region en --target-device mac \
  --minimum-deployment-target 26.0 --platform macosx
mv out/Assets.car Assets.car && rm -r out
```

署名はアドホックです。myaku は OS の許可(アクセシビリティなど)を求めないので、ビルドごとに署名が変わっても困りません。

## 検証コマンド

```sh
cargo fmt --check
cargo clippy --all-targets -- -D warnings
cargo clippy --all-targets --features ffi-bindgen -- -D warnings
cargo test --features ffi
```

## テストの範囲

`cargo test` が確かめるのは、OS に触れない部分です。

| 対象 | ファイル |
|---|---|
| 60 回分のリングバッファーと合計 | `src/stats.rs` |
| CPU 使用率の計算、並び順、上位の件数、終了したプロセスの扱い、PID の使い回し、ネットワークの差分 | `src/monitor.rs` |
| 表示する値の書式と、グラフの高さ(メモリの線形と対数) | `src/format.rs` |
| 並べる基準の切り替え順と、ネットワークを切ったときの戻り先 | `src/resource.rs` |
| `ps` と `nettop` の出力の解析 | `src/mac_sample.rs` |
| `SystemProcessInformation` の一覧の解析 | `src/win_sample.rs` |
| 画面に表示し続ける一覧を、画面の内側に戻す位置 | `src/place.rs` |
| アイコンの絵と、exe に埋め込むリソース | `src/art.rs`、`src/icon_res.rs` |
| macOS 版が呼ぶ入口 | `src/ffi.rs` |

`src/win/` と `macos/` は `cargo test` では確かめられません。変更したときは、次を手で確かめてください。

- アイコンをクリックすると一覧が開き、1 秒ごとにグラフが流れる
- 矢印で並べる基準が切り替わる。Windows では `←` `→` でも切り替わり、`Esc` で閉じる
- 一覧の外をクリックすると閉じる。Windows では、開いている一覧をアイコンのクリックで閉じたとき、開き直さない
- Windows: 一覧がアイコンの近くに、タスクバーと画面の端から離れて開く。タスクバーを上・左・右に置いたときと、高 DPI のモニターでも同じ
- Windows: ライト・ダークとアクセントカラーを変えると、一覧の色、通知領域のアイコンの色、右クリックメニューの色が追従する
- Windows 11 22H2 以降で背景が半透明になり、角が丸い。Windows 10 では単色の背景で崩れない
- Windows: Explorer を再起動しても通知領域にアイコンが戻る
- macOS: 「ネットワークの使用量を測る」をオンにすると、受信・送信が基準に加わる。オフにすると CPU に戻る
- 「ログイン時に開く」(Windows では「サインイン時に起動」)が効く
- 「メモリを対数で表示」をオンにすると、メモリの見出しが「メモリ(対数)」になり、グラフが対数の高さになる。オフで元に戻り、再起動しても選んだほうが残る
- 「画面に表示し続ける」をオンにすると、一覧がほかのアプリを使っている間も手前に残り、グラフが流れ続ける。ドラッグで動かせ、閉じるボタンで閉じるとオフになる。オンのまま再起動すると、最後に置いた位置に開き直す
- macOS: 画面に表示し続ける一覧をクリックしても、手前のアプリのフォーカスが外れない。操作スペースを切り替えても付いてくる
- Windows: 画面に表示し続ける一覧は、見出しをドラッグして動かせる。倍率の違うモニターへ動かしても崩れない。`Esc` やほかのウィンドウのクリックでは閉じない。動かしたあとでそのモニターを外して起動すると、残っている画面の内側に開く
- インストーラで更新するとき、起動中の myaku が終了してから上書きされる

## Pull Request のビルド

`myaku/` を変更する Pull Request では、`.github/workflows/myaku.yml` が両 OS 版をビルドし、成功した版のインストーラと `.dmg`(Apple シリコン用)へのリンクを Pull Request にコメントします。

## リリース

`Cargo.toml` の `version` を上げて `main` にマージすると、`myaku-v<version>` のタグで Release が作られ、
インストーラと `.dmg` が添付されます。バージョンを上げずにマージしても Release は作られません。
`.github/workflows/myaku-version.yml` が、`myaku/` を変更する Pull Request でバージョンが上がっているかを確かめます。
上げないときは `no-release` ラベルを付けます。

バージョンは次のように上げます。

- 機能の追加や、見た目・動作が変わる変更: マイナーバージョン
- 不具合の修正: パッチバージョン

macOS 版は Apple シリコン用だけをビルドし、Intel Mac 用と universal binary は作りません(リポジトリの `CLAUDE.md`)。

## 構成

```
myaku/
├── build.rs            # マニフェストと exe のアイコンの埋め込み(Windows)
├── installer/          # Windows インストーラ(NSIS)
├── macos/              # macOS 版
│   ├── build.sh        # ライブラリ・バインディング・アプリをビルドし、myaku.app にまとめる
│   ├── AppIcon.icon/   # macOS 26 以降のアイコン(Icon Composer)
│   ├── Assets.car      # AppIcon.icon を actool で変換したもの
│   └── Sources/
│       ├── myakuFFI/   # バインディングの C 側
│       └── Myaku/      # SwiftUI の一覧、メニューバー、PinnedWindow など
└── src/
    ├── main.rs         # Windows アプリの入口。win/ と合わせて bin になる
    ├── lib.rs          # win/ 以外をまとめたライブラリ。OS に依存しない
    ├── monitor.rs      # プロセスごとの履歴と一覧の行(stats.rs のリングバッファー)
    ├── format.rs       # 表示する値の書式とグラフの高さ
    ├── runner.rs       # 1 秒ごとに読むスレッド
    ├── mac_sample.rs   # ps と nettop の実行と解析
    ├── win_sample.rs   # SystemProcessInformation の解析
    ├── art.rs          # アイコンの絵
    ├── ffi.rs          # macOS 版が呼ぶ入口(UniFFI、feature `ffi`)
    ├── bin/uniffi-bindgen-swift.rs # Swift のバインディングを書き出す(feature `ffi-bindgen`)
    └── win/            # Win32 に触れる部分(Windows でだけビルド)
        ├── app.rs      # 隠しウィンドウ、メッセージループ、通知領域
        ├── flyout.rs   # 一覧のウィンドウ(Direct2D・DirectWrite)
        └── settings.rs # 次の起動に残す設定(HKCU の Software\myaku)
```
