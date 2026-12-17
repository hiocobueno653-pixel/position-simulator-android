# 开源参考与第三方服务

本项目的 Android 业务实现由本项目编写。下列开源示例用于核对标准协议、生命周期和地图坐标顺序，没有将其完整源码或安装包复制进仓库。

- [grundid/host-card-emulation-sample](https://github.com/grundid/host-card-emulation-sample)，MIT；参考 HCE 服务和 Reader Mode 的配合。阅读提交 `8b9b9272ffc58a9f32b6a6125a4508cbbcb79baf`。
- [MichaelsPlayground/NfcHceNdefEmulator](https://github.com/MichaelsPlayground/NfcHceNdefEmulator)，Apache-2.0；参考 NFC Forum Type 4 的应用选择、CC 文件、NDEF 文件、NLEN 和 ISO-DEP 读取流程。阅读提交 `fa2ca23d78004ef4a3823010ef7838ea1597f3cb`。本项目重新实现状态机，增加严格长度检查、分段读取、EOF 状态及不可变会话快照。
- 4.1 版本参考 [OpenLayers XYZ Esri 示例](https://openlayers.org/en/latest/examples/xyz-esri.html)，BSD-2-Clause；参考 ArcGIS REST 栅格瓦片地址的 `{z}/{y}/{x}` 顺序。没有集成 OpenLayers JS。
- 4.2 集成高德地图官方 Android SDK 合包 `11.3.100_loc11.3.101_sea9.8.1`（地图 11.3.100、搜索 9.8.1；合包的定位客户端未初始化）。SDK 和地图数据适用高德许可，不属于本项目 MIT 许可；依赖从 Maven Central 拉取，不把 SDK 二进制复制进源码仓库。
- AndroidX Core KTX、Kotlin 标准库：Apache-2.0。平台 API 来自 Android SDK。

规范与平台文档：

- [Android HCE](https://developer.android.com/develop/connectivity/nfc/hce)
- [Android Reader Mode](https://developer.android.com/reference/android/nfc/NfcAdapter#enableReaderMode(android.app.Activity,%20android.nfc.NfcAdapter.ReaderCallback,%20int,%20android.os.Bundle))
- [Android NDEF](https://developer.android.com/reference/android/nfc/tech/Ndef)

地图和影像属于各自的数据提供方，不是本项目 MIT 许可的一部分。地图始终显示来源，授权细节见 [地图服务](docs/MAP_SERVICES.md)。Apple 和 Liquid Glass 名称仅用于说明视觉参考，本项目不属于 Apple。
