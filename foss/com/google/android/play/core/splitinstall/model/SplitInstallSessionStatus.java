package com.google.android.play.core.splitinstall.model;

import java.lang.annotation.Retention;
import java.lang.annotation.RetentionPolicy;

@Retention(RetentionPolicy.SOURCE)
public @interface SplitInstallSessionStatus {
    int UNKNOWN = 0;
    int DOWNLOADED = 3;
    int INSTALLED = 5;
    int FAILED = 6;
    int CANCELED = 7;
}
