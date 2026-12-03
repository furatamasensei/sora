# Flutter's embedding looks classes up by name when a plugin registers.
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.embedding.** { *; }
-keepclassmembers class * { @androidx.annotation.Keep *; }
# Annotations and signatures: plugins reflect on these (e.g. type parameters of callbacks).
-keepattributes *Annotation*,Signature,InnerClasses,EnclosingMethod
