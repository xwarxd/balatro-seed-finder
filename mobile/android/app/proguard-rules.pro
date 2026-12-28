# The search engine talks to Dart through a JavaScript interface (webview_flutter's channel).
-keepclassmembers class * {
    @android.webkit.JavascriptInterface <methods>;
}
-keepattributes JavascriptInterface
