# WorkManager uses Room, which creates this implementation through reflection.
-keep class androidx.work.impl.WorkDatabase_Impl { public <init>(); }
