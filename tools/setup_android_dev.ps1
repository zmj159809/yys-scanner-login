#Requires -Version 7
<#
.SYNOPSIS
  把 Flutter + JDK + Android SDK 全部安装到 D:\Android-dev，C 盘不留缓存。

.DESCRIPTION
  为 yys-scanner-login 准备 Android 构建环境。所有大体积缓存均重定向到 D 盘：
    PUB_CACHE        -> D:\Android-dev\pub-cache      (Dart 包)
    GRADLE_USER_HOME -> D:\Android-dev\gradle         (Gradle 依赖，通常最大)
    ANDROID_USER_HOME-> D:\Android-dev\android-home   (adb 密钥 / AVD，默认在 C)
    ANDROID_HOME     -> D:\Android-dev\android-sdk
  国内网络默认走 flutter-io.cn 镜像。

.EXAMPLE
  pwsh -NoProfile -File tools/setup_android_dev.ps1 -Stage download
  pwsh -NoProfile -File tools/setup_android_dev.ps1 -Stage env
  pwsh -NoProfile -File tools/setup_android_dev.ps1 -Stage sdk
#>
[CmdletBinding()]
param(
  [string]$Root = "D:\Android-dev",
  [ValidateSet("download", "env", "sdk", "doctor", "all")]
  [string]$Stage = "all",
  [string]$FlutterVersion = "3.50.2",
  [string]$FlutterSha256 = "66e36808bef44e7eea605e13cb18e809ff6529d4fbda8bb330a0a1e6603775e8",
  # 注意：新版 Android CLI 用斜杠路径（platforms/android-36），不是老式分号
  # （platforms;android-36）。分号在 Windows 上还会被 cmd.exe 当分隔符拆开，
  # 导致 "Package platforms not found" —— 必须用斜杠。
  [string]$AndroidPlatform = "platforms/android-36",
  [string]$AndroidBuildTools = "build-tools/36.1.0",
  # Flutter 3.50 模板要求的 NDK 版本。必须预装：Flutter/AGP 的自动安装会用
  # 老式分号包名 ndk;28.2.13676358，在 Windows 上被 cmd.exe 拆开而失败
  # （报 "Package ndk not found" + "Package 28.2.13676358 not found"）。
  [string]$AndroidNdk = "ndk/28.2.13676358"
)

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"

$FlutterBase = "https://storage.flutter-io.cn"
$PubHosted   = "https://pub.flutter-io.cn"
$JdkUrl  = "https://github.com/adoptium/temurin17-binaries/releases/download/jdk-17.0.21.1%2B2/OpenJDK17U-jdk_x64_windows_hotspot_17.0.21.1_2.zip"
$CmdToolsUrl = "https://dl.google.com/android/repository/commandlinetools-win-17093898_latest.zip"

$dl       = Join-Path $Root "downloads"
$flutter  = Join-Path $Root "flutter"
$jdk      = Join-Path $Root "jdk"
$sdk      = Join-Path $Root "android-sdk"
$cmdLatest = Join-Path $sdk "cmdline-tools\latest"

function Info($m) { Write-Host "[*] $m" -ForegroundColor Cyan }
function Ok($m)   { Write-Host "[+] $m" -ForegroundColor Green }
function Warn($m) { Write-Host "[!] $m" -ForegroundColor Yellow }

function Fetch($url, $dest) {
  if (Test-Path -LiteralPath $dest) { Ok "已存在，跳过下载: $(Split-Path $dest -Leaf)"; return }
  Info "下载 $url"
  $aria = Get-Command aria2c -ErrorAction SilentlyContinue
  if ($aria) {
    & aria2c -x8 -s8 -k1M --file-allocation=none --console-log-level=warn `
      -d (Split-Path $dest -Parent) -o (Split-Path $dest -Leaf) $url
    if ($LASTEXITCODE -ne 0) { throw "aria2c 失败: $url" }
  } else {
    Invoke-WebRequest -Uri $url -OutFile $dest -UseBasicParsing -TimeoutSec 1800
  }
  Ok ("下载完成 {0:N1} MB" -f ((Get-Item -LiteralPath $dest).Length / 1MB))
}

function Extract($zip, $dest) {
  New-Item -ItemType Directory -Force -Path $dest | Out-Null
  $seven = Get-Command 7z -ErrorAction SilentlyContinue
  if ($seven) { & 7z x -y -bso0 -bsp0 "-o$dest" $zip | Out-Null }
  else { Expand-Archive -LiteralPath $zip -DestinationPath $dest -Force }
  if ($LASTEXITCODE -and $LASTEXITCODE -ne 0) { throw "解压失败: $zip" }
}

# ---------------------------------------------------------------- download
function Stage-Download {
  New-Item -ItemType Directory -Force -Path $Root, $dl | Out-Null

  # Flutter
  if (Test-Path -LiteralPath (Join-Path $flutter "bin\flutter.bat")) {
    Ok "Flutter 已就位"
  } else {
    $z = Join-Path $dl "flutter_$FlutterVersion.zip"
    Fetch "$FlutterBase/flutter_infra_release/releases/stable/windows/flutter_windows_$FlutterVersion-stable.zip" $z
    $h = (Get-FileHash -LiteralPath $z -Algorithm SHA256).Hash.ToLower()
    if ($h -ne $FlutterSha256.ToLower()) { throw "Flutter SHA256 不匹配!`n  期望 $FlutterSha256`n  实际 $h" }
    Ok "SHA256 校验通过"
    Extract $z $Root   # zip 内含顶层 flutter/
    Ok "Flutter -> $flutter"
  }

  # JDK
  if (Test-Path -LiteralPath (Join-Path $jdk "bin\java.exe")) {
    Ok "JDK 已就位"
  } else {
    $z = Join-Path $dl "jdk17.zip"
    Fetch $JdkUrl $z
    $tmp = Join-Path $Root "_jdk_tmp"
    if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Recurse -Force }
    Extract $z $tmp
    $inner = Get-ChildItem -LiteralPath $tmp -Directory | Select-Object -First 1
    Move-Item -LiteralPath $inner.FullName -Destination $jdk
    Remove-Item -LiteralPath $tmp -Recurse -Force
    Ok "JDK -> $jdk"
  }

  # Android cmdline-tools
  if (Test-Path -LiteralPath (Join-Path $cmdLatest "bin\sdkmanager.bat")) {
    Ok "cmdline-tools 已就位"
  } else {
    $z = Join-Path $dl "cmdline-tools.zip"
    Fetch $CmdToolsUrl $z
    $tmp = Join-Path $Root "_cmd_tmp"
    if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Recurse -Force }
    Extract $z $tmp
    New-Item -ItemType Directory -Force -Path (Join-Path $sdk "cmdline-tools") | Out-Null
    Move-Item -LiteralPath (Join-Path $tmp "cmdline-tools") -Destination $cmdLatest
    Remove-Item -LiteralPath $tmp -Recurse -Force
    Ok "cmdline-tools -> $cmdLatest"
  }
}

# ---------------------------------------------------------------- env
function Stage-Env {
  $vars = [ordered]@{
    JAVA_HOME              = $jdk
    ANDROID_HOME           = $sdk
    ANDROID_SDK_ROOT       = $sdk
    ANDROID_USER_HOME      = (Join-Path $Root "android-home")
    PUB_CACHE              = (Join-Path $Root "pub-cache")
    GRADLE_USER_HOME       = (Join-Path $Root "gradle")
    FLUTTER_STORAGE_BASE_URL = $FlutterBase
    PUB_HOSTED_URL         = $PubHosted
  }
  foreach ($k in $vars.Keys) {
    [Environment]::SetEnvironmentVariable($k, $vars[$k], "User")
    Set-Item -Path "Env:\$k" -Value $vars[$k]
    Ok "env $k = $($vars[$k])"
  }
  New-Item -ItemType Directory -Force -Path $vars.ANDROID_USER_HOME, $vars.PUB_CACHE, $vars.GRADLE_USER_HOME | Out-Null

  $add = @(
    (Join-Path $flutter "bin"),
    (Join-Path $jdk "bin"),
    (Join-Path $sdk "platform-tools"),
    (Join-Path $cmdLatest "bin")
  )
  $userPath = [Environment]::GetEnvironmentVariable("Path", "User")
  if (-not $userPath) { $userPath = "" }
  $parts = $userPath -split ';' | Where-Object { $_ -ne "" }
  $changed = $false
  foreach ($p in $add) {
    if ($parts -notcontains $p) { $parts += $p; $changed = $true; Ok "PATH += $p" }
  }
  if ($changed) { [Environment]::SetEnvironmentVariable("Path", ($parts -join ';'), "User") }
  $env:Path = ($add -join ';') + ';' + $env:Path
  Ok "用户级环境变量已写入（新开终端生效）"
}

# ---------------------------------------------------------------- sdk
function Stage-Sdk {
  $env:JAVA_HOME = $jdk
  $env:ANDROID_HOME = $sdk
  $env:ANDROID_SDK_ROOT = $sdk
  $env:ANDROID_USER_HOME = Join-Path $Root "android-home"

  $androidExe = Join-Path $cmdLatest "bin\android.exe"
  $sdkmanager = Join-Path $cmdLatest "bin\sdkmanager.bat"
  $pkgs = @("platform-tools", $AndroidPlatform, $AndroidBuildTools, $AndroidNdk)

  Info "安装 $($pkgs -join ', ')"
  if (Test-Path -LiteralPath $androidExe) {
    # 直接调原生 exe：绕开 .bat 经 cmd.exe 时 ';' 被当作分隔符的问题。
    # 新版 sdkmanager 只是转发到 Android CLI 的废弃 shim，--licenses 也不再需要。
    & $androidExe --sdk=$sdk sdk install @pkgs 2>&1 | Select-Object -Last 15 | Out-String | Write-Host
  } elseif (Test-Path -LiteralPath $sdkmanager) {
    & $sdkmanager --sdk_root=$sdk @pkgs 2>&1 | Select-Object -Last 15 | Out-String | Write-Host
  } else {
    throw "找不到 android.exe / sdkmanager.bat，先跑 -Stage download"
  }

  # 必须校验真实产物：退出码为 0 也可能什么都没装（分号被拆开时就是如此）。
  $checks = @(
    "platform-tools\adb.exe",
    (($AndroidPlatform -replace '/', '\') + "\android.jar"),
    (($AndroidBuildTools -replace '/', '\') + "\aapt2.exe"),
    (($AndroidNdk -replace '/', '\') + "\ndk-build.cmd")
  )
  $missing = @($checks | Where-Object { -not (Test-Path -LiteralPath (Join-Path $sdk $_)) })
  if ($missing.Count) { throw "SDK 组件缺失: $($missing -join ', ')" }
  Ok "SDK 组件校验通过（adb / android.jar / aapt2 / ndk-build 均就位）"
  & (Join-Path $sdk "platform-tools\adb.exe") version | Select-Object -First 1 | Write-Host
}

# ---------------------------------------------------------------- doctor
function Stage-Doctor {
  $env:JAVA_HOME = $jdk
  $env:ANDROID_HOME = $sdk
  $env:ANDROID_SDK_ROOT = $sdk
  $env:ANDROID_USER_HOME = Join-Path $Root "android-home"
  $env:PUB_CACHE = Join-Path $Root "pub-cache"
  $env:GRADLE_USER_HOME = Join-Path $Root "gradle"
  $env:FLUTTER_STORAGE_BASE_URL = $FlutterBase
  $env:PUB_HOSTED_URL = $PubHosted
  $env:Path = (Join-Path $flutter "bin") + ';' + (Join-Path $jdk "bin") + ';' +
              (Join-Path $sdk "platform-tools") + ';' + $env:Path
  & (Join-Path $flutter "bin\flutter.bat") --version
  & (Join-Path $flutter "bin\flutter.bat") doctor -v
}

switch ($Stage) {
  "download" { Stage-Download }
  "env"      { Stage-Env }
  "sdk"      { Stage-Sdk }
  "doctor"   { Stage-Doctor }
  "all"      { Stage-Download; Stage-Env; Stage-Sdk; Stage-Doctor }
}
Ok "Stage '$Stage' 完成"
