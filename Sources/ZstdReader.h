#ifndef ORBIT_ZSTD_READER_H
#define ORBIT_ZSTD_READER_H
#include <stdint.h>
#include <stddef.h>
// A complete append batch, the first frame (header), or a bounded tail
// starting at a possibly partial frame. Zero means no trustworthy output.
enum { ORBIT_ZSTD_BATCH=0, ORBIT_ZSTD_HEADER=1, ORBIT_ZSTD_TAIL=2 };
size_t orbit_zstd_decode(const uint8_t *src, size_t size, uint8_t *dst, size_t capacity, int mode);
#endif
