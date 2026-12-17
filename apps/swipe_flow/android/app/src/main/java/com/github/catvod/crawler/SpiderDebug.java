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

    public static void log(String tag, String msg, Object... args) {
        String text = msg == null ? "" : msg;
        try {
            if (args != null && args.length > 0) text = String.format(text, args);
        } catch (Exception ignored) {
        }
        Log.d(tag == null ? "TvBoxSpider" : tag, text);
    }
}
