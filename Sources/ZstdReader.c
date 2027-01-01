#include "ZstdReader.h"
#include "../Vendor/zstd/zstddeclib.c"

// DSH appends complete Zstandard frames with per-frame checksums. Inspect
// boundaries first, then decode newest first so old history can't exhaust
// memory. Frames are always returned in the original chronological order.
size_t orbit_zstd_decode(const uint8_t *src, size_t size, uint8_t *dst, size_t capacity, int mode) {
    if (!src || !dst || size<4 || !capacity || capacity>2*1024*1024 || size>1024*1024) return 0;
    const unsigned char magic[]={0x28,0xb5,0x2f,0xfd};
    size_t cursor=0;
    if (mode==ORBIT_ZSTD_TAIL) {
        while (cursor+4<=size && memcmp(src+cursor,magic,4)!=0) ++cursor;
    }
    // Retain only the newest 2048 complete frame boundaries on cold reads.
    size_t starts[2048],frames=0;
    while (cursor<size) {
        if (size-cursor<4 || memcmp(src+cursor,magic,4)!=0) return 0;
        const size_t bytes=ZSTD_findFrameCompressedSize(src+cursor,size-cursor);
        if (!bytes || ZSTD_isError(bytes) || bytes>size-cursor) return 0;
        starts[frames++%2048]=cursor;
        cursor+=bytes;
        if (mode==ORBIT_ZSTD_HEADER) break;
    }
    if (!frames || (mode==ORBIT_ZSTD_BATCH && frames>2048)) return 0;
    ZSTD_DCtx *ctx=ZSTD_createDCtx();
    if (!ctx) return 0;
    size_t head=capacity, result=0;
    for (size_t i=0;i<frames && i<2048;++i) {
        const size_t from=starts[(frames-1-i)%2048];
        const size_t length=cursor-from;
        const size_t n=ZSTD_decompressDCtx(ctx,dst,head,src+from,length);
        if (ZSTD_isError(n)) {
            if (mode==ORBIT_ZSTD_TAIL && i>0 && ZSTD_getErrorCode(n)==ZSTD_error_dstSize_tooSmall) break;
            goto cleanup;
        }
        if (!n || n>head) goto cleanup;
        head-=n;
        memmove(dst+head,dst,n);
        cursor=from;
        if (!head && mode==ORBIT_ZSTD_TAIL) break;
    }
    result=capacity-head;
    memmove(dst,dst+head,result);
cleanup:
    ZSTD_freeDCtx(ctx);
    return result;
}
