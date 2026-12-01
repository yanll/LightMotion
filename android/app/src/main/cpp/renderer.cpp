#include <jni.h>
#include <android/native_window_jni.h>
#include <android/asset_manager_jni.h>
#include "VulkanRenderer.h"

static void raise(JNIEnv* env,const std::exception& e){env->ThrowNew(env->FindClass("java/lang/RuntimeException"),e.what());}
extern "C" JNIEXPORT jlong JNICALL Java_studio_luma_breath_rendering_VulkanBridge_nativeCreate(JNIEnv* env,jobject,jobject surface,jobject assets) {
    auto* r=new VulkanRenderer;
    try {r->init(ANativeWindow_fromSurface(env,surface),AAssetManager_fromJava(env,assets));return reinterpret_cast<jlong>(r);}
    catch(const std::exception& e){delete r;raise(env,e);return 0;}
}
extern "C" JNIEXPORT jboolean JNICALL Java_studio_luma_breath_rendering_VulkanBridge_nativeDraw(JNIEnv* env,jobject,jlong h,jfloat t,jfloat intensity,jint effectIndex) {
    try{return reinterpret_cast<VulkanRenderer*>(h)->draw(t,intensity,static_cast<size_t>(effectIndex));}catch(const std::exception& e){raise(env,e);return false;}
}
extern "C" JNIEXPORT void JNICALL Java_studio_luma_breath_rendering_VulkanBridge_nativeResize(JNIEnv* env,jobject,jlong h) {
    try{reinterpret_cast<VulkanRenderer*>(h)->resize();}catch(const std::exception& e){raise(env,e);}
}
extern "C" JNIEXPORT void JNICALL Java_studio_luma_breath_rendering_VulkanBridge_nativeDestroy(JNIEnv*,jobject,jlong h){delete reinterpret_cast<VulkanRenderer*>(h);}
