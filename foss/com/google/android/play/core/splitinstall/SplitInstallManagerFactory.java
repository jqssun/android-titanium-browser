package com.google.android.play.core.splitinstall;

import android.content.Context;

public final class SplitInstallManagerFactory {
    private SplitInstallManagerFactory() {}

    public static SplitInstallManager create(Context context) {
        return new SplitInstallManager();
    }
}
