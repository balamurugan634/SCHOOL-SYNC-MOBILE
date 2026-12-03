# Flutter's own rules are added by the Flutter Gradle plugin. Keep the app-specific bits below.

# flutter_local_notifications serialises scheduled notifications with Gson (generic types need their signatures).
-keep class com.dexterous.** { *; }
-keepattributes Signature
-keepattributes *Annotation*
-keep class * extends com.google.gson.reflect.TypeToken
-keep class com.google.gson.reflect.TypeToken { *; }

# Firebase / Play services ship consumer rules; these only silence optional-dependency warnings.
-dontwarn com.google.firebase.**
-dontwarn com.google.android.gms.**

# local_auth / androidx.biometric
-keep class androidx.biometric.** { *; }

# Keep line numbers for symbolicated crash reports (map file is produced by R8; archive it with the Dart symbols).
-keepattributes SourceFile,LineNumberTable
-renamesourcefileattribute SourceFile

# Kotlin
-dontwarn kotlin.**
-dontwarn kotlinx.**

# geolocator (live bus, driver mode): the location foreground service is started by name from the manifest and talks to
# Google Play services' fused location client; keep it and silence optional-dependency warnings.
-keep class com.baseflow.geolocator.** { *; }
-dontwarn com.baseflow.geolocator.**
# flutter_map / latlong2 / http are plain Dart and need no rules.

# Release-only blank screen fix: some Flutter plugins (shared_preferences_android, path_provider_android ...) are called
# through JNI, which finds Kotlin/Java methods by NAME. R8 removes or renames them as "unused", so the app died at start-up
# with `NoSuchMethodError ... SharedPreferencesApiRegistrar.getAll`. Keep the plugin classes and the JNI helper intact.
-keep class io.flutter.plugins.** { *; }
-keep class com.github.dart_lang.jni.** { *; }
-keep class dev.flutter.pigeon.** { *; }

# The JNI-based plugins look methods up by their ORIGINAL signature, including Kotlin types such as
# `kotlin.coroutines.Continuation` (suspend functions). R8 renamed it (`Lvf;`), so the lookup failed:
# `NoSuchMethodError ... getAll(String, List, Continuation)`. Keep these names unobfuscated.
-keepnames class kotlin.coroutines.Continuation
-keepnames class kotlin.Unit
-keepnames class kotlin.Result
-keepnames class kotlin.Pair

# Broader fix: JNI-based plugins find many Kotlin runtime classes by their original names (CoroutineSingletons,
# Continuation, Unit, Result ...). Keep the Kotlin stdlib and coroutines names and members; costs ~1-2 MB.
-keep class kotlin.** { *; }
-keep class kotlinx.coroutines.** { *; }
-dontwarn kotlin.**
-dontwarn kotlinx.coroutines.**
