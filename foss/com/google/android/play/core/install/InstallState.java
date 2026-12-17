package com.google.android.play.core.install;

import com.google.android.play.core.install.model.InstallStatus;

public class InstallState {
    private InstallState() {}

    public int installStatus() {
        return InstallStatus.UNKNOWN;
    }

    public int installErrorCode() {
        return 0;
    }
}
