package com.github.catvod.utils;

import android.util.Base64;

import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;

/** Small helpers spiders call (catvod Util surface, reimplemented). */
public class Util {

    public static final String OKHTTP = "okhttp/4.12.0";
    public static final String CHROME = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36";
    public static final int URL_SAFE = Base64.DEFAULT | Base64.URL_SAFE | Base64.NO_WRAP;

    public static String md5(String src) {
        try {
            MessageDigest digest = MessageDigest.getInstance("MD5");
            byte[] bytes = digest.digest(src.getBytes(StandardCharsets.UTF_8));
            StringBuilder out = new StringBuilder();
            for (byte b : bytes) out.append(String.format("%02x", b));
            return out.toString();
        } catch (Exception e) {
            return "";
        }
    }

    public static boolean isBlank(String value) {
        return value == null || value.trim().isEmpty();
    }

    public static String base64(String src) {
        return Base64.encodeToString(src.getBytes(StandardCharsets.UTF_8), Base64.NO_WRAP);
    }

    public static String base64(String src, int flags) {
        return Base64.encodeToString(src.getBytes(StandardCharsets.UTF_8), flags);
    }

    public static String decodeBase64(String src) {
        return new String(Base64.decode(src, Base64.DEFAULT), StandardCharsets.UTF_8);
    }

    public static String base64(byte[] bytes) {
        return Base64.encodeToString(bytes, Base64.NO_WRAP);
    }

    public static String base64(byte[] bytes, int flags) {
        return Base64.encodeToString(bytes, flags);
    }

    public static byte[] decode(String src) {
        return Base64.decode(src, Base64.DEFAULT);
    }

    public static byte[] decode(String src, int flags) {
        return Base64.decode(src, flags);
    }

    public static byte[] hex2byte(String src) {
        String hex = src == null ? "" : src.trim();
        byte[] out = new byte[hex.length() / 2];
        for (int i = 0; i < out.length; i++) {
            out[i] = (byte) Integer.parseInt(hex.substring(i * 2, i * 2 + 2), 16);
        }
        return out;
    }

    public static boolean containOrMatch(String text, String regex) {
        return text != null && regex != null
                && (text.contains(regex) || text.matches(regex));
    }

    public static String substring(String text) {
        return substring(text, 0);
    }

    public static String substring(String text, int num) {
        if (text == null) return "";
        return text.length() <= num ? text : text.substring(0, num);
    }

    public static String getIp() {
        return "";
    }
}
