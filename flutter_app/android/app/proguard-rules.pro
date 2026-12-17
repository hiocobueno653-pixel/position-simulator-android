-keep class com.amap.** { *; }
-keep class com.autonavi.** { *; }
-keep class com.loc.** { *; }
-keepattributes Signature,*Annotation*,InnerClasses,EnclosingMethod
# Optional modules referenced by AMap's bundled location library. This app only
# initializes maps/search and uses Android LocationManager for real fixes.
-dontwarn com.amap.ams.gnss.GnssSoftLocator
-dontwarn net.jafama.FastMath
