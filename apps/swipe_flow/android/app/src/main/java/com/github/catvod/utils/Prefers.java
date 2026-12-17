package com.github.catvod.utils;

import android.content.Context;
import android.content.SharedPreferences;

/** Key-value store spiders call (catvod Prefers surface). */
public class Prefers {

    private static Context appContext;

    public static void init(Context context) {
        appContext = context.getApplicationContext();
    }

    private static SharedPreferences prefs() {
        return appContext.getSharedPreferences("tvbox_spider", Context.MODE_PRIVATE);
    }

    public static SharedPreferences getPrefers() {
        return appContext == null ? null : prefs();
    }

    public static float getFloat(String key) {
        return getFloat(key, 0f);
    }

    public static float getFloat(String key, float def) {
        return appContext == null ? def : prefs().getFloat(key, def);
    }

    public static String getString(String key) {
        return getString(key, "");
    }

    public static String getString(String key, String def) {
        return appContext == null ? def : prefs().getString(key, def);
    }

    public static void put(String key, Object value) {
        if (appContext == null || value == null) return;
        SharedPreferences.Editor editor = prefs().edit();
        if (value instanceof Boolean) editor.putBoolean(key, (Boolean) value);
        else if (value instanceof Integer) editor.putInt(key, (Integer) value);
        else if (value instanceof Long) editor.putLong(key, (Long) value);
        else if (value instanceof Float) editor.putFloat(key, (Float) value);
        else editor.putString(key, String.valueOf(value));
        editor.apply();
    }

    public static boolean getBoolean(String key) {
        return getBoolean(key, false);
    }

    public static boolean getBoolean(String key, boolean def) {
        return appContext == null ? def : prefs().getBoolean(key, def);
    }

    public static int getInt(String key) {
        return getInt(key, 0);
    }

    public static int getInt(String key, int def) {
        return appContext == null ? def : prefs().getInt(key, def);
    }

    public static long getLong(String key) {
        return getLong(key, 0L);
    }

    public static long getLong(String key, long def) {
        return appContext == null ? def : prefs().getLong(key, def);
    }

    public static void remove(String key) {
        if (appContext != null) prefs().edit().remove(key).apply();
    }
}
