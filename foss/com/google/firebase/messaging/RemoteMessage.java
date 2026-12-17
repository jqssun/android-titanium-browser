package com.google.firebase.messaging;

import android.content.Intent;

public final class RemoteMessage {
    private RemoteMessage() {}

    public String getFrom() {
        return null;
    }

    public Intent toIntent() {
        return new Intent();
    }
}
