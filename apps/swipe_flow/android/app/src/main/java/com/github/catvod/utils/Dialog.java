package com.github.catvod.utils;

import org.json.JSONObject;

/** Dialog callback surface spiders may reference; no UI is shown. */
public class Dialog {

    public interface Callback {
        void onResult(JSONObject result);
    }
}
