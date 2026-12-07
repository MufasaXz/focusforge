# Flutter and Android plugins also contribute their own consumer rules.
# Preserve metadata used by SDKs without keeping the entire application.
-keepattributes Signature,*Annotation*,InnerClasses,EnclosingMethod
-renamesourcefileattribute SourceFile
-dontwarn com.google.firebase.appcheck.safetynet.**
-dontwarn com.google.android.gms.safetynet.**
