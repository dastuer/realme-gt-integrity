/* 5.4 compat: seccomp BMV2 cache not available (5.9+), stub as no-op */
#ifndef __KSU_SECCOMP_CACHE_STUB_H
#define __KSU_SECCOMP_CACHE_STUB_H
struct seccomp_filter;
static inline void ksu_seccomp_allow_cache(struct seccomp_filter *filter, int nr) {}
static inline void ksu_seccomp_clear_cache(struct seccomp_filter *filter, int nr) {}
#endif
