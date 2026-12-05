# ONNX Runtime (flutter_onnxruntime): its Java API reaches native classes by name.
-keep class ai.onnxruntime.** { *; }

# Flutter's embedding looks classes up by name when a plugin registers.
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.embedding.** { *; }
-keepclassmembers class * { @androidx.annotation.Keep *; }
# Annotations and signatures: plugins reflect on these (e.g. type parameters of callbacks).
# Flutter's deferred-components code names Play Core, which this app does not ship: nothing calls it at run time.
-dontwarn com.google.android.play.core.**
-keepattributes *Annotation*,Signature,InnerClasses,EnclosingMethod
