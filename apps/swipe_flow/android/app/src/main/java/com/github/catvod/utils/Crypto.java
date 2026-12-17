package com.github.catvod.utils;

import android.util.Base64;

import java.io.File;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.security.MessageDigest;
import java.security.SecureRandom;

import javax.crypto.Cipher;
import javax.crypto.spec.IvParameterSpec;
import javax.crypto.spec.SecretKeySpec;

/** Hash/cipher helpers spiders call (catvod Crypto surface). */
public final class Crypto {

    private Crypto() {
    }

    private static String hex(byte[] bytes) {
        StringBuilder out = new StringBuilder();
        for (byte b : bytes) out.append(String.format("%02x", b));
        return out.toString();
    }

    public static MessageDigest newDigest(String algorithm) {
        try {
            return MessageDigest.getInstance(algorithm);
        } catch (Exception e) {
            throw new IllegalArgumentException(algorithm, e);
        }
    }

    public static String md5(String value) {
        try {
            return hex(newDigest("MD5").digest((value == null ? "" : value).getBytes(StandardCharsets.UTF_8)));
        } catch (Exception e) {
            return "";
        }
    }

    public static String md5(File file) {
        try {
            return hex(newDigest("MD5").digest(Files.readAllBytes(file.toPath())));
        } catch (Exception e) {
            return "";
        }
    }

    public static boolean equals(File file, String expected) {
        return expected != null && expected.equalsIgnoreCase(md5(file));
    }

    public static byte[] sha256(File file) throws java.io.IOException {
        return newDigest("SHA-256").digest(Files.readAllBytes(file.toPath()));
    }

    public static String sha256(String value) {
        try {
            return hex(newDigest("SHA-256").digest((value == null ? "" : value).getBytes(StandardCharsets.UTF_8)));
        } catch (Exception e) {
            return "";
        }
    }

    public static String randomUrlSafe(int size) {
        byte[] bytes = new byte[Math.max(1, size)];
        new SecureRandom().nextBytes(bytes);
        return Base64.encodeToString(bytes, Base64.URL_SAFE | Base64.NO_WRAP | Base64.NO_PADDING);
    }

    public static byte[] decryptAesCbc(byte[] data, byte[] key, byte[] iv) throws java.security.GeneralSecurityException {
        Cipher cipher = Cipher.getInstance("AES/CBC/PKCS5Padding");
        cipher.init(Cipher.DECRYPT_MODE, new SecretKeySpec(key, "AES"), new IvParameterSpec(iv));
        return cipher.doFinal(data);
    }

    public static String aes(String mode, boolean encrypt, String input, boolean inputBase64,
                             String key, String iv, boolean outputBase64) {
        return cipher("AES", mode, encrypt, input, inputBase64, key, iv, outputBase64);
    }

    public static String des(String mode, boolean encrypt, String input, boolean inputBase64,
                             String key, String iv, boolean outputBase64) {
        return cipher("DESede", mode, encrypt, input, inputBase64, key, iv, outputBase64);
    }

    private static String cipher(String algorithm, String mode, boolean encrypt, String input,
                                 boolean inputBase64, String key, String iv, boolean outputBase64) {
        try {
            String transformation = algorithm + "/" + (mode == null || mode.isEmpty() ? "CBC" : mode) + "/PKCS5Padding";
            Cipher cipher = Cipher.getInstance(transformation);
            SecretKeySpec keySpec = new SecretKeySpec(key.getBytes(StandardCharsets.UTF_8), algorithm);
            if (iv == null || iv.isEmpty() || "ECB".equalsIgnoreCase(mode)) {
                cipher.init(encrypt ? Cipher.ENCRYPT_MODE : Cipher.DECRYPT_MODE, keySpec);
            } else {
                cipher.init(encrypt ? Cipher.ENCRYPT_MODE : Cipher.DECRYPT_MODE, keySpec,
                        new IvParameterSpec(iv.getBytes(StandardCharsets.UTF_8)));
            }
            byte[] data = inputBase64 ? Base64.decode(input, Base64.DEFAULT)
                    : input.getBytes(StandardCharsets.UTF_8);
            byte[] result = cipher.doFinal(data);
            return outputBase64 ? Base64.encodeToString(result, Base64.NO_WRAP)
                    : new String(result, StandardCharsets.UTF_8);
        } catch (Exception e) {
            return "";
        }
    }
}
