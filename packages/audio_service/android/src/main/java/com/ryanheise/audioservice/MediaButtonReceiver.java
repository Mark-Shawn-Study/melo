package com.ryanheise.audioservice;

import android.content.Context;
import android.content.Intent;

public class MediaButtonReceiver extends androidx.media.session.MediaButtonReceiver {
    public static final String ACTION_NOTIFICATION_DELETE = "com.ryanheise.audioservice.intent.action.ACTION_NOTIFICATION_DELETE";
    public static final String ACTION_CUSTOM_ACTION = "com.ryanheise.audioservice.intent.action.ACTION_CUSTOM_ACTION";
    public static final String EXTRA_CUSTOM_ACTION_NAME = "com.ryanheise.audioservice.intent.extra.CUSTOM_ACTION_NAME";

    @Override
    public void onReceive(Context context, Intent intent) {
        if (intent != null && AudioService.instance != null) {
            String action = intent.getAction();
            if (ACTION_NOTIFICATION_DELETE.equals(action)) {
                AudioService.instance.handleDeleteNotification();
                return;
            }
            if (ACTION_CUSTOM_ACTION.equals(action)) {
                String name = intent.getStringExtra(EXTRA_CUSTOM_ACTION_NAME);
                if (name != null) {
                    AudioService.instance.handleCustomAction(name);
                }
                return;
            }
        }
        super.onReceive(context, intent);
    }
}
