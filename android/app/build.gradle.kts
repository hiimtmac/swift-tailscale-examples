plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.plugin.compose")
}

val generated = rootProject.layout.projectDirectory.dir(".build/generated")

android {
    namespace = "com.example.tailnet"
    compileSdk = 36
    defaultConfig {
        applicationId = "com.example.tailnet"
        minSdk = 28
        targetSdk = 36
        versionCode = 1
        versionName = "0.1"
        ndk { abiFilters += "arm64-v8a" }
        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
    }
    buildFeatures { compose = true }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    sourceSets {
        getByName("main") {
            java.directories.add(generated.dir("java").asFile.path)
            jniLibs.directories.add(generated.dir("jniLibs").asFile.path)
        }
    }
    buildTypes {
        getByName("release") {
            // SwiftKitCore 0.7.0 annotations reference jdk.jfr metadata absent on Android.
            // Keep release packaging usable until upstream removes it; do not suppress R8 errors.
            isMinifyEnabled = false
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
        }
    }
    packaging { jniLibs.keepDebugSymbols += "**/*.so" }
}

kotlin { compilerOptions { jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17) } }

// Run build.py first. Gradle does not launch hidden, potentially parallel Swift builds.
tasks.register("checkNativeInputs") {
    doLast {
        check(generated.file("java/com/example/tailnet/swift/TailnetDemoJNI.java").asFile.isFile) {
            "Run python3 build.py native before building the Android app."
        }
        check(generated.file("jniLibs/arm64-v8a/libTailnetDemoJNI.so").asFile.isFile) {
            "The Android JNI library is missing; run python3 build.py native."
        }
        check(rootProject.file(".build/swiftkit/swiftkit-core.jar").isFile) {
            "The pinned SwiftKitCore JAR is missing; run python3 build.py native."
        }
    }
}
tasks.named("preBuild") { dependsOn("checkNativeInputs") }

dependencies {
    implementation(files(rootProject.file(".build/swiftkit/swiftkit-core.jar")))
    implementation(platform("androidx.compose:compose-bom:2024.09.03"))
    implementation("androidx.compose.material3:material3")
    implementation("androidx.activity:activity-compose:1.9.2")
    implementation("androidx.lifecycle:lifecycle-runtime-ktx:2.8.6")
    implementation("androidx.lifecycle:lifecycle-runtime-compose:2.8.6")
    implementation("androidx.lifecycle:lifecycle-viewmodel-compose:2.8.6")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.10.2")
    implementation("com.squareup.okhttp3:okhttp:4.12.0")
    testImplementation("junit:junit:4.13.2")
    androidTestImplementation("androidx.test.ext:junit:1.2.1")
    androidTestImplementation("androidx.test:runner:1.6.2")
}
