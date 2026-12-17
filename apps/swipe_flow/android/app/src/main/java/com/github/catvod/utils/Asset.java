package com.github.catvod.utils;

import android.content.Context;

import java.io.ByteArrayInputStream;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;

/** Asset access spiders may call; app assets are not exposed. */
public class Asset {

    private static Context appContext;

    public static void init(Context context) {
        appContext = context.getApplicationContext();
    }

    public static InputStream open(String fileName) {
        try {
            if (appContext != null) return appContext.getAssets().open(fileName);
        } catch (Exception ignored) {
        }
        return new ByteArrayInputStream(new byte[0]);
    }

    public static String read(String fileName) {
        try (InputStream in = open(fileName)) {
            return new String(in.readAllBytes(), StandardCharsets.UTF_8);
        } catch (Exception e) {
            return "";
        }
    }
}
