# Flutter engine
-keep class io.flutter.** { *; }
-dontwarn io.flutter.embedding.**

# Flutter plugins that use reflection / method channels
-keep class com.it_nomads.fluttersecurestorage.** { *; }
-keep class com.baseflow.geolocator.** { *; }
-keep class dev.steenbakker.mobile_scanner.** { *; }
-keep class com.pichillilorenzo.flutter_inappwebview_android.** { *; }
-keep class com.aaassseee.screen_brightness_android.** { *; }

# flutter_local_notifications & Gson (定时提醒持久化与重启恢复依赖 Gson 反射)
-keepattributes Signature
-keepattributes *Annotation*
-keep class com.dexterous.flutterlocalnotifications.** { *; }
-keep,allowobfuscation,allowshrinking class com.google.gson.reflect.TypeToken
-keep,allowobfuscation,allowshrinking class * extends com.google.gson.reflect.TypeToken
-keepclassmembers,allowobfuscation class * {
    @com.google.gson.annotations.SerializedName <fields>;
}

# ML Kit / barcode scanner JNI & reflection entrypoints
# (GMS / ML Kit / Firebase AARs already bundle their own consumer-rules.pro)
-keep class com.google.android.libraries.barhopper.** { *; }
-keep class com.google.android.odml.image.** { *; }
-keep class com.google.mlkit.vision.barcode.** { *; }
-keep class com.google.mlkit.common.internal.** { *; }

# App Widgets (Android 桌面小组件与适配器，防止 R8 混淆或剔除反射构造)
-keep class com.example.project_usst.TodayScheduleWidgetProvider { *; }
-keep class com.example.project_usst.TodayCompactWidgetProvider { *; }
-keep class com.example.project_usst.TodayScheduleWidgetService { *; }
-keep class com.example.project_usst.TodayScheduleRemoteViewsFactory { *; }
-keep class es.antonborri.home_widget.** { *; }

# PDFBox-Android (仅保留反射实例化所需的加密处理器构造器，其余交由 R8 按 PdfTrimHandler 调用链裁剪)
-keep class * extends com.tom_roush.pdfbox.pdmodel.encryption.SecurityHandler {
    public <init>(...);
}
-keep class * extends com.tom_roush.pdfbox.pdmodel.encryption.ProtectionPolicy {
    public <init>(...);
}
-dontwarn com.tom_roush.pdfbox.**
-dontwarn com.tom_roush.fontbox.**
-dontwarn org.bouncycastle.**
