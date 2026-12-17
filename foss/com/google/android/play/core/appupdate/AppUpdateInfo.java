package com.google.android.play.core.appupdate;

import com.google.android.play.core.install.model.InstallStatus;
import com.google.android.play.core.install.model.UpdateAvailability;

public class AppUpdateInfo {
    private AppUpdateInfo() {}

    public int updateAvailability() {
        return UpdateAvailability.UNKNOWN;
    }

    public int installStatus() {
        return InstallStatus.UNKNOWN;
    }

    public boolean isUpdateTypeAllowed(AppUpdateOptions options) {
        return false;
    }

    public Integer clientVersionStalenessDays() {
        return null;
    }
}
