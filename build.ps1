param([switch]$DebugBuild)
$ErrorActionPreference = 'Stop'
# 位置模拟 5.0 主线是 Flutter（flutter_app/）。正式 APK 由 GitHub Actions 构建并发布：
#   .github/workflows/flutter.yml  (push main / tag v*)
if (-not $env:ANDROID_HOME) { $env:ANDROID_HOME = Join-Path $env:LOCALAPPDATA 'Android\Sdk' }
$env:ANDROID_SDK_ROOT = $env:ANDROID_HOME
$flutter = 'D:\tools\flutter\bin\flutter.bat'
if (-not (Test-Path -LiteralPath $flutter)) { $flutter = (Get-Command flutter -ErrorAction SilentlyContinue).Source }
if (-not $flutter) { throw '未找到 Flutter。请安装 Flutter 3.47.6 或把它加入 PATH。' }
$app = Join-Path $PSScriptRoot 'flutter_app'
Push-Location $app
try {
    & $flutter pub get
    if ($LASTEXITCODE -ne 0) { throw 'flutter pub get 失败' }
    & $flutter analyze --no-fatal-infos
    & $flutter test
    if ($LASTEXITCODE -ne 0) { throw 'Flutter 测试失败' }
    if ($DebugBuild) { & $flutter build apk --debug; if ($LASTEXITCODE -ne 0) { throw 'Flutter debug 构建失败' } }
    else { Write-Host '5.0 不本地打包正式 APK。推送到 GitHub 后由 .github/workflows/flutter.yml 构建并发布。' }
} finally { Pop-Location }
