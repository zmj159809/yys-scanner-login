SHELL := pwsh.exe
.SHELLFLAGS := -NoProfile -Command

FLUTTER := pwsh -NoProfile -File tools/f.ps1
ADB     := D:\Android-dev\android-sdk\platform-tools\adb.exe
DEVICE  ?= 127.0.0.1:7555
APP_ID  := dev.yyslogin.yys_scanner_login
APP_NAME := yys-scanner-login
APK_DIR := build\app\outputs\flutter-apk
REL_DIR := build\app\outputs\release

.DEFAULT_GOAL := help

.PHONY: help pub-get analyze test check build-debug build-release release install-emu install-phone clean

help: ## 显示可用构建命令
	@[Console]::OutputEncoding = [System.Text.Encoding]::UTF8; Write-Output "Available targets:"; Select-String -Path Makefile -Pattern '^[a-zA-Z0-9_-]+:.*?## ' | ForEach-Object { $$parts = $$_.Line -split ':.*?## '; Write-Output ("  {0,-16} {1}" -f $$parts[0], $$parts[1]) }

pub-get: ## 安装或更新 Flutter 依赖
	$(FLUTTER) pub get

analyze: ## 运行静态代码检查
	$(FLUTTER) analyze --no-pub

test: ## 运行全量单元测试
	$(FLUTTER) test --no-pub

check: analyze test ## 运行静态检查 + 全量单元测试

build-debug: ## 构建 Debug APK
	$(FLUTTER) build apk --debug

build-release: ## 构建按 ABI 拆分的 Release APK 并输出带版本号文件与 SHA256SUMS.txt
	$(FLUTTER) build apk --release --split-per-abi
	@$$ver = ((Select-String -Path pubspec.yaml -Pattern '^version:\s*([^+\s]+)').Matches[0].Groups[1].Value); New-Item -ItemType Directory -Force -Path "$(REL_DIR)" | Out-Null; Remove-Item -Force -ErrorAction SilentlyContinue "$(REL_DIR)\$(APP_NAME)-v*.apk", "$(REL_DIR)\$(APP_NAME)-v*-SHA256SUMS.txt"; $$lines = @(); foreach ($$abi in @('arm64-v8a','armeabi-v7a','x86_64')) { $$src = "$(APK_DIR)\app-$$abi-release.apk"; if (Test-Path $$src) { $$dstName = "$(APP_NAME)-v$$ver-$$abi.apk"; $$dstPath = "$(REL_DIR)\$$dstName"; Copy-Item -Force $$src $$dstPath; $$hash = (Get-FileHash $$dstPath -Algorithm SHA256).Hash.ToLowerInvariant(); $$lines += "$$hash  $$dstName" } }; [System.IO.File]::WriteAllText("$(REL_DIR)\$(APP_NAME)-v$$ver-SHA256SUMS.txt", ($$lines -join "`n") + "`n", [System.Text.UTF8Encoding]::new($$false))

release: check build-release ## 检查通过后构建带版本号的 Release APK 并输出 SHA256
	@[Console]::OutputEncoding = [System.Text.Encoding]::UTF8; Write-Output "Release artifacts ($(REL_DIR)):"; Get-ChildItem "$(REL_DIR)\$(APP_NAME)-v*.apk" | ForEach-Object { $$mb = [math]::Round($$_.Length / 1MB, 2); $$sha = (Get-FileHash $$_.FullName -Algorithm SHA256).Hash; Write-Output ("{0,-42} {1,6} MB  SHA256: {2}" -f $$_.Name, $$mb, $$sha) }

install-emu: ## 安装 x86_64 Release APK 到模拟器并启动（可用 DEVICE= 覆盖目标）
	"$(ADB)" -s $(DEVICE) install -r "$(APK_DIR)\app-x86_64-release.apk"
	"$(ADB)" -s $(DEVICE) shell am force-stop $(APP_ID)
	"$(ADB)" -s $(DEVICE) shell am start -n $(APP_ID)/.MainActivity

install-phone: ## 安装 arm64-v8a Release APK 到真机（单设备或指定 DEVICE=）
	@if ("$(DEVICE)" -eq "127.0.0.1:7555") { "$(ADB)" install -r "$(APK_DIR)\app-arm64-v8a-release.apk" } else { "$(ADB)" -s $(DEVICE) install -r "$(APK_DIR)\app-arm64-v8a-release.apk" }

clean: ## 清理构建缓存
	$(FLUTTER) clean
