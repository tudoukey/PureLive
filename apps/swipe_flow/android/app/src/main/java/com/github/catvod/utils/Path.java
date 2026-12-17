package com.github.catvod.utils;

import android.content.Context;

import java.io.File;

/** App-private directories spiders may ask for (catvod Path surface). */
public class Path {

    private static Context appContext;

    public static void init(Context context) {
        appContext = context.getApplicationContext();
    }

    private static File dir(File parent, String name) {
        File file = name == null || name.isEmpty() ? parent : new File(parent, name);
        if (!file.exists()) file.mkdirs();
        return file;
    }

    public static boolean exists(String path) {
        return path != null && new File(path).exists();
    }

    public static boolean exists(File file) {
        return file != null && file.exists();
    }

    public static File root() {
        return appContext == null ? new File(".") : appContext.getFilesDir();
    }

    public static File cache() {
        return appContext == null ? root() : appContext.getCacheDir();
    }

    public static File files() {
        return root();
    }

    public static String rootPath() {
        return root().getAbsolutePath();
    }

    public static File tv() { return dir(root(), "tv"); }
    public static File backup() { return dir(root(), "backup"); }
    public static File font() { return dir(root(), "font"); }
    public static File wall(int index) { return dir(cache(), "wall" + index); }
    public static File wallCache() { return dir(cache(), "wall"); }
    public static File so() { return dir(root(), "so"); }
    public static File js() { return dir(root(), "js"); }
    public static File py() { return dir(root(), "py"); }
    public static File jar() { return dir(root(), "jar"); }
    public static File exoCache() { return dir(cache(), "exo"); }
    public static File mpvCache() { return dir(cache(), "mpv"); }
    public static File mpv() { return dir(root(), "mpv"); }
    public static File epg() { return dir(cache(), "epg"); }
    public static File thunder() { return dir(root(), "thunder"); }
    public static File root(String name) { return dir(root(), name); }
    public static File root(String child, String name) { return new File(dir(root(), child), name); }
    public static File cache(String name) { return new File(cache(), name); }
    public static File files(String name) { return new File(files(), name); }
    public static File mpv(String name) { return new File(mpv(), name); }
    public static File epg(String name) { return new File(epg(), name); }
    public static File js(String name) { return new File(js(), name); }
    public static File py(String name) { return new File(py(), name); }
    public static File jar(String name) { return new File(jar(), name); }
    public static File thunder(String name) { return new File(thunder(), name); }
}
