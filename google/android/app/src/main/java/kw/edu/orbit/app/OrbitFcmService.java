package kw.edu.orbit.app;

import android.Manifest;
import android.content.Context;
import android.content.SharedPreferences;
import android.content.pm.PackageManager;
import android.os.Build;
import androidx.core.app.NotificationManagerCompat;
import com.google.firebase.messaging.FirebaseMessaging;
import com.google.firebase.messaging.FirebaseMessagingService;
import com.google.firebase.messaging.RemoteMessage;
import java.io.OutputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import org.json.JSONObject;

/** Data-only FCM delivery for this device's existing Orbit incident key. */
public final class OrbitFcmService extends FirebaseMessagingService {
    private static final String PREFS = "orbit.fcm";

    @Override public void onMessageReceived(RemoteMessage message) {
        OrbitLiveNotice.applyPush(getApplicationContext(), message.getData());
    }

    @Override public void onNewToken(String token) {
        if (allowed(this)) new Thread(() -> registerToken(getApplicationContext(), token)).start();
    }

    static void registerCurrent(Context context) {
        if (!allowed(context) || !OrbitLiveNotice.hasKey(context)) return;
        try {
            FirebaseMessaging.getInstance().getToken().addOnSuccessListener(token ->
                new Thread(() -> registerToken(context.getApplicationContext(), token)).start());
        } catch (IllegalStateException unconfigured) {
            // CI builds have no google-services.json; the configured release build retries normally.
        }
    }

    static void clear(Context context) {
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().clear().apply();
    }

    private static boolean allowed(Context context) {
        return (Build.VERSION.SDK_INT < 33 || context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED)
            && NotificationManagerCompat.from(context).areNotificationsEnabled();
    }

    private static String fingerprint(String key, String token) throws Exception {
        byte[] bytes = MessageDigest.getInstance("SHA-256").digest((key + ":" + token).getBytes(StandardCharsets.UTF_8));
        StringBuilder out = new StringBuilder(bytes.length * 2);
        for (byte b : bytes) out.append(String.format(java.util.Locale.ROOT, "%02x", b & 0xff));
        return out.toString();
    }

    private static void registerToken(Context context, String token) {
        String key = OrbitLiveNotice.key(context);
        if (key.isEmpty() || token == null || token.isEmpty()) return;
        HttpURLConnection connection = null;
        try {
            String identity = fingerprint(key, token);
            SharedPreferences prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE);
            long now = System.currentTimeMillis();
            if (identity.equals(prefs.getString("registered", "")) && now - prefs.getLong("at", 0) < 24 * 3600_000L) return;
            connection = (HttpURLConnection) new URL("https://" + MainActivity.APP_LINK_HOST + "/api/live/android-register").openConnection();
            connection.setConnectTimeout(8000);
            connection.setReadTimeout(8000);
            connection.setRequestMethod("POST");
            connection.setRequestProperty("Authorization", "Bearer " + key);
            connection.setRequestProperty("Content-Type", "application/json");
            connection.setDoOutput(true);
            JSONObject body = new JSONObject().put("token", token)
                .put("english", !"ar".equals(java.util.Locale.getDefault().getLanguage()));
            try (OutputStream out = connection.getOutputStream()) {
                out.write(body.toString().getBytes(StandardCharsets.UTF_8));
            }
            if (connection.getResponseCode() == 200 && key.equals(OrbitLiveNotice.key(context))) {
                prefs.edit().putString("registered", identity).putLong("at", now).apply();
            }
        } catch (Exception ignored) {
            // Re-tried on the next foreground visit or token rotation; never log the key or token.
        } finally {
            if (connection != null) connection.disconnect();
        }
    }
}
