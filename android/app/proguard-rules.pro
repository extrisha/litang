# Flutter engine
-keep class io.flutter.** { *; }
-dontwarn io.flutter.embedding.**

# Flutter plugins that use reflection / method channels
-keep class com.it_nomads.fluttersecurestorage.** { *; }
-keep class com.baseflow.geolocator.** { *; }
-keep class dev.steenbakker.mobile_scanner.** { *; }
-keep class com.pichillilorenzo.flutter_inappwebview_android.** { *; }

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
