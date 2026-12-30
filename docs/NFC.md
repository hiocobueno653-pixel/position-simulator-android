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
- **状态机与一致性**：原生 `HceController` 把「磁盘内容 + 开关 + 卡片 id」与「系统首选卡模拟服务注册」当作一个整体处理：
  - 启用 / 切换卡片：先原子写入（`commit()` + 读回校验）再注册首选服务；任一步失败都回滚到启用前的快照，并返回真实快照 `{ok, error?, active, cardId, preferred}`。A 卡模拟中切换 B 卡失败会自动恢复到 A，不会假成功，也不会留下半启用状态。
  - 停止：先取消首选服务再原子清除；清除失败时恢复首选服务注册并返回失败，卡片保持“模拟中”。删除正在模拟的卡片会先确认停止成功，否则中止删除。
  - Flutter 侧 `AppState` 以原生返回的快照为准同步 `nfcHceCardId` 与 `hceActive / hceCardId / hcePreferred`；若原生声称成功但快照与请求不符（例如要求启用却得到未启用、返回了另一张卡），按失败处理并同步真实状态。
  - 启动 / 回到前台时对账：Dart 侧残留但原生未启用 → 清除 Dart 记录；原生启用但卡片已不存在 → 尽力关闭原生；旧版本原生只保存内容没有卡片 id → 用 Dart 侧卡片自动补齐关联；原生启用了另一张存在的卡片 → 以原生为准。
  - 并发保护：同一时间只允许一个 HCE 切换请求，重复点击返回「正在切换手机模拟，请稍候」，不会并发写入或错乱回滚。
- **生效条件**：Android 的首选卡模拟服务只在 WaySpace 处于前台（Activity resumed）时生效。界面按真实状态显示「模拟中 / 读取中暂停 / NFC 未开启 / 待前台激活」，开启后 NFC 页会提示“保持本应用在前台，另一台设备贴靠背面即可读取”，并提供「手机模拟提示」入口跳转系统 NFC 设置。切到后台或锁屏后首选服务会被系统收回，回到前台自动重新注册；系统 NFC 关闭时如实显示「NFC 未开启」。
- 开启手机会同步结束读卡模式并收起“等待贴卡”；开始读卡时卡片标记为“读取中暂停”，停止读卡后自动恢复首选服务并刷新状态。
- 协议细节：Type 4 Tag v2.0，CC 声明 MLe / MLc = 240 字节（保证 240 + 2 字节状态字 + ISO-DEP 帧头不超过 256 字节单帧上限）、NDEF 文件容量 8192 字节（含 2 字节 NLEN，最大 NDEF 消息 8190 字节，与 Dart 侧上限一致）。原实现声明 MLe = 255，部分读卡器读取超长单帧时可能中断。会话快照、分段读取、6282/6B00 等状态码行为保持不变，`reset` 与 `process` 均串行化。
- “兼容读取手机模拟标签”用于读取另一台手机发出的 HCE 标签（NFC-A + `SKIP_NDEF_CHECK`，走 ISO-DEP Type 4 读取）；即使未开启兼容读取，读取端在系统 NDEF 技术缺失、读取失败或内容为空时也会自动回退到 ISO-DEP Type 4 读取，普通贴纸标签仍优先走系统 NDEF。
- 开始读卡或写卡时会暂停 HCE 首选服务，结束或取消后若 HCE 仍启用则自动恢复。
- HCE 开关与卡片内容使用单次 `commit()` 原子落盘并读回校验，避免应用被系统回收后服务读到旧数据或出现“开关开、内容空”的损坏状态。
- 对应的 Kotlin 单元测试位于 `flutter_app/android/app/src/test/kotlin/com/wayspace/nfc/`（`HceControllerTest`、`Type4TagTest`），可在 `flutter_app/android` 下运行 `gradlew testDebugUnitTest`。

## 数据与原生桥

- 卡片存储：`SharedPreferences` 的 `position_simulator.nfc.cards.v1`（JSON）；HCE 当前卡 id 存 `position_simulator.nfc.hceCard.v1`。
- `nfcStartReader {compat}` / `nfcStopReader`：进入 / 退出 ReaderMode。
- `nfcPrepareWrite [bytes]` / `nfcCancelWrite`：进入 / 取消写入模式。
- 事件 `nfcTag {bytes, uid, tech}`、`nfcError`、`nfcWriteResult {ok, message}`。
- `nfcRunActions {actions, bytes}`（兼容旧版直接传动作列表）：返回 `{ok, exact, launchedBy, package, note, fallbackReason?, notes?}`；`bytes` 为卡片原始 NDEF 消息，供 `ndef` 动作携带 `EXTRA_NDEF_MESSAGES`。
- `nfcSetHce {bytes, cardId} | null`：启用 / 切换 / 停止手机模拟；返回始终包含真实快照 `{ok, error?, active, cardId, preferred}`，首选服务注册失败或落盘失败会回滚并返回 `ok: false`。
- 状态事件 `getStatus` 新增 `hceCardId`（原生记录的模拟卡片 id）与 `hcePreferred`（当前是否已注册首选服务），与 `hceActive`（磁盘快照是否启用）一起供 Flutter 对账。
- `openNfcSettings`：打开系统 NFC 设置页。

## 限制

页面直达依赖标签本身携带正确的 App Link、Scheme、Intent URI 或可解析跳转参数。仅有 AAR 包名、没有页面地址的标签无法推断具体页面，只能启动应用首页并给出提示。没有 NFC 硬件的模拟器可查看已保存卡片，但不能完成射频读写或 HCE；实体标签写入与跨应用跳转仍需真机验证。
