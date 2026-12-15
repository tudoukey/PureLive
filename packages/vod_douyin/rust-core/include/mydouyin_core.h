#ifndef MYDOUYIN_CORE_H
#define MYDOUYIN_CORE_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/**
 * Starts the embedded Rust HTTP API & media proxy server (and optional Hongguo bridge).
 * Returns a heap-allocated JSON string: {"port":..., "token":"...", "hgReady":true/false, "error":"..."}
 * Caller must free the returned string with mydouyin_core_free_string().
 */
char* mydouyin_core_start(const char* files_dir, const char* cache_dir, int32_t hg_port, const char* hg_token);

/**
 * Stops the embedded Rust server and releases all active proxy routes.
 */
void mydouyin_core_stop(void);

/**
 * Frees a string returned by mydouyin_core_start().
 */
void mydouyin_core_free_string(char* ptr);

#ifdef __cplusplus
}
#endif

#endif
