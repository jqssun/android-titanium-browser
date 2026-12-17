package com.google.android.play.core.splitinstall;

import java.util.Locale;

public class SplitInstallRequest {
    private SplitInstallRequest() {}

    public static Builder newBuilder() {
        return new Builder();
    }

    public static class Builder {
        public Builder addModule(String moduleName) {
            return this;
        }

        public Builder addLanguage(Locale language) {
            return this;
        }

        public SplitInstallRequest build() {
            return new SplitInstallRequest();
        }
    }
}
