# 地图与地名搜索

应用的标准图层使用 [OpenStreetMap 栅格瓦片](https://operations.osmfoundation.org/policies/tiles/)，卫星图层使用 [Esri World Imagery](https://services.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer)。地点优先使用系统 Geocoder，没结果时使用 [Nominatim 搜索](https://operations.osmfoundation.org/policies/nominatim/)。这些公共服务没有可用性保证，不需要用户创建授权服务器。

- 地图只下载当前实际浏览区域，不批量扫描、不提供离线区域下载；本地瓦片缓存至少七天，过期使用条件请求。
- 显示 `© OpenStreetMap contributors`，使用明确标识应用的 User-Agent。
- 地名搜索必须点按提交，不提供自动补全；同一界面请求完成后至少间隔 1.5 秒，同一查询本地缓存。
- Nominatim 的总量限制是整个应用每秒最多一次，并非每位用户各一次。当前默认配置面向个人测试；公开分发、多用户或较大调用量必须更换合适服务或配置自建代理，不能依靠每台设备的限速满足总量要求。
- 设置 → 地图数据源可以更换 HTTPS 瓦片模板和兼容 Nominatim 的搜索服务，无需重新打包。不同服务需要遵守其授权和署名要求。
- 首页和编辑地图都能在标准／卫星间切换并记住选择。卫星图层使用真实的卫星／航空影像，拍摄时间与清晰度因区域而异，不是实时画面。Esri 地址顺序是 `{z}/{y}/{x}`，与 OSM 的 `{z}/{x}/{y}` 不同。
- World Imagery 来源元数据为 `Esri, Vantor, Earthstar Geographics, and the GIS User Community`。地图显示署名，点按底部来源可查看完整说明与服务页面。影像授权属于数据方，不因本软件开源而授予影像再分发权；仅按需浏览，不提供批量下载或影像打包。请遵守 [Esri 使用条款](https://www.esri.com/en-us/legal/terms/full-master-agreement)。
- 网络请求会向服务提供方暴露所浏览区域、搜索词及连接信息；路线与运行记录保存在本机，不上传到作者的服务器。
- 路线内部为 GCJ-02；地图投影／OSM、系统定位输出和 GPX 均为 WGS-84，在边界统一转换。

网络中断时，地图显示加载状态而不伪造道路；已有路线、参数设置与模拟引擎仍可在本地运行。恢复网络后自动重试。
