import java.util.Properties

plugins {
    alias(libs.plugins.android.application)
    alias(libs.plugins.kotlin.android)
    alias(libs.plugins.kotlin.compose)
}

// Alma settings come from android/local.properties (git-ignored), never from source:
//   alma.publicId=...   alma.appKey=alma_app_...   alma.baseUrl=http://10.0.2.2:3011
// Without them the example talks to the mock server in examples/mock-server (emulator host 10.0.2.2).
val local = Properties().apply {
    rootProject.file("local.properties").takeIf { it.exists() }?.inputStream()?.use { load(it) }
}
fun setting(name: String, default: String) = local.getProperty(name)?.takeIf { it.isNotBlank() } ?: default
fun quoted(value: String) = "\"" + value.replace("\\", "\\\\").replace("\"", "\\\"") + "\""

android {
    namespace = "se.nomar.alma.example"
    compileSdk = 36

    defaultConfig {
        applicationId = "se.nomar.alma.example"
        minSdk = 24
        targetSdk = 36
        versionCode = 1
        versionName = "0.1.0"

        buildConfigField("String", "ALMA_PUBLIC_ID", quoted(setting("alma.publicId", "demo")))
        buildConfigField("String", "ALMA_APP_KEY", quoted(setting("alma.appKey", "alma_app_mockmockmockmockmockmockmockmock")))
        buildConfigField("String", "ALMA_BASE_URL", quoted(setting("alma.baseUrl", "http://10.0.2.2:3011")))
    }

    buildFeatures {
        compose = true
        buildConfig = true
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
}

kotlin {
    compilerOptions { jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17) }
}

dependencies {
    implementation(project(":alma"))
    implementation(platform(libs.androidx.compose.bom))
    implementation(libs.androidx.compose.runtime)
    implementation(libs.androidx.compose.ui)
    implementation(libs.androidx.compose.material3)
    implementation(libs.androidx.activity.compose)
}
