# 5.1.4 包名、NFC 与 Key 安全调整

- Android 包名和命名空间统一为 `com.positionsimulator`。包名改变后系统将其识别为新应用，旧包名安装的数据不会自动迁移。
- 删除 NFC 标签读写、手机 HCE 模拟、相关页面、后台服务、权限、协议实现和测试。
- 移除应用内高德 Key 输入及本机偏好存储；构建 Key 只注入 Android manifest，不再复制到 `BuildConfig`。
- 地图设置显示当前应用包名和签名 SHA1，供高德控制台限制 Key 使用范围。

高德 Android SDK Key 是客户端 Key，仍可从 APK 的 manifest 读取，客户端代码无法将它隐藏。应在高德控制台把 Key 限制到 `com.positionsimulator` 及正式签名 SHA1，并只启用地图、搜索所需服务。旧包名的 Key 绑定不会自动适配新包名；调整控制台绑定后地图才可正常工作。旧版本 APK 中已分发的 Key 也不会因源码修改而撤回。
