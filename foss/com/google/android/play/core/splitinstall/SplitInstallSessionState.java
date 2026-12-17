package com.google.android.play.core.splitinstall;

import com.google.android.play.core.splitinstall.model.SplitInstallSessionStatus;

import java.util.Collections;
import java.util.List;

public class SplitInstallSessionState {
    private SplitInstallSessionState() {}

    public int sessionId() {
        return 0;
    }

    public int status() {
        return SplitInstallSessionStatus.UNKNOWN;
    }

    public List<String> moduleNames() {
        return Collections.emptyList();
    }
}
