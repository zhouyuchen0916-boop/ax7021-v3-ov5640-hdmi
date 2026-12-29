#ifndef TINY_FACE_PREPROCESS_H
#define TINY_FACE_PREPROCESS_H
#include <stdint.h>
/* Bit-exact with the legacy BGR888 -> per-pixel BT.601 -> rounded 8x6 mean.
 * Scan each source row contiguously; keep divisions out of the pixel loop. */
static inline uint32_t tiny_face_luma(const uint8_t *p) {
    return (29U*p[0]+150U*p[1]+77U*p[2]+128U)>>8;
}
static inline void tiny_face_preprocess_720p(const uint8_t *frame,
    uint32_t stride, uint8_t *output) {
    uint32_t y, x, row;
    for (y=0; y<120U; ++y) {
        uint32_t sums[160]={0};
        for (row=0; row<6U; ++row) {
            const uint8_t *p=frame+(y*6U+row)*stride;
            for (x=0; x<160U; ++x, p+=24) {
                sums[x] += tiny_face_luma(p)+tiny_face_luma(p+3)+
                    tiny_face_luma(p+6)+tiny_face_luma(p+9)+
                    tiny_face_luma(p+12)+tiny_face_luma(p+15)+
                    tiny_face_luma(p+18)+tiny_face_luma(p+21);
            }
        }
        for (x=0; x<160U; ++x) output[y*160U+x]=(uint8_t)((sums[x]+24U)/48U);
    }
}
#endif
