/* Только работа с типами JVM. Ни один указатель Java не переживает вызов, а память картинки — mur_unlock. */
#include <android/bitmap.h>
#include <jni.h>

jint mur_size(JNIEnv *env, jbyteArray data) {
    return (*env)->GetArrayLength(env, data);
}

int mur_copy_path(JNIEnv *env, jbyteArray path, jbyte *buf, jint capacity) {
    jsize n = (*env)->GetArrayLength(env, path);
    if (n <= 0 || n > capacity) return 0;
    (*env)->GetByteArrayRegion(env, path, 0, n, buf);
    return (*env)->ExceptionCheck(env) ? -1 : n;
}

jstring mur_text(JNIEnv *env, const jchar *text, jint n) {
    return (*env)->NewString(env, text, n);
}

void mur_pixels(JNIEnv *env, jintArray dst, const jint *pixels, jint n) {
    (*env)->SetIntArrayRegion(env, dst, 0, n, pixels);
}

/* Точки картинки ARGB_8888 такого размера и сколько их от ряда до ряда. NULL — картинка другая или память занята. */
uint32_t *mur_lock(JNIEnv *env, jobject image, uint32_t wide, uint32_t tall, uint32_t *pitch) {
    AndroidBitmapInfo info;
    void *dots;
    if (AndroidBitmap_getInfo(env, image, &info) != ANDROID_BITMAP_RESULT_SUCCESS
            || info.format != ANDROID_BITMAP_FORMAT_RGBA_8888
            || info.width != wide || info.height != tall
            || AndroidBitmap_lockPixels(env, image, &dots) != ANDROID_BITMAP_RESULT_SUCCESS)
        return NULL;
    *pitch = info.stride / 4;
    return dots;
}

void mur_unlock(JNIEnv *env, jobject image) {
    AndroidBitmap_unlockPixels(env, image);
}

void mur_samples(JNIEnv *env, jshortArray dst, const jshort *samples, jint n) {
    (*env)->SetShortArrayRegion(env, dst, 0, n, samples);
}
