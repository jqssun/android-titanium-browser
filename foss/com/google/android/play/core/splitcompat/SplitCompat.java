package com.google.android.play.core.splitcompat;

import android.content.Context;

public final class SplitCompat {
    private SplitCompat() {}

    public static boolean install(Context context) {
        return true;
    }

    public static boolean installActivity(Context activity) {
        return true;
    }
}
