# 位置模拟
<!-- impeccable:product-schema 1 -->

## Platform
android

## Product Purpose
将现有 Android 定位模拟工程完善为有正常页面、图标、可验证功能的独立软件。

## Capabilities and Constraints
保留原生 Kotlin 工程和系统模拟位置机制。主要流程为权限设置、真实地图选点与路线管理、定点或路线模拟、参数设置、前台服务运行、运行记录。系统模拟位置需要用户在开发者选项选择本应用；无法保证第三方应用接受模拟数据。传感器数据为应用内预览，NFC 提供普通 NDEF 文字／网址读写与 HCE 手机标签模拟，需要对应硬件。用户要求完全移除卡密、设备授权和原服务器入口。核心功能不依赖自建服务器；地图与地名搜索为联网依赖。

## Brand Commitments
用户确认名称仅为“位置模拟”，浅色背景。本轮确认普通 NFC 标签读写并保留手机模拟标签，要求完善整体位置模拟能力，支持卫星地图；后续明确要求国内百度或高德，当前选择高德官方 Android SDK。界面参考新版 Apple Liquid Glass，并新建公开 GitHub 仓库和自动 APK 构建。

## Evidence on Hand
现有 android/app/src、docs/FEATURE_MATRIX.md 与旧版模拟器截图。旧文档中的“全功能复刻”不是实测兼容性承诺。
