# WristPlay App Store 上架審查報告（2026-12-27，v1.4.18 (27)）

結論：**目前形態近乎必退**，主因不是版面，是內容授權（5.2.2 / 5.2.3）。
其他項目多數可補齊。沒有開發者帳號前不送審。

## 致命阻擋（Blockers）

1. **5.2.2 第三方服務內容無授權**
   YouTube（非官方 InnerTube 解析＋自有伺服器 HLS 代理）、抖音（簽名 feed）、
   Bilibili（未簽名 API）都不是各平台條款明確允許的存取方式，
   Apple 要求授權證明時拿不出來。YouTube 條款只允許官方 Data API 與嵌入播放器，
   並禁止去廣告、背景播放、下載/分離影音軌——本 App 三項都有
   （`UIBackgroundModes: audio`、PlayerView 下載分離軌合成、無廣告串流）。
2. **5.2.3 下載第三方媒體**
   `Shared/PlayerView.swift` downloadedCompositionItem 下載影/音軌本機合成，
   正是 5.2.3 明列行為（明列 YouTube）。
3. **商標/誤導（5.2.1、2.3）**
   首頁平台列直接用 YouTube / 抖音 / Bilibili 名稱；名稱 WristPlay 本身已避開，
   但商店描述/截圖若主打三平台名稱，退件與下架風險高。
4. **UGC 年齡與檢舉（1.2）**
   可觸及不受控網路影片內容，無檢舉/封鎖/過濾機制；年齡分級至少 13+ 起跳，
   抖音推薦內容不可控可能更高。

## 可補齊項目（Fixable）

- 隱私政策 URL：草稿已備 `privacy-policy.md`，需上線到公開網址並在 App 內連結（目前 App 內無）。
- Support URL：需真實聯絡頁面/email（1.5），目前無。
- PrivacyInfo.xcprivacy：缺。用了 UserDefaults/@AppStorage，需宣告 CA92.1。
- Export compliance：project.yml 未設 `ITSAppUsesNonExemptEncryption`，應設 NO（只用 HTTPS）。
- App Privacy 標籤：無帳號、無追蹤；但後端（wristplay.pages.dev、yoinktw.pages.dev）
  會看到請求 IP 與影片 ID，標籤要誠實宣告「使用資料/診斷」依實際 log 而定。
- 截圖：iPhone 6.9" 與 Watch 416×496（Series 11）各需一組，目前無；
  截圖避免放他人影片畫面特寫。
- Metadata：名稱/副標/描述/關鍵字未備；關鍵字不得塞 YouTube 等商標。
- 建置：CI 需確認 Xcode 26 / iOS 26 + watchOS 26 SDK；deployment target iOS 17/watchOS 10 可保留。
- 審核備註草稿已備 `reviewer-notes.md`；免登入是優點。

## 三條路線

A. **照現形態送審**：預期 5.2.2/5.2.3 退件，可能連帶帳號警告。不建議。
B. **合規改造**：YouTube 改官方嵌入播放器（手錶上體驗受限）、抖音/Bilibili 移除或取得授權、
   移除下載合成與背景播放、加檢舉與年齡閘門。能過審但功能大縮水。
C. **維持側載**：不上架，現況繼續用；或只上 TestFlight 外部測試（仍需審查 Beta App Review，
   同樣查 5.2，風險相同但影響較小）。

建議：先辦開發者帳號（US$99/年）前先選路線；選 B 我再逐項改造，選 C 就不花錢。
