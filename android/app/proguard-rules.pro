# SITEBAHI — ProGuard/R8 rules
#
# The Dart side is compiled to native ARM code and is not touched by R8. What
# R8 does see is the thin Java/Kotlin layer: the Flutter embedder and the
# plugins. Each rule below exists because something in that layer is reached
# reflectively or from native code, where R8 cannot see the reference.

# ---- Flutter embedder -----------------------------------------------------
-keep class io.flutter.** { *; }
-keep class io.flutter.plugins.** { *; }
-dontwarn io.flutter.embedding.**

# ---- sqflite / sqlite3 ----------------------------------------------------
# Loaded through JNI, so the class names must survive.
-keep class com.tekartik.sqflite.** { *; }
-keep class io.requery.android.database.** { *; }

# ---- image_picker / file_selector ----------------------------------------
# Both hand Activity results back through generated registrars.
-keep class io.flutter.plugins.imagepicker.** { *; }
-keep class dev.flutter.packages.file_selector_android.** { *; }
-keep class androidx.lifecycle.DefaultLifecycleObserver

# ---- share_plus -----------------------------------------------------------
# Uses a FileProvider declared in the plugin's manifest.
-keep class androidx.core.content.FileProvider { *; }
-keep class dev.fluttercommunity.plus.share.** { *; }

# ---- Play Core (referenced by the embedder's deferred-components code
#      even when the app uses no deferred components) ----------------------
-dontwarn com.google.android.play.core.**

# Keep annotations that the above depend on.
-keepattributes *Annotation*, Signature, InnerClasses, EnclosingMethod

# Line numbers make a crash report from a sideloaded build readable. The
# source file name itself is hidden.
-keepattributes SourceFile,LineNumberTable
-renamesourcefileattribute SourceFile
