package com.github.catvod.crawler;

import android.util.Log;

/** Log sink spiders call; kept signature-compatible with catvod. */
public class SpiderDebug {

    public static void log(String msg) {
        Log.d("TvBoxSpider", msg == null ? "" : msg);
    }

    public static void log(Throwable th) {
        Log.d("TvBoxSpider", "", th);
    }
}
