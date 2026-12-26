# WatchYT

自己做的免費 YouTube 播放器：iPhone App + Apple Watch App 包在同一個 IPA 裡，
用 SideStore 以免費 Apple ID 簽名安裝（7 天需重新整理一次）。

- 手錶版：分類瀏覽（熱門音樂／新聞／遊戲／搞笑／科技／直播）、搜尋、
  全螢幕播放、收藏、觀看紀錄
- iPhone 版：設定頁式首頁，貼上 YouTube 連結播放、預設畫質、收藏、觀看紀錄、
  手錶安裝說明
- 畫質 360p／480p／720p（預設 480p）；串流依序嘗試 HLS、整合串流、
  分離影音串流，直播走 HLS
- 免登入、無訂閱、無廣告；非 YouTube 官方 App，
  年齡限制／地區限制／需登入的影片無法播放

建置：GitHub Actions（macos-15 + XcodeGen）產出未簽名 IPA，
下載後用 SideStore 簽名安裝，再到 iPhone「Watch」App 安裝手錶版。
注意：原版 SideStore 不一定會幫手錶版簽名，手錶版可能裝不上去。
