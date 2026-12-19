# NFC 卡片：读取一次，点击自动运行

入口：设置 → 工具 → NFC 卡片（二级页）。

## 用法

1. 点击「开始读取 NFC 标签」，把 NFC 标签贴到手机背部。
2. 读到的 NDEF 会解码成记录列表并弹出保存框，可改名后「保存」。
3. 之后在「已保存 NFC 卡片」里点击该卡片即可**自动运行**，无需再贴卡：
   - 网址记录（well-known URI）→ 用系统 `ACTION_VIEW` 打开，可触发 deeplink 应用跳转；
   - Android Application Record（TNF=4，`android.com:pkg`）→ 直接 `getLaunchIntentForPackage` 拉起应用；
   - 文字记录如果是 http(s) 网址 → 同样按链接打开；纯文字会显示在卡片详情里可复制。
4. 卡片右侧 ⋯：重命名 / 手机模拟此卡片（HCE）/ 删除。手机模拟会用 HostApduService 把该卡保存的原始 NDEF 字节以只读 NFC Forum Type 4 标签（AID `D2760000850101`）对外发出，另一台手机可读取。
5. 「兼容读取手机模拟标签」开关：读取另一台手机发出的 HCE 标签时必须开启（NFC-A + SKIP_NDEF_CHECK，走 ISO-DEP Type 4 读取）；普通贴纸标签保持关闭。

## 数据

- 保存内容：原始 NDEF 字节（列表） + 解码后的记录（kind / value / mime）+ UID、tech、创建时间、名称。
- 存储：`SharedPreferences` 的 `position_simulator.nfc.cards.v1`（JSON），HCE 当前卡 id 存 `position_simulator.nfc.hceCard.v1`。
- 解码支持：NDEF Text（UTF-8 / UTF-16）、URI、Android Application Record、MIME、其他记录（显示字节数）；分块记录不支持。
- 设备 NFC 状态（hasNfc / nfcEnabled / hceSupported）通过 `getStatus` 返回，`nfcTag` / `nfcError` 为原生事件。

## 原生桥

| 方法 / 事件 | 作用 |
|---|---|
| `nfcStartReader {compat}` / `nfcStopReader` | 进入 / 退出 NfcAdapter.enableReaderMode |
| 事件 `nfcTag {bytes, uid, tech}` / `nfcError` | 读取成功 / 失败 |
| `nfcRunActions [{type:'uri'|'package', value}]` | 执行已保存卡片的自动跳转，返回 `{ok, notes}` |
| `nfcSetHce {bytes} \| null` | 设为 / 停止手机模拟（HCE） |

## 限制

没有 NFC 硬件的模拟器/设备只能查看已保存卡片（页面会显示「此设备没有 NFC 硬件」）。
HCE 需要设备支持 NFC 卡模拟并在系统设置中开启 NFC。
