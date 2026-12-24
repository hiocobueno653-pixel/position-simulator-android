# NFC：标签读写、应用内页面直达与手机模拟

入口：底部「NFC」标签页（首页「NFC 快捷运行」也会列出最近保存的卡片）。

## 普通标签读取与写入

- **读取**：点击“开始读取 NFC 标签”后贴卡，支持普通 NDEF Text（UTF-8 / UTF-16）、URI、Android Application Record（TNF=4 `android.com:pkg`）、MIME 记录。读取后立即弹出保存框，保存为卡片后下次无需再贴卡。
- **写入**：在“写入普通标签”选择“文字”或“网址 / 深链”，输入内容后点击“开始写入标签”并贴卡。
  - 网址模式支持 `http://`、`https://`、应用自定义 Scheme（如 `campus://checkin?id=1`）以及 Android `intent://...;end`。
  - 拒绝 `file://`、`content://`、`javascript:` 等本地或危险 URI。
  - 可写 NDEF 标签先校验只读与 `maxSize` 容量，写入后读回比对；空白 NDEF Formatable 标签会先格式化再读回核验。失败会停止写入模式并显示具体原因。

## 点击卡片：优先打开对应应用页面

保存卡片点击后按以下顺序执行，命中即停止：

1. **系统 NFC 标签直达**：对标签里的 URI 记录以 `ACTION_NDEF_DISCOVERED` 启动，附带同卡 AAR 包名与原始 NDEF 消息（`EXTRA_NDEF_MESSAGES`）——与把标签贴到手机时系统 NFC 服务的派发方式一致。支付宝“碰一下”等标签只认这个入口（例如 `render.alipay.com/p/s/ulink/qd?...&scheme=alipay://nfc/app?...` + `com.eg.android.AlipayGphone`）。
2. **原始 URI 的 `ACTION_VIEW`**：App Link / 网页 / 自定义 Scheme；若同卡有唯一 AAR 包名，先以 `setPackage` 限定目标应用尝试直达，再回退通用处理。
3. **跳转参数深链**：包装 URL 查询参数中的 `scheme / deeplink / deep_link / applink / target / url / redirect` 等自定义 Scheme 或 `intent://...;end`，以及文字记录中的链接。此类链接只作兜底：直接打开应用内中转链接往往只命中一个立即退出的 Activity（`startActivity` 不报错但没有任何界面反应）。
4. **应用首页兜底**：仅当所有页面入口都抛出异常（无法解析/无匹配 Activity）时，才用 `getLaunchIntentForPackage` / `LAUNCHER` 启动 AAR 应用。

Android 端不再依赖 `queryIntentActivities` 预检（Android 11+ 包可见性可能误判），而是直接尝试启动并捕获 `ActivityNotFoundException / SecurityException`。`intent://` 会安全清理 flags、selector 与 clipData，并支持 `browser_fallback_url` 网页兜底。

返回值包含 `ok`、`exact`、`launchedBy`（`ndef` / `intent-uri` / `deeplink` / `scheme` / `web` / `package`）与 `note`。卡片详情页显示完整跳转执行顺序；若只启动了应用首页，界面会明确提示“未匹配到页面直达入口”，不再伪装成成功直达页面。

## 手机模拟（HCE）

- 已保存卡片右侧 ⋯ → “手机模拟此卡片（HCE）”，使用 HostApduService 把原始 NDEF 字节作为只读 NFC Forum Type 4 标签（AID `D2760000850101`）对外发出。
- “兼容读取手机模拟标签”用于读取另一台手机发出的 HCE 标签（NFC-A + `SKIP_NDEF_CHECK`，走 ISO-DEP Type 4 读取）；普通贴纸标签保持关闭。
- 开始读卡或写卡时会暂停 HCE 首选服务，结束或取消后若 HCE 仍启用则自动恢复。

## 数据与原生桥

- 卡片存储：`SharedPreferences` 的 `position_simulator.nfc.cards.v1`（JSON）；HCE 当前卡 id 存 `position_simulator.nfc.hceCard.v1`。
- `nfcStartReader {compat}` / `nfcStopReader`：进入 / 退出 ReaderMode。
- `nfcPrepareWrite [bytes]` / `nfcCancelWrite`：进入 / 取消写入模式。
- 事件 `nfcTag {bytes, uid, tech}`、`nfcError`、`nfcWriteResult {ok, message}`。
- `nfcRunActions {actions, bytes}`（兼容旧版直接传动作列表）：返回 `{ok, exact, launchedBy, package, note, fallbackReason?, notes?}`；`bytes` 为卡片原始 NDEF 消息，供 `ndef` 动作携带 `EXTRA_NDEF_MESSAGES`。
- `nfcSetHce {bytes} | null`：启用 / 停止手机模拟。

## 限制

页面直达依赖标签本身携带正确的 App Link、Scheme、Intent URI 或可解析跳转参数。仅有 AAR 包名、没有页面地址的标签无法推断具体页面，只能启动应用首页并给出提示。没有 NFC 硬件的模拟器可查看已保存卡片，但不能完成射频读写或 HCE；实体标签写入与跨应用跳转仍需真机验证。
