#include <jni.h>

#include <pdq/cpp/hashing/pdqhashing.h>

#include <cstdint>
#include <cstring>
#include <limits>
#include <vector>

extern "C" JNIEXPORT jboolean JNICALL
Java_com_stratocanvas_animekit_core_ml_PdqNative_hashRgba(
    JNIEnv* env,
    jobject,
    jbyteArray rgba_array,
    jint width,
    jint height,
    jlongArray hash_words,
    jintArray quality_array) {
  if (rgba_array == nullptr || hash_words == nullptr || quality_array == nullptr ||
      width < 5 || height < 5 || width > std::numeric_limits<jint>::max() / 4 ||
      env->GetArrayLength(hash_words) != 4 || env->GetArrayLength(quality_array) != 1) {
    return JNI_FALSE;
  }

  const size_t pixel_count = static_cast<size_t>(width) * static_cast<size_t>(height);
  if (pixel_count > std::numeric_limits<size_t>::max() / 4 ||
      static_cast<size_t>(env->GetArrayLength(rgba_array)) != pixel_count * 4) {
    return JNI_FALSE;
  }

  jbyte* rgba = env->GetByteArrayElements(rgba_array, nullptr);
  if (rgba == nullptr) {
    return JNI_FALSE;
  }

  std::vector<float> luma(pixel_count);
  std::vector<float> scratch(pixel_count);
  auto* pixels = reinterpret_cast<uint8_t*>(rgba);
  facebook::pdq::hashing::fillFloatLumaFromRGB(
      pixels,
      pixels + 1,
      pixels + 2,
      height,
      width,
      width * 4,
      4,
      luma.data());

  float buffer64x64[64][64];
  float buffer16x64[16][64];
  float buffer16x16[16][16];
  facebook::pdq::hashing::Hash256 hash;
  int quality = 0;
  facebook::pdq::hashing::pdqHash256FromFloatLuma(
      luma.data(),
      scratch.data(),
      height,
      width,
      buffer64x64,
      buffer16x64,
      buffer16x16,
      hash,
      quality);

  jlong words[4];
  std::memcpy(words, hash.w, sizeof(words));
  const jint quality_value = quality;
  env->SetLongArrayRegion(hash_words, 0, 4, words);
  env->SetIntArrayRegion(quality_array, 0, 1, &quality_value);
  env->ReleaseByteArrayElements(rgba_array, rgba, JNI_ABORT);
  return env->ExceptionCheck() ? JNI_FALSE : JNI_TRUE;
}
