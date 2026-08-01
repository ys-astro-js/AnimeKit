// The PDQ reference implementation is distributed under the BSD license in
// ThirdParty/PDQ/pdq/cpp/LICENSE.

#ifndef AnimeAlbum_PDQBridge_h
#define AnimeAlbum_PDQBridge_h

#include <stdbool.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

bool AAPDQHashRGBA(
    const uint8_t *rgba,
    int32_t width,
    int32_t height,
    int32_t bytesPerRow,
    uint64_t *hashWords,
    int32_t *quality);

#ifdef __cplusplus
}
#endif

#endif
