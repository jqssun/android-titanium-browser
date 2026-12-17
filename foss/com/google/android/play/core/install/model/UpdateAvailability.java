package com.google.android.play.core.install.model;

import java.lang.annotation.Retention;
import java.lang.annotation.RetentionPolicy;

@Retention(RetentionPolicy.SOURCE)
public @interface UpdateAvailability {
    int UNKNOWN = 0;
    int UPDATE_AVAILABLE = 2;
}
