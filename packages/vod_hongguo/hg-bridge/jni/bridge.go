package main

/*
#include <stdlib.h>
*/
import "C"

import (
	"encoding/json"
	"unsafe"

	"douyin/server"
)

// C ABI for the SwipeWorld Dart FFI launcher, mirroring the stage-1
// rust-core contract: start returns a malloc'd JSON string
// {"port":N,"token":"..."} (plus "error" on failure) that the caller
// releases with hongguo_core_free_string. Adapted from the upstream JNI
// bridge (HgBridge.nativeStart/nativeStop) in the upstream Android app.

//export hongguo_core_start
func hongguo_core_start(filesDir, cacheDir *C.char) *C.char {
	port, token, err := server.Start(C.GoString(filesDir), C.GoString(cacheDir))
	resp := map[string]any{"port": port, "token": token}
	if err != nil {
		resp["error"] = err.Error()
	}
	b, _ := json.Marshal(resp)
	return C.CString(string(b))
}

//export hongguo_core_stop
func hongguo_core_stop() {
	server.Stop()
}

//export hongguo_core_free_string
func hongguo_core_free_string(s *C.char) {
	C.free(unsafe.Pointer(s))
}

func main() {}
