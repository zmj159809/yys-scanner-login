# Keep Flutter engine and plugin JNI entry points; plugins supply their own consumer rules.
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.embedding.** { *; }
-keep class dev.yyslogin.yys_scanner_login.** { *; }

# FlutterPlayStoreSplitApplication references Play Core deferred components when unused.
-dontwarn com.google.android.play.core.**
