package com.google.android.play.core.splitinstall;

import com.google.android.gms.tasks.Task;
import com.google.android.gms.tasks.Tasks;

import java.util.Collections;
import java.util.List;
import java.util.Locale;
import java.util.Set;

public class SplitInstallManager {
    SplitInstallManager() {}

    public void registerListener(SplitInstallStateUpdatedListener listener) {}

    public void unregisterListener(SplitInstallStateUpdatedListener listener) {}

    public Task<Integer> startInstall(SplitInstallRequest request) {
        return Tasks.forException(new UnsupportedOperationException("Split install is not available"));
    }

    public Task<Void> deferredInstall(List<String> moduleNames) {
        return Tasks.forException(new UnsupportedOperationException("Split install is not available"));
    }

    public Task<Void> deferredLanguageInstall(List<Locale> languages) {
        return Tasks.forException(new UnsupportedOperationException("Split install is not available"));
    }

    public Set<String> getInstalledModules() {
        return Collections.emptySet();
    }

    public Set<String> getInstalledLanguages() {
        return Collections.emptySet();
    }
}
