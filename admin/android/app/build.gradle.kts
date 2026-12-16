plugins {
    id("com.android.application")
    id("kotlin-android")
    // O plugin do Flutter DEVE vir depois dos plugins Android/Kotlin!
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.example.milkdim_admin" // Altere para seu package, se desejar
    compileSdk = flutter.compileSdkVersion
    ndkVersion = "27.0.12077973"

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_11
        targetCompatibility = JavaVersion.VERSION_11
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_11.toString()
    }

    defaultConfig {
        applicationId = "com.example.milkdim_admin"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        multiDexEnabled = true // Caso use muitos pacotes/dlls
    }

    // -Pmilkdim.abi=arm64-v8a deixa no APK só as bibliotecas desse celular: o
    // arquivo da atualização cai para perto de um terço (scripts/publicar.ps1).
    (project.findProperty("milkdim.abi") as String?)?.let { abi ->
        packaging {
            jniLibs {
                listOf("arm64-v8a", "armeabi-v7a", "x86", "x86_64")
                    .filter { it != abi }
                    .forEach { excludes += "lib/$it/**" }
            }
        }
    }

    buildTypes {
        release {
            // Para produção: defina sua signingConfig para release!
            signingConfig = signingConfigs.getByName("debug") // Troque para release ao publicar!
            // Ativar minify só se souber lidar com Proguard/R8:
            // isMinifyEnabled = true
            // proguardFiles(getDefaultProguardFile("proguard-android.txt"), "proguard-rules.pro")
        }
    }
}

flutter {
    source = "../.."
}
