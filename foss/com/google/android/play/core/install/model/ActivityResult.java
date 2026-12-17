package com.google.android.play.core.install.model;

import java.lang.annotation.Retention;
import java.lang.annotation.RetentionPolicy;

@Retention(RetentionPolicy.SOURCE)
public @interface ActivityResult {
    int RESULT_IN_APP_UPDATE_FAILED = 1;
}
