package com.google.android.play.core.appupdate;

public final class AppUpdateOptions {
    private AppUpdateOptions() {}

    public static AppUpdateOptions defaultOptions(int appUpdateType) {
        return new AppUpdateOptions();
    }
}
