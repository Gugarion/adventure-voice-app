#include "cjni.h"
#include <stdlib.h>

void cjni_anchor(void) {}

#ifdef __ANDROID__
#include <jni.h>

// The Swift door (Door.swift): takes an intent as JSON, returns the new state as JSON in memory to free.
extern char *adventure_bridge_send(const char *intent);

// com.adventurevoice.spike.Bridge.send(String): String
JNIEXPORT jstring JNICALL
Java_com_adventurevoice_spike_Bridge_send(JNIEnv *env, jclass clazz, jstring intent) {
    const char *in = (*env)->GetStringUTFChars(env, intent, NULL);
    char *out = adventure_bridge_send(in ? in : "");
    if (in) (*env)->ReleaseStringUTFChars(env, intent, in);
    jstring result = (*env)->NewStringUTF(env, out ? out : "{}");
    free(out);
    return result;
}
#endif
