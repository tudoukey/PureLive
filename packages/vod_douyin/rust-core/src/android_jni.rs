#[cfg(target_os = "android")]
mod android {
    use jni::objects::{JClass, JString};
    use jni::sys::{jint, jstring};
    use jni::JNIEnv;
    use serde_json::json;

    use crate::server;

    #[no_mangle]
    pub extern "system" fn Java_com_tudoukey_swipeworld_core_RustCoreBridge_nativeStart(
        mut env: JNIEnv,
        _class: JClass,
        files_dir: JString,
        cache_dir: JString,
        hg_port: jint,
        hg_token: JString,
    ) -> jstring {
        let f_dir: String = env
            .get_string(&files_dir)
            .map(|s| s.into())
            .unwrap_or_default();
        let c_dir: String = env
            .get_string(&cache_dir)
            .map(|s| s.into())
            .unwrap_or_default();
        let h_tok: String = env
            .get_string(&hg_token)
            .map(|s| s.into())
            .unwrap_or_default();

        let payload = match server::start(&f_dir, &c_dir, hg_port, &h_tok) {
            Ok((port, token, hg_ready)) => json!({
                "port": port,
                "token": token,
                "engine": "rust",
                "hgReady": hg_ready,
            }),
            Err(e) => json!({
                "port": 0,
                "token": "",
                "engine": "rust",
                "hgReady": false,
                "error": e,
            }),
        };

        env.new_string(payload.to_string())
            .map(|s| s.into_raw())
            .unwrap_or(std::ptr::null_mut())
    }

    #[no_mangle]
    pub extern "system" fn Java_com_tudoukey_swipeworld_core_RustCoreBridge_nativeStop(
        _env: JNIEnv,
        _class: JClass,
    ) {
        server::stop();
    }
}
