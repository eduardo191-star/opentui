/*
 * Disable bionic software heap pointer tagging (TBI) for the host process.
 *
 * Android 11+ tags every heap allocation in the top byte of the pointer
 * (0xB4 for scudo). JavaScriptCore NaN-boxes pointers by zeroing that byte, so
 * when the value reaches free() bionic's MaybeUntagAndCheckPointer sees a
 * truncated tag and aborts the process with:
 *
 *   Pointer tag for 0x... was truncated
 *
 * M_HEAP_TAGGING_LEVEL_NONE is the documented opt-out and turns the check off
 * for the whole process, which is exactly the scope we need: the FFI pointers
 * that cross into JavaScript are untagged by design.
 *
 * The constructor runs on dlopen(), before any call is made through the
 * library, so allocations that existed before are still freed correctly.
 */

#ifdef __BIONIC__

#include <malloc.h>

__attribute__((constructor)) static void opentui_disable_heap_tagging(void) {
  mallopt(M_BIONIC_SET_HEAP_TAGGING_LEVEL, M_HEAP_TAGGING_LEVEL_NONE);
}

#else

/* Keep the translation unit non-empty on other platforms. */
typedef int opentui_heap_tagging_unused;

#endif
