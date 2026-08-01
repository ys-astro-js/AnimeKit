#include "PDQBridge.h"

#include <pdq/cpp/hashing/pdqhashing.h>

#include <cstring>
#include <limits>
#include <vector>

// Compile the pinned Meta reference implementation as one translation unit.
#include "../../ThirdParty/PDQ/pdq/cpp/downscaling/downscaling.cpp"
#include "../../ThirdParty/PDQ/pdq/cpp/hashing/torben.cpp"
#include "../../ThirdParty/PDQ/pdq/cpp/hashing/pdqhashing.cpp"

bool AAPDQHashRGBA(
    const uint8_t *rgba,
    int32_t width,
    int32_t height,
    int32_t bytesPerRow,
    uint64_t *hashWords,
    int32_t *quality) {
  if (rgba == nullptr || hashWords == nullptr || quality == nullptr ||
      width < 5 || height < 5 ||
      width > std::numeric_limits<int32_t>::max() / 4 ||
      bytesPerRow < width * 4) {
    return false;
  }

  const size_t pixelCount = static_cast<size_t>(width) * height;
  if (pixelCount > std::numeric_limits<size_t>::max() / sizeof(float)) {
    return false;
  }

  std::vector<float> luma(pixelCount);
  std::vector<float> scratch(pixelCount);
  facebook::pdq::hashing::fillFloatLumaFromRGB(
      const_cast<uint8_t *>(rgba),
      const_cast<uint8_t *>(rgba + 1),
      const_cast<uint8_t *>(rgba + 2),
      height,
      width,
      bytesPerRow,
      4,
      luma.data());

  float buffer64x64[64][64];
  float buffer16x64[16][64];
  float buffer16x16[16][16];
  facebook::pdq::hashing::Hash256 hash;
  int computedQuality = 0;
  facebook::pdq::hashing::pdqHash256FromFloatLuma(
      luma.data(),
      scratch.data(),
      height,
      width,
      buffer64x64,
      buffer16x64,
      buffer16x16,
      hash,
      computedQuality);

  std::memcpy(hashWords, hash.w, sizeof(hash.w));
  *quality = static_cast<int32_t>(computedQuality);
  return true;
}
