param([switch]$DebugBuild)
$ErrorActionPreference = 'Stop'
if (-not $env:ANDROID_HOME) { $env:ANDROID_HOME = Join-Path $env:LOCALAPPDATA 'Android\Sdk' }
$env:ANDROID_SDK_ROOT = $env:ANDROID_HOME
$taskAndroid = Join-Path $PSScriptRoot 'android'
$taskSigning = Join-Path $taskAndroid 'signing.properties'
if (-not $DebugBuild -and -not (Test-Path -LiteralPath $taskSigning)) {
    $taskKeyDirectory = Join-Path $taskAndroid 'keystore'
    New-Item -ItemType Directory -Force -Path $taskKeyDirectory | Out-Null
    $taskKey = Join-Path $taskKeyDirectory 'position-release.jks'
    if (Test-Path -LiteralPath $taskKey) { throw '签名密钥已存在但 signing.properties 丢失，请恢复配置；不会覆盖原密钥。' }
    $taskRandom = New-Object byte[] 32
    $taskRng = [Security.Cryptography.RandomNumberGenerator]::Create()
    $taskRng.GetBytes($taskRandom); $taskRng.Dispose()
    $taskPassword = [Convert]::ToBase64String($taskRandom)
    $env:POSITION_BUILD_KEY_PASSWORD = $taskPassword
    try {
        & keytool -genkeypair -keystore $taskKey -storetype JKS -alias position -keyalg RSA -keysize 3072 -validity 10000 -dname 'CN=Position Simulator, OU=Local Android App' -storepass:env POSITION_BUILD_KEY_PASSWORD -keypass:env POSITION_BUILD_KEY_PASSWORD
        if ($LASTEXITCODE -ne 0) { throw '创建本地签名密钥失败' }
        $taskProperties = "storeFile=keystore/position-release.jks`nstorePassword=$taskPassword`nkeyAlias=position`nkeyPassword=$taskPassword`n"
        [IO.File]::WriteAllText($taskSigning, $taskProperties, [Text.UTF8Encoding]::new($false))
    } finally { Remove-Item Env:\POSITION_BUILD_KEY_PASSWORD -ErrorAction SilentlyContinue }
}
$taskVariant = if ($DebugBuild) { 'Debug' } else { 'Release' }
& "$taskAndroid\gradlew.bat" -p $taskAndroid --no-daemon --console=plain "assemble$taskVariant" testDebugUnitTest "lint$taskVariant"
if ($LASTEXITCODE -ne 0) { throw '构建或验证失败，请检查上方输出。' }
$taskOutput = Join-Path $PSScriptRoot 'dist'
New-Item -ItemType Directory -Force -Path $taskOutput | Out-Null
$taskVariantLower = $taskVariant.ToLowerInvariant()
$taskVersion = [regex]::Match([IO.File]::ReadAllText((Join-Path $taskAndroid 'app\build.gradle.kts')), 'versionName\s*=\s*"([^"]+)"').Groups[1].Value
if (-not $taskVersion) { throw '无法读取 Android 版本号' }
$taskApk = Join-Path $taskOutput "位置模拟-$taskVersion-$taskVariantLower.apk"
Copy-Item -LiteralPath "$taskAndroid\app\build\outputs\apk\$taskVariantLower\app-$taskVariantLower.apk" -Destination $taskApk -Force
Write-Host "已生成：$taskApk"
Get-FileHash -LiteralPath $taskApk -Algorithm SHA256 | Format-List
