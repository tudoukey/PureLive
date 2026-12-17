package com.github.catvod.net;

import okhttp3.OkHttpClient;

/** Network handle spiders may reference. */
public class Net {

    public OkHttpClient client() {
        return OkHttp.client();
    }

    public String string(String url) {
        return OkHttp.string(url);
    }
}
