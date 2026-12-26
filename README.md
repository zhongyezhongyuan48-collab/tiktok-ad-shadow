# TikTok広告判定アプリ（影モード版）

TikTokの画面を見て「いま広告かどうか」を点数制で判定し、ログに残すだけのiOSアプリです。

- **影モード**：スワイプ等の操作は一切しません。判定とログ表示のみです。
- 画面画像は**保存しません**。外部へ**送信もしません**。判定はすべてiPhone内で行います。
- 対応：iPhone / iOS 27.0以上、縦画面専用。

## 判定ルール（点数制）

2秒に1回、画面の一部だけを見て判定します。

| 信号 | 見る場所 | 点数 |
|---|---|---:|
| 「広告」ラベル（OCR） | 左下 横0〜18% / 縦78〜86% | 3 |
| 広告ボタン文言（OCR）「詳細を見る」「購入する」等 | 下部 横0〜80% / 縦82〜91% | 2 |
| コインアイコンなし（金色ピクセル率3%未満） | 左上 横0〜18% / 縦17〜29% | 1 |

- 合計3点以上で「広告判定」、2回連続で「広告確定」としてログに残ります。
- コインなし単独（1点）では広告判定になりません（LIVEやコインを閉じた通常動画の誤判定防止）。
- TikTok以外の画面でも判定ログは出ます（影モードでは画面の種類を区別しません）。

## 使い方

1. アプリを開いて「開始（全画面キャプチャ）」をタップ。
2. システムの共有ピッカーで全画面キャプチャを選ぶ。
3. TikTokを開いて動画を流す。
4. アプリに戻ると、現在の点数・内訳・判定ログ（最新50件）が見られます。
5. 終わるときはアプリの「停止」をタップ（またはシステム側で画面共有を止める）。

## ビルド方法（GitHub Actions）

Macは不要です。このフォルダの中身をそのままGitHubリポジトリのルートに置いてください。

1. GitHubで新しいリポジトリを作る（公開・非公開どちらでも可）。
2. このフォルダの中身（`Sources/`、`project.yml`、`.github/`、`README.md`）をリポジトリのルートへアップロードする。
3. `main`（または `master`）へpushすると自動でビルドが走ります。手動で走らせる場合は Actions タブ →「Build unsigned IPA」→「Run workflow」。
4. ビルドが終わると、署名なしIPA `TikTokAdShadow-unsigned.ipa` が
   - Actionsの実行結果のArtifacts
   - GitHub Release（`build-<番号>` タグ）
   の両方に添付されます。

ビルド内容：macOSランナーで利用可能なXcode一覧を表示し最新版を選択 → XcodeGenでプロジェクト生成 → `xcodebuild`（`CODE_SIGNING_ALLOWED=NO`、署名なし）→ Payloadに包んでIPA化。

※ iOS 27 SDKが必要なため、ランナーにiOS 27対応Xcodeが入っていないとビルドに失敗します。その場合はActionsのログにあるXcode一覧とSDK一覧を確認してください。

## SideStoreでのインストール

1. iPhoneでIPAをダウンロードして「ファイル」アプリに保存する（Releaseページから直接ダウンロードでOK）。
2. **LocalDevVPNをオン**にする。
3. SideStoreを開き、**My Apps → 左上の「+」→ ダウンロードしたIPA** を選ぶ。
4. SideStoreが自分のApple IDで署名してインストールします。ホーム画面に「広告判定（影）」が出れば完了です。

### 7日更新の注意

- 無料Apple IDの署名は**7日で切れます**。切れる前に、LocalDevVPNをオンにしてSideStoreの **Refresh All** を実行してください。
- 無料枠はSideStore自体を含めて**3アプリまで**です。
- 署名が切れてアプリが開けなくなっても、SideStoreから更新（Refresh）すればデータは残ります。SideStore自体の期限も切らさないよう注意してください。

## 構成

- `Sources/TikTokAdShadowApp.swift` — アプリ入口
- `Sources/ContentView.swift` — 画面（開始/停止、点数と内訳、ログ）
- `Sources/CaptureViewModel.swift` — 状態管理（連続判定、ログ50件）
- `Sources/CaptureEngine.swift` — ScreenCaptureKit（共有ピッカー、全画面ストリーム、2秒間引き）
- `Sources/AdDetector.swift` — 点数制判定（Vision OCR＋コイン金色ピクセル率）
- `Sources/Info.plist` — `UIBackgroundModes: screen-capture` など
- `project.yml` — XcodeGen設定（bundle ID: `com.example.tiktokadshadow`、署名なし前提）
- `.github/workflows/build-ipa.yml` — クラウドビルド＋IPA化＋Release添付
