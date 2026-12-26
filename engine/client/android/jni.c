/* Только работа с типами JVM. Ни один указатель Java не переживает вызов. */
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

void mur_samples(JNIEnv *env, jshortArray dst, const jshort *samples, jint n) {
    (*env)->SetShortArrayRegion(env, dst, 0, n, samples);
}
