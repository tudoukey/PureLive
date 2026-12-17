package com.github.catvod.utils;

import android.util.Base64;

import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;

/** Small helpers spiders call (catvod Util surface, reimplemented). */
public class Util {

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
}
