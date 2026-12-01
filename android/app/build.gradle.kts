plugins { id("com.android.application"); id("org.jetbrains.kotlin.android") }
android {
    namespace = "studio.luma.breath"
    signingConfigs { getByName("debug") { storeFile = rootProject.file("debug.keystore") } }
    compileSdk = 36
    ndkVersion = "26.3.11579264"
    // buildNative compiles optimized SPIR-V. Disable AGP's parallel shader
    // compilation so it cannot replace those assets with unoptimized binaries.
    sourceSets { getByName("main") { shaders.setSrcDirs(emptyList<String>()) } }
    defaultConfig {
        applicationId = "studio.luma.breath"
        minSdk = 26
        targetSdk = 36
        versionCode = 4
        versionName = "0.2.0"
    }
    compileOptions { sourceCompatibility = JavaVersion.VERSION_17; targetCompatibility = JavaVersion.VERSION_17 }
    kotlinOptions { jvmTarget = "17" }
    buildTypes { release { isMinifyEnabled = false } }
}
val buildNative by tasks.registering(Exec::class) {
    workingDir(rootProject.projectDir)
    commandLine("python3", "scripts/build-native.py")
    inputs.dir("src/main/cpp")
    inputs.dir("src/main/shaders")
    inputs.file(rootProject.file("scripts/build-native.py"))
    outputs.dir("src/main/jniLibs")
    outputs.dir("src/main/assets/shaders")
}
tasks.named("preBuild").configure { dependsOn(buildNative) }
