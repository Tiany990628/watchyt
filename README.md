# WatchYT

自己做的免費 YouTube 播放器：iPhone App + Apple Watch App 包在同一個 IPA 裡，
用 SideStore 以免費 Apple ID 簽名安裝（7 天需重新整理一次）。

- 分類瀏覽（熱門音樂／新聞／遊戲／搞笑／科技／直播）、搜尋、收藏、觀看紀錄
- iPhone 版可貼上 YouTube 連結直接播放
- 畫質 360p／480p（iPhone 另有 720p），直播走 HLS
- 非 YouTube 官方 App；年齡限制／地區限制／需登入的影片無法播放

建置：GitHub Actions（macos-15 + XcodeGen）產出未簽名 IPA，
下載後用 SideStore 簽名安裝，再到 iPhone「Watch」App 安裝手錶版。
