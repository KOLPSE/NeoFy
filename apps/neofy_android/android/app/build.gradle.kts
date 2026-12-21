import java.util.Properties

plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    id("dev.flutter.flutter-gradle-plugin")
}

// Firma de las versiones: una clave unica, fuera del repositorio. Sin ella (p. ej.
// en un clon limpio) se firma con la clave de depuracion y NO sirve para actualizar.
// Ruta por NEOFY_ANDROID_KEY_PROPERTIES o android/key.properties.
val claves = Properties().apply {
    val ruta = System.getenv("NEOFY_ANDROID_KEY_PROPERTIES")
        ?: rootProject.file("key.properties").path
    val f = file(ruta)
    if (f.exists()) f.inputStream().use { load(it) }
}

android {
    namespace = "app.neofy.android"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    kotlinOptions { jvmTarget = "17" }

    defaultConfig {
        applicationId = "app.neofy.android"
        minSdk = 26
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (claves.containsKey("storeFile")) {
            create("neofy") {
                storeFile = file(claves.getProperty("storeFile"))
                storePassword = claves.getProperty("storePassword")
                keyAlias = claves.getProperty("keyAlias")
                keyPassword = claves.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.findByName("neofy") ?: signingConfigs.getByName("debug")
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
        }
    }
}

flutter { source = "../.." }
