# 高德地图与地点搜索

4.2 使用**高德官方原生 Android 地图 SDK**，标准地图、卫星影像、POI 与地址搜索均由高德提供，不再使用 OSM、Esri 或 Nominatim。没有抓取未公开的高德／百度瓦片接口，也不通过网页截图模拟地图。

依赖固定为 Maven Central 发布的 `com.amap.api:3dmap-location-search:11.3.100_loc11.3.101_sea9.8.1`。其中包含地图、搜索与定位库；应用仅初始化地图和搜索，不创建高德定位客户端，真实定位和模拟位置继续使用 Android 系统 API。

## 使用与隐私

- 首次进入地图需阅读并同意高德隐私说明；未同意时不初始化 SDK。拒绝不影响已有路线的定位模拟。
- 使用标准／卫星按钮切换地图，保留 SDK 内置高德 Logo、比例尺与来源。卫星／航空影像不是实时画面。
- 地图使用 GCJ-02，路线内部也是 GCJ-02，直接传递给 SDK。GPX、手动输入的 WGS-84 坐标与 Android 系统位置输出在边界转换，避免重复转换产生偏移。
- SDK 只在地图页面持有有效生命周期；退出销毁、进入后台暂停，使用 TextureMapView 避免 ScrollView 和页面切换时的 Surface 穿透。
- 地点搜索使用官方 POI 搜索，必要时后备到高德地址地理编码；无结果／网络失败／Key 错误不会伪造结果。支持直接输入 `纬度,经度`。
- 路线、运行记录、标签内容保留在本机；地图、搜索请求和 SDK 所需的设备／网络信息会交给高德处理，详见[高德隐私政策](https://lbs.amap.com/pages/privacy/)。
- 高德服务、SDK 和影像适用其自己的条款与配额，不属于本项目 MIT 许可。账号类型和使用范围应与实际用途相符。

## Key 与构建

高德 Android SDK Key 绑定包名和 APK 签名，[官方申请指引](https://lbs.amap.com/api/android-sdk/guide/create-project/get-key/)。选择“Android 平台 SDK”，包名填写 `com.tinghai.campusrun`。

当前正式包证书 SHA1：

```text
40:91:65:E2:F3:7B:C4:19:68:BE:B0:CF:C0:12:E1:93:5C:87:54:26
```

本地可用环境变量 `AMAP_ANDROID_KEY`，或创建被 Git 忽略的 `android/amap.properties`：

```properties
androidKey=在高德控制台创建的32位AndroidSDKKey
```

GitHub 自动打包从 Actions Secret **`AMAP_ANDROID_KEY`** 读取；正式发布步骤在缺少 Key 时失败，避免发布未配置地图的安装包。Key 不提交到源码，客户端 APK 中的 Key 依靠包名与签名绑定限制使用。

设置 → 高德地图设置，可查看当前安装包的包名、SHA1，配置本机 Key 或撤回地图隐私同意。自行构建／Fork 需注册自己的签名，不能直接复用另一个 APK 的注册信息。CI 调试包签名与正式包不同，地图验证请使用正式包或注册对应调试证书。

## 验证边界

ARM64 地图库的 ELF PT_LOAD 对齐为 16 KB；32 位 ARM 地图库为 4 KB，适用于对应的 32 位设备。APK 还需通过 zipalign 检查。

高德 Key、账号认证与服务权限完成后，必须使用对应正式签名 APK 验证地图实际显示、卫星切换、搜索、点位编辑与位置输出；编译成功不等于在线地图鉴权成功。
