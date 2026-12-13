package kw.edu.orbit.app;

import static org.junit.Assert.*;

import android.Manifest;
import android.app.Notification;
import android.app.NotificationManager;
import android.content.Context;
import android.os.Build;
import android.service.notification.StatusBarNotification;
import androidx.test.ext.junit.runners.AndroidJUnit4;
import androidx.test.platform.app.InstrumentationRegistry;
import java.io.File;
import java.util.HashMap;
import java.util.Map;
import org.junit.After;
import org.junit.Before;
import org.junit.Test;
import org.junit.runner.RunWith;

/** Exercises the real notification manager with synthetic numeric data. No server or FCM send. */
@RunWith(AndroidJUnit4.class)
public final class OrbitLiveDeviceTest {
    private Context app;
    private NotificationManager manager;
    private File state;

    @Before public void setUp() {
        app = InstrumentationRegistry.getInstrumentation().getTargetContext();
        manager = app.getSystemService(NotificationManager.class);
        state = new File(app.getNoBackupFilesDir(), "orbit-live.json");
        state.delete();
        manager.cancel(5201);
        if (Build.VERSION.SDK_INT >= 33) {
            InstrumentationRegistry.getInstrumentation().getUiAutomation()
                .grantRuntimePermission(app.getPackageName(), Manifest.permission.POST_NOTIFICATIONS);
        }
        OrbitLiveNotice.setLanguage(app, true);
        // The fake device key is local test state. setKey would schedule a network job.
        try (java.io.FileOutputStream out = new java.io.FileOutputStream(state)) {
            out.write("{\"key\":\"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\",\"english\":true}".getBytes(java.nio.charset.StandardCharsets.UTF_8));
        } catch (Exception e) { throw new AssertionError(e); }
    }

    @After public void tearDown() {
        manager.cancel(5201);
        state.delete();
    }

    private static Map<String, String> data(String action, long since, long now) {
        Map<String, String> out = new HashMap<>();
        out.put("liveVersion", "1"); out.put("liveKind", "incident"); out.put("liveAction", action);
        out.put("liveKey", Long.toString(since)); out.put("liveAsOf", Long.toString(now));
        out.put("liveBad", "1"); out.put("liveWarn", "0"); out.put("liveWorking", "2");
        out.put("liveTotal", "3"); out.put("liveToday", "1");
        return out;
    }

    private StatusBarNotification notice() {
        for (StatusBarNotification item : manager.getActiveNotifications()) {
            if (item.getId() == 5201) return item;
        }
        return null;
    }

    private StatusBarNotification awaitNotice(boolean present) {
        StatusBarNotification current = notice();
        for (int attempt = 0; attempt < 30 && (current != null) != present; attempt++) {
            try { Thread.sleep(100); } catch (InterruptedException e) { Thread.currentThread().interrupt(); break; }
            current = notice();
        }
        return current;
    }

    @Test public void privateSingleNoticeCanEnd() {
        long now = System.currentTimeMillis(), since = now - 60_000L;
        OrbitLiveNotice.applyPush(app, data("start", since, now));
        StatusBarNotification shown = awaitNotice(true);
        assertNotNull(shown);
        Notification notification = shown.getNotification();
        assertEquals(Notification.VISIBILITY_PRIVATE, notification.visibility);
        assertNotNull(notification.publicVersion);
        assertEquals("App update", String.valueOf(notification.publicVersion.extras.getCharSequence(Notification.EXTRA_TITLE)));
        OrbitLiveNotice.applyPush(app, data("update", since, now + 1));
        assertNotNull(awaitNotice(true));
        OrbitLiveNotice.applyPush(app, data("end", since, now + 2));
        assertNull(awaitNotice(false));
    }

    @Test public void hiddenIncidentDoesNotReturn() {
        long now = System.currentTimeMillis(), since = now - 60_000L;
        OrbitLiveNotice.applyPush(app, data("start", since, now));
        assertNotNull(awaitNotice(true));
        OrbitLiveNotice.hide(app, since);
        OrbitLiveNotice.applyPush(app, data("update", since, now + 1));
        assertNull(awaitNotice(false));
    }
}
