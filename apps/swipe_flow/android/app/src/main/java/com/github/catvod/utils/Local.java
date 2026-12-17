package com.github.catvod.utils;

import java.io.File;

/** Local-file handle spiders may reference. */
public class Local {

    public File file(String name) {
        return Path.files(name);
    }
}
