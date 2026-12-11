# 快記帳

繁體中文的個人記帳與資產管理 Flutter Web 應用。登入後的財務資料會
儲存在 Supabase Postgres，並以 RLS 隔離不同使用者；瀏覽器只保留最後一次
成功同步的唯讀快取。LINE 官方帳號可查詢總覽、快速記錄支出及處理
待收款。Uber Eats 截圖目前仍使用瀏覽器內的 Tesseract.js OCR；官方帳號
收到圖片時不會下載或保存。

主導覽整合為財務總覽、日常帳務、資產管理、代訂收款與設定五個工作區；
「日常帳務」可維護一般收入、支出、信用卡與每月固定支出，設定頁可自訂
收入／支出分類的名稱、圖示、色彩、順序與啟用狀態。電信帳單繳費會把
代收消費併入每月月租，於繳費日由指定銀行帳戶一次扣款。這些報表用於個人財務管理，
不是 IFRS／GAAP 法定財報。

## 執行

請先安裝包含 Dart 3.8 以上的 Flutter stable，並執行
`flutter config --enable-web`。

```bash
flutter pub get
flutter run -d chrome
```

## Supabase、LINE Login 與截圖辨識

1. 建立 Supabase 專案並套用 `supabase/migrations`：

```bash
npx supabase link --project-ref <project-ref>
npx supabase db push
```

schema v9 延續 v8 的市場報價功能，並加入信用卡實際帳單核對、差額原因、
自動扣款狀態及逐筆部分繳款；既有人工調整與已繳帳單會自動轉換並保留。
v8 延續 v7 的統一交易與帳戶影響，並加入證交所商品目錄、收盤價歷史及
使用者商品連結。遷移會啟用
`pg_cron`，並在每日台北時間 00:15 補入到期支出。請先完成
`npx supabase db push`，再發布新版 Web App；使用者完成 v7 升級後，新 RPC
會拒絕舊版寫入，避免舊瀏覽器覆蓋統一帳務與分類資料。

財務資料透過 `load_finance_data`、`save_finance_data` 與
`clear_finance_data` RPC 原子讀寫，並用 revision 防止其他裝置的舊版本
覆蓋新資料。第一次登入若偵測到本機資料，會要求選擇上傳、合併或使用
雲端版本。

2. 在 Supabase Auth 建立識別碼為 `custom:line` 的 Custom OIDC provider：
   使用 Manual OAuth2，Authorization URL 為
   `https://access.line.me/oauth2/v2.1/authorize`、Token URL 為
   `https://api.line.me/oauth2/v2.1/token`、UserInfo URL 指向部署後的
   `https://<project-ref>.supabase.co/functions/v1/line-userinfo`。Scope 使用
   `openid, profile`，開啟 PKCE 與 email optional；將 Supabase 顯示的
   callback URL 登記到 LINE Login Channel。`line-userinfo` 只驗證 LINE
   access token 並補上供 Supabase 識別的內部假名 Email，不會取得真實
   LINE Email 或保存個人資料。Supabase 的 Redirect URL allowlist 也必須
   包含正式網站來源（例如 `https://你的網域/**`），才能安全返回原本頁面。
3. 部署 LINE UserInfo 相容層：

```bash
supabase functions deploy line-userinfo --no-verify-jwt
```

### 上市股票與 ETF 收盤價

投資商品搜尋與估值使用證交所 OpenAPI 的最近有效交易日收盤價。套用
`202608200002_investment_quotes_v8.sql` 後，設定同一組排程密鑰、Vault
與 Edge Function secrets：

```powershell
$quoteCronSecret = '<產生一組高熵隨機字串>'
npx supabase secrets set INVESTMENT_QUOTE_CRON_SECRET=$quoteCronSecret
npx supabase functions deploy investment-quotes --no-verify-jwt
```

再於 Supabase SQL Editor 執行（值須與上方相同）：

```sql
select vault.create_secret(
  'https://<project-ref>.supabase.co',
  'project_url'
);
select vault.create_secret(
  '<同一組高熵隨機字串>',
  'investment_quote_cron_secret'
);
```

排程會在週一至週五台北時間 18:30 更新；登入後開啟 App 時，若共用
報價超過 24 小時未成功更新也會補抓。密鑰不可提交到 Git 或放進 Flutter。

### 信用卡帳單 LINE 提醒

`202611160001_cron_http_timeouts.sql` 建立 `quick-ledger-card-bill-reminders`
排程，每日台北時間 08:00 呼叫 `card-bill-reminders`（兩個 HTTP 排程都等候
30 秒，避免冷啟動逾時）。沿用上方的 `project_url`，另設一組密鑰：

```powershell
$reminderCronSecret = '<產生一組高熵隨機字串>'
npx supabase secrets set CARD_REMINDER_CRON_SECRET=$reminderCronSecret
npx supabase functions deploy card-bill-reminders --no-verify-jwt
```

```sql
select vault.create_secret('<同一組高熵隨機字串>', 'card_reminder_cron_secret');
```

截圖辨識不需要 `OPENAI_API_KEY`。固定版本的 Tesseract.js、WASM、
繁體中文與英文模型都鎖定在 `web` 並隨網站部署；截圖只在瀏覽器內
分區辨識，不會上傳到 OCR API 或外部 CDN。

### LINE 官方帳號

1. 在 LINE Official Account Manager 建立官方帳號，啟用 Messaging API 時
   必須選擇現有 LINE Login Channel 所屬的同一個 Provider。
2. 在 Supabase 設定並部署：

```powershell
npx supabase secrets set `
  LINE_CHANNEL_SECRET=... `
  LINE_CHANNEL_ACCESS_TOKEN=... `
  LINE_BOT_USER_ID=... ` # 選用；須為 U 開頭的 Bot User ID，不是 @Basic ID
  APP_PUBLIC_URL=https://你的網域
npx supabase db push
npx supabase functions deploy line-webhook --no-verify-jwt
```

3. LINE Developers Console 的 Webhook URL 設為：

```text
https://lxmxtbcrflmflpffaswc.supabase.co/functions/v1/line-webhook
```

開啟 `Use webhook` 與 webhook redelivery，並關閉會和 Bot 重複回覆的
自動回應。Webhook 只接受一對一聊天室；第一次使用會要求明確確認帳號
連結。

4. 設定預設 Rich Menu：

```powershell
$env:LINE_CHANNEL_ACCESS_TOKEN = '...'
$env:APP_PUBLIC_URL = 'https://你的網域'
node tool/line/setup-rich-menu.mjs
```

「開啟快記帳」會導向
`/login?source=line_oa&next=%2Fdashboard`。這個來源標記只會啟動一次既有的
LINE OAuth，不會作為身分證明；取消或失敗後必須由使用者按登入按鈕重試。
登入完成也不會自動授權 Bot，使用者仍須回到官方帳號按「確認連結」。

Bot 使用 service-role 專用 RPC 寫入，每次支出或收款都會在同一交易內
遞增雲端 revision，因此開著舊資料的網頁會收到 conflict，而不會蓋掉
LINE 新增的資料。待收款會從同一組雲端代訂資料載入完整清單，因此手動
建立與 Uber Eats 截圖匯入的未收款項目會同步顯示。Secret 不得放入
Flutter 或提交到專案。

### Apple Pay 自動記帳（捷徑 → 待確認收件匣 → LINE 確認）

iPhone「捷徑」的「交易」自動化會在每次感應 Apple Pay 後，把金額、商家與
Wallet 卡片名稱送到 `apple-pay-ingest`。資料先存進 `capture_inbox`（待確認），
再由 LINE 官方帳號推播一則訊息，點分類即透過既有的 `line_confirm_expense`
入帳（同樣遞增雲端 revision）。商家上次用過的分類會排在第一個；Wallet 卡片
若對不到快記帳的卡，第一次會問一次並記住。外幣消費只能略過、到網頁記錄。

```powershell
npx supabase db push
npx supabase functions deploy apple-pay-ingest --no-verify-jwt
npx supabase functions deploy line-webhook --no-verify-jwt
```

不需要新的 Secret（沿用 `LINE_CHANNEL_ACCESS_TOKEN`）。在網頁「設定 → 同步 →
自動記帳」（`capture_web_status`／`capture_web_issue_token`）或官方帳號輸入
「捷徑設定」→「產生金鑰」取得網址與金鑰；金鑰只存 SHA-256，重新產生後舊金鑰
立即失效。網頁版會列出各種來源的設定步驟與複製按鈕，並可複製已填好網址與金鑰的
Gmail Apps Script（執行一次 `kgzSetup` 即完成）；iOS 的「交易」「訊息」自動化
本身仍須在「捷徑」App 手動新增。「待確認」可重新開啟沒處理到的消費。每筆 Apple Pay 會用掉 1 則
LINE push 訊息額度。

### LINE Pay 自動記帳（刷卡通知信 → 待確認收件匣 → LINE 確認）

LINE Pay 沒有個人交易 API，也不會觸發捷徑的「交易」自動化；但綁信用卡付款時，
發卡銀行會寄刷卡通知信。[`tool/line-pay-gmail-forwarder.gs`](tool/line-pay-gmail-forwarder.gs)
是 Gmail 的 Apps Script，每 10 分鐘把疑似 LINE Pay 的通知信送到
`card-email-ingest`，由伺服器解析金額、商家（去掉「連加*」/「LINE PAY*」前綴）、
卡號末四碼與交易時間（支援民國年），只保留 LINE Pay 消費、略過退款，存進
`capture_inbox`（`source = 'linePay'`），之後與 Apple Pay 共用同一套 LINE 確認流程。
同一封信（Message-ID）只會收一次。

同一支腳本也會轉送彰化銀行數位存款帳戶的「扣帳通知」（`bill.chb.com.tw`）。
依「交易資訊」分類：含「掃碼」/TWPAY 記為 `twPay`，含金融卡/消費/購貨記為
`debitCard`，轉帳、提款等其他扣帳略過。這類通知只有轉出帳號、沒有卡號與商店，
所以對應的是「帳戶」：第一次會在 LINE 問是哪個帳戶並記住。入帳時，金融卡消費若該帳戶
恰好綁了一張金融卡就記成金融卡，其餘記成從該帳戶轉帳。金融卡同時綁在 Apple Pay 時，
10 分鐘內同金額的 Apple Pay 紀錄會讓扣帳通知視為重複。

```powershell
npx supabase db push
npx supabase functions deploy card-email-ingest --no-verify-jwt
npx supabase functions deploy line-webhook --no-verify-jwt
```

金鑰與 Apple Pay 共用（LINE「捷徑設定」→「產生金鑰」的訊息會列出 LINE Pay 網址）；
重新產生金鑰時兩邊都要更新。用 LINE Pay Money／iPASS MONEY 餘額付款不會有
刷卡通知，這條路抓不到。各銀行信件格式未逐一驗證，解析不到時回應
`ignored` 並附原因，可在 Apps Script 執行記錄看到。

### LINE Pay 截圖記帳（付款訊息截圖 → 捷徑擷取文字 → LINE 確認）

有些發卡銀行（例如國泰世華、台新）只有 App 推播或 LINE 官方帳號通知，不寄信，
iPhone 也不讓捷徑讀別的 App 的推播。LINE Pay 官方帳號聊天室裡的每則付款訊息都有
金額、`2026.10.24 20:30 (GMT+0800)` 時間與商店名稱，所以改由截圖擷取：

1. 在「捷徑」新增「LINE Pay 截圖記帳」：「拍攝螢幕快照」（或「取得最新的螢幕快照」）→「從影像擷取文字」→
   「取得 URL 內容」（POST 到 `line-pay-screenshot-ingest`，標頭 `x-capture-token`，
   JSON 本文 `text` ＝ 擷取的文字）→「取得字典值」`message` →「顯示通知」。
2. 可在「設定 → 輔助使用 → 觸控 → 背面輕點」指定這個捷徑。
3. 付款後（或累積幾筆後）在 LINE Pay 聊天室截圖，執行捷徑。

文字辨識在手機上完成，截圖不會上傳。一張截圖可含多筆；標「LINE Pay money」的是
`linePayMoney`：第一次會先問「卡片／帳戶」，再列出卡片或帳戶，選了就記住。只標「LINE Pay」的是
綁定的信用卡 `linePay`，第一次問是哪張卡並記住（綁多張卡輪流用時要改成「不指定」或手動修正）。
同一筆付款以「時間到分鐘＋金額」辨識，重複截圖不會重複建立；超過 30 天的付款與退款會略過。
多筆同時進來時，LINE 先推最新一筆；每處理（入帳或略過）一筆，bot 會接著送出下一筆待確認。

同一個捷徑也能截電信帳單的「代收服務明細」（App Store 等掛在電話費上的消費）。每一列
（`115/09/26 10:11:53`、服務項目、金額）存成 `telecomBill`，入帳時付款方式為「電信帳單繳費」，
不用選卡片或帳戶，之後隨電話費一起繳；須先有一筆付款方式為「電信帳單繳費」的定期支出。
帳單晚一個月才出，所以可匯入 120 天內的消費；同一列以「時間到秒＋金額」辨識，同價格、
相隔一分鐘的多筆購買會分開記。日期、時間、金額欄位數對不起來時整張不收（請截完整的表格），
「小計」與負數（退款）不算。

### 電信代收簡訊自動記帳（捷徑「訊息」自動化 → LINE 確認）

遠傳的「Apple商店交易成功通知」簡訊（`您本次代收金額160元…(訂單編號…)`）一收到就能自動記錄，
不用等帳單：

1. 「捷徑」→「自動化」→「＋」→「訊息」：「寄件者」選 `+886 936-000-816`（或「訊息包含」填
   `交易成功通知`），勾「立即執行」並關掉「執行時通知」。
2. 動作：「取得 URL 內容」，POST 到 `line-pay-screenshot-ingest`，標頭 `x-capture-token`，
   JSON 本文 `text` ＝「捷徑輸入」（訊息內文）。

簡訊沒有交易時間，所以以收到的時間記帳，存成 `telecomBill`；同一個訂單編號只收一次。下個月截
帳單的代收服務明細時，同金額、時間落在簡訊前 30 分鐘到後 1 分鐘內的那一列會視為同一筆，不會重複
建立（同價格的多筆依序一對一配對）。手動貼舊簡訊進來會用現在的時間，請改到網頁修正日期。

```powershell
npx supabase db push
npx supabase functions deploy line-pay-screenshot-ingest --no-verify-jwt
npx supabase functions deploy line-webhook --no-verify-jwt
```

### 信用卡電子帳單自動核對（Gmail 帳單 PDF → 解析 → LINE 確認）

銀行每月寄的加密 PDF 電子帳單由 [`tool/card-statement-gmail-forwarder.gs`](tool/card-statement-gmail-forwarder.gs)
（Gmail Apps Script，每 30 分鐘）送到 `card-statement-ingest`。伺服器用
`STATEMENT_PDF_PASSWORDS` 裡的密碼打開 PDF（unpdf／pdf.js）、讀出結帳日、繳款截止日、
應繳總額與每一筆明細，並檢查「上期金額＋所有明細＝本期應繳」。用卡號末四碼找到卡片、
用結帳日推出帳單月份（`CardBill.month`）找到帳單，再逐筆比對快記帳的消費（同金額、
日期差 4 天內）。

- 本期新增金額跟快記帳試算一致、而且明細加總對得上：直接標記核對（不建立差額交易），
  LINE 只通知。
- 有差額：LINE 列出「帳單有、快記帳沒有」與「快記帳有、帳單沒有」，按「以帳單金額核對」
  會比照網頁的對帳：帳單金額設為銀行數字、差額記為「漏登／其他」並在信用卡負債帳戶建立
  `card-bill-reconciliation:<billId>` 調整、新增一筆對帳紀錄，同時遞增雲端 revision。
- 有差額時也可以按「補上漏記的 N 筆」：帳單有、快記帳沒有的消費會新增成這期帳單的信用卡支出，分類依同一商家上次用的分類、再依關鍵字猜，猜不到記「其他」；跟沒記過的消費金額相同的退款或減免會互相抵銷，其他退款不建立支出（剩下的差額核對時記為「退款」）。補完一致就自動核對。快記帳多出來的消費不會被移動或刪除。
- 上期未繳清的餘額不算本期新增；分期付款列會標「（分期）」。
- 設定的密碼都打不開：PDF 暫存在 `card_statement_imports.pdf_data`，LINE 請你直接回覆密碼
  （30 分鐘內、最多 5 次）。打開或按「略過」後 PDF 立即刪除；密碼不會存檔，但會留在 LINE 聊天記錄。

```powershell
npx supabase secrets set STATEMENT_PDF_PASSWORDS='{"cathay":"A123456789","taishin":"...","tcb":"..."}'
npx supabase db push
npx supabase functions deploy card-statement-ingest --no-verify-jwt
npx supabase functions deploy line-webhook --no-verify-jwt
```

key 可用 `cathay`／`taishin`／`tcb`／`default`；依寄件者判斷銀行後先試該銀行的密碼，再試其他。
Apps Script 用新專案貼上，指令碼屬性設 `KGZ_STATEMENT_URL`（`…/functions/v1/card-statement-ingest`）與
`KGZ_TOKEN`（與 Apple Pay 共用的 `kgz_` 金鑰），執行一次 `runOnce`（會補送最近 40 天）再執行 `install`。
目前驗證過國泰世華、台新的帳單版面；合作金庫用印出的版面重建測試資料，第一次收到真帳單時請留意結果。
其他銀行用共同的欄位名稱解析，讀不出來會在 LINE 說明並記為 `failed`，不會寫入帳務。

### PWA

網站 manifest、Apple Touch Icon、favicon 與 maskable icon 使用深炭灰、
青藍及暖黃色的「借貸扣合勾號」。Chrome／Safari 可將網站加入主畫面；
從官方帳號開啟時則留在 LINE 內建瀏覽器，因此不保證安裝提示或完整的
Service Worker 行為。發布前以 Chrome DevTools 的 Application 面板確認
manifest、icon、scope 與 service worker，並實測安裝後的獨立啟動。

4. 啟動 Flutter Web 時傳入公開設定（OpenAI key 不可放在前端）：

```bash
flutter run -d chrome \
  --dart-define=SUPABASE_URL=https://你的專案.supabase.co \
  --dart-define=SUPABASE_PUBLISHABLE_KEY=sb_publishable_...
```

截圖支援 PNG、JPEG、WebP，一次最多 6 張、單張 6 MB、總計 20 MB。
所有分攤與最終收款皆以整數新台幣計算；外送費、服務費預設不包含本人。
折扣改由每位參與者勾選，預設全不勾；勾選者平均分配，也可固定個別金額，
其餘折扣會由尚未固定的勾選者自動補平。
代訂的人員卡片可用 `－／＋` 逐次調整 1 元附加費；手動調整者會固定，
按「重新分配」只會將差額分給其他自動人員。向他人收取的外送費與服務費
維持逐人無條件進位，真實刷卡成本與進位差額仍分別計入代墊與代收結果。
新增代訂可選手動輸入或 Uber Eats 截圖辨識，兩者共用相同的人員與分攤操作。

## 驗證

```bash
flutter analyze
flutter test
flutter build web --release
npx supabase test db
```

Supabase SQL 測試需要已啟動的 Docker Desktop 或 Podman 本機 stack。

登入後可在「設定」產生測試資料、匯出各類 CSV，或只清除標記為測試資料的內容。

`/collect/{token}` 使用高熵 token 透過限權匿名 RPC 讀取單一付款請求，
付款人可在不同裝置查看金額並按「我已付款」。部署新版 Web App 前必須先
套用 `202608120001_public_collection.sql`；RPC 不會回傳收款人的使用者 ID、
信用卡或其他財務資料，匿名更新也只允許把 `unpaid` 改成 `pending`。

## 原型限制

- 離線時可查看最後成功同步的快取，但不能新增、修改或刪除資料。
- 銀行 QR 內容由使用者自行設定；尚未串接銀行或任何付款 API。
- LINE 官方帳號不處理圖片；Uber Eats 截圖辨識只在網頁瀏覽器內執行。
