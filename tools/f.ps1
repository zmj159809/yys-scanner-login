# 用法: pwsh -NoProfile -File tools/f.ps1 <flutter 参数...>
# 作用: 注入 D:\Android-dev 工具链环境后调用 flutter，避免依赖终端是否已刷新用户环境变量。
$Root = "D:\Android-dev"
$env:JAVA_HOME               = "$Root\jdk"
$env:ANDROID_HOME            = "$Root\android-sdk"
$env:ANDROID_SDK_ROOT        = "$Root\android-sdk"
$env:ANDROID_USER_HOME       = "$Root\android-home"
$env:PUB_CACHE               = "$Root\pub-cache"
$env:GRADLE_USER_HOME        = "$Root\gradle"
$env:FLUTTER_STORAGE_BASE_URL = "https://storage.flutter-io.cn"
$env:PUB_HOSTED_URL          = "https://pub.flutter-io.cn"
$env:Path = "$Root\flutter\bin;$Root\jdk\bin;$Root\android-sdk\platform-tools;$env:Path"
& "$Root\flutter\bin\flutter.bat" @args
exit $LASTEXITCODE
