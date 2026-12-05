# WorkManager uses Room, which creates this implementation through reflection.
-keep class androidx.work.impl.WorkDatabase_Impl { public <init>(); }

# MlKitInitProvider discovers these three registrars by name in manifest metadata.
# R8 must retain their public no-argument constructors for reflection.
-keep class com.google.mlkit.common.internal.CommonComponentRegistrar { public <init>(); }
-keep class com.google.mlkit.vision.common.internal.VisionCommonRegistrar { public <init>(); }
-keep class com.google.mlkit.vision.pose.internal.PoseRegistrar { public <init>(); }
