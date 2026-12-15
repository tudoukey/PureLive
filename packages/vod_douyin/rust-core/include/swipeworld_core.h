#ifndef SWIPEWORLD_CORE_H
#define SWIPEWORLD_CORE_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/**
 * Starts the embedded Rust HTTP API & media proxy server (and optional Hongguo bridge).
 * Returns a heap-allocated JSON string: {"port":..., "token":"...", "hgReady":true/false, "error":"..."}
 * Caller must free the returned string with swipeworld_core_free_string().
 */
char* swipeworld_core_start(const char* files_dir, const char* cache_dir, int32_t hg_port, const char* hg_token);

/**
 * Stops the embedded Rust server and releases all active proxy routes.
 */
void swipeworld_core_stop(void);

/**
 * Frees a string returned by swipeworld_core_start().
 */
void swipeworld_core_free_string(char* ptr);

#ifdef __cplusplus
}
#endif

#endif
