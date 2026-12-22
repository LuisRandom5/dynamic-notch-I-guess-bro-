plugins {
    id("com.android.application") version "8.13.1" apply false
    id("org.jetbrains.kotlin.android") version "2.0.21" apply false
}

// Fuera de Documentos: iCloud duplica archivos a media compilación ("AlertEngine 2.dex") y la rompe
allprojects {
    layout.buildDirectory.set(File(System.getProperty("user.home"), "Library/Caches/CasaTV/build/${project.name}"))
}
