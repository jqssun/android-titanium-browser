package com.google.android.play.core.appupdate;

import android.content.Context;

public final class AppUpdateManagerFactory {
    private AppUpdateManagerFactory() {}

    public static AppUpdateManager create(Context context) {
        return new AppUpdateManager();
    }
}
