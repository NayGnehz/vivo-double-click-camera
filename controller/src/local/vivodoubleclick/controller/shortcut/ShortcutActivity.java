package local.vivodoubleclick.controller.shortcut;

import android.app.Activity;
import android.content.ActivityNotFoundException;
import android.content.Intent;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.provider.MediaStore;
import android.widget.Toast;

/** Entry selected by the user for the OEM double-press action. */
public final class ShortcutActivity extends Activity {
    static final String ACTION = "vivo.intent.action.NFC_BUS_SWINGSPLASH";
    private final Handler main = new Handler(Looper.getMainLooper());

    @Override protected void onCreate(Bundle state) {
        super.onCreate(state);
        if (state != null || !ACTION.equals(getIntent().getAction())) {
            finish();
            return;
        }
        setShowWhenLocked(true);
        setTurnScreenOn(true);
        // Use a fresh, fixed intent. Request data and extras from the entry are never forwarded.
        Intent camera = new Intent(MediaStore.INTENT_ACTION_STILL_IMAGE_CAMERA_SECURE)
                .setPackage("com.android.camera");
        try {
            startActivity(camera);
            // The camera needs time to take over the window above the lock screen.
            main.postDelayed(this::finish, 500);
        } catch (ActivityNotFoundException | SecurityException unavailable) {
            Toast.makeText(this, "无法打开系统安全相机", Toast.LENGTH_SHORT).show();
            finish();
        }
    }

    @Override protected void onDestroy() {
        main.removeCallbacksAndMessages(null);
        super.onDestroy();
    }
}
