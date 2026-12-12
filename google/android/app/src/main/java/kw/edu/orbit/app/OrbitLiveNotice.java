package kw.edu.orbit.app;

import android.Manifest;
import android.app.Notification;
import android.app.PendingIntent;
import android.app.job.JobInfo;
import android.app.job.JobScheduler;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.os.Build;
import android.util.Log;
import androidx.core.app.NotificationChannelCompat;
import androidx.core.app.NotificationCompat;
import androidx.core.app.NotificationManagerCompat;
import androidx.core.content.ContextCompat;
import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.util.Map;
import org.json.JSONObject;
import kw.edu.livekit.LivePrivacy;

/**
 * The ongoing notification while a program is down. Android has no Live Activity and this app has no Firebase Cloud
 * Messaging, so the server's last reading is fetched when the app is opened or left and then about every 30 minutes by
 * JobScheduler (free; the system may delay it in Doze). It carries counts and times only.
 */
final class OrbitLiveNotice {

    private static final String TAG = "OrbitLive";
    private static final String CHANNEL = "orbit_incident";
    private static final String ALERTS = "orbit_incident_alerts";
    private static final int ID = 5201;
    private static final int JOB_PERIODIC = 5202;
    static final int JOB_CHECK = 5203;
    static final String HIDE = "kw.edu.orbit.app.HIDE_INCIDENT";
    static final String CHECK = "kw.edu.orbit.app.CHECK_NOW";
    static final String SINCE = "since";

    private OrbitLiveNotice() {}

    /** App-private and never in a backup: the key, and what the notification last showed. */
    private static File file(Context context) { return new File(context.getNoBackupFilesDir(), "orbit-live.json"); }

    private static synchronized JSONObject load(Context context) {
        try {
            try (java.io.FileInputStream in = new java.io.FileInputStream(file(context))) {
                ByteArrayOutputStream bytes = new ByteArrayOutputStream();
                byte[] buffer = new byte[2048];
                for (int n; (n = in.read(buffer)) > 0; ) bytes.write(buffer, 0, n);
                return new JSONObject(bytes.toString("UTF-8"));
            }
        } catch (Exception absent) {
            return new JSONObject();
        }
    }

    private static synchronized void store(Context context, JSONObject value) {
        try {
            try (java.io.FileOutputStream out = new java.io.FileOutputStream(file(context))) {
                out.write(value.toString().getBytes(StandardCharsets.UTF_8));
            }
        } catch (Exception error) {
            Log.w(TAG, "state not saved: " + error);
        }
    }

    private static void put(JSONObject object, String name, Object value) {
        try { object.put(name, value); } catch (org.json.JSONException ignored) { /* only a non-finite number throws */ }
    }

    static boolean hasKey(Context context) { return !load(context).optString("key").isEmpty(); }
    static String key(Context context) { return load(context).optString("key"); }

    static void setKey(Context context, String key, boolean english) {
        JSONObject state = load(context);
        put(state, "key", key);
        put(state, "english", english);
        store(context, state);
        schedule(context);
    }

    static void setLanguage(Context context, boolean english) {
        JSONObject state = load(context);
        if (state.length() == 0) return;
        put(state, "english", english);
        store(context, state);
    }

    /** Signed out: the notification goes, the job stops and the server forgets the key. Blocking part off the main thread. */
    static void signOut(Context context) {
        String key = load(context).optString("key");
        if (key.isEmpty()) return;
        file(context).delete();
        OrbitFcmService.clear(context);
        NotificationManagerCompat.from(context).cancel(ID);
        JobScheduler jobs = context.getSystemService(JobScheduler.class);
        if (jobs != null) jobs.cancel(JOB_PERIODIC);
        new Thread(() -> {
            try { post("/api/live/revoke", key); } catch (Exception error) { Log.w(TAG, "revoke failed: " + error); }
        }).start();
    }

    static void hide(Context context, long since) {
        JSONObject state = load(context);
        put(state, "hidden", since);
        put(state, "bad", 0);
        store(context, state);
        NotificationManagerCompat.from(context).cancel(ID);
    }

    static void schedule(Context context) {
        JobScheduler jobs = context.getSystemService(JobScheduler.class);
        if (jobs == null || jobs.getPendingJob(JOB_PERIODIC) != null) return;
        jobs.schedule(new JobInfo.Builder(JOB_PERIODIC, new ComponentName(context, OrbitLiveJobService.class))
            .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
            .setPeriodic(30 * 60 * 1000L)
            .build());
    }

    /** «افحص الآن»: a one-off job, since the check may take longer than a broadcast is allowed to. */
    static void scheduleCheck(Context context) {
        JobScheduler jobs = context.getSystemService(JobScheduler.class);
        if (jobs == null) return;
        jobs.schedule(new JobInfo.Builder(JOB_CHECK, new ComponentName(context, OrbitLiveJobService.class))
            .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
            .setOverrideDeadline(0)
            .build());
    }

    /** Blocking: call off the main thread. check: have the server visit the sites first. */
    static synchronized void refresh(Context context, boolean check) {
        String key = load(context).optString("key");
        if (key.isEmpty()) return;
        try {
            if (check) post("/api/live/check", key);
            Answer answer = post("/api/live/status", key);
            if (answer.status == 401) { signOut(context); return; }
            if (answer.body == null) return;
            JSONObject state = load(context);
            if (!key.equals(state.optString("key"))) return;
            int bad = answer.body.optInt("bad");
            int previous = state.optInt("bad");
            long since = answer.body.optLong("since");
            OrbitLiveLogic.Step step = OrbitLiveLogic.decide(previous, bad, since, state.optLong("hidden"));
            switch (step) {
                case NONE:
                    return;
                case REMOVE:
                    // A recovered notification keeps its own five minutes: nothing to cancel.
                    return;
                case RECOVERED: {
                    long started = state.optLong("since");
                    long minutes = started > 0 ? Math.max(1, Math.round((System.currentTimeMillis() - started) / 60000.0)) : 0;
                    show(context, answer.body, state.optBoolean("english"), 0, minutes, 0, true);
                    break;
                }
                default:
                    show(context, answer.body, state.optBoolean("english"), bad, 0, since, step == OrbitLiveLogic.Step.ALERT);
            }
            put(state, "bad", bad);
            put(state, "since", since);
            put(state, "asOf", System.currentTimeMillis());
            store(context, state);
        } catch (Exception error) {
            // Offline or a bad answer: keep what is shown; the next run reads again.
            Log.w(TAG, "refresh failed: " + error);
        }
    }

    /** A recent, numeric FCM data message can refresh the notice without opening the WebView. */
    static synchronized void applyPush(Context context, Map<String, String> data) {
        OrbitLiveLogic.Push push = OrbitLiveLogic.parsePush(data, System.currentTimeMillis());
        if (push == null) return;
        JSONObject state = load(context);
        if (state.optString("key").isEmpty() || push.asOf + 120_000L < state.optLong("asOf")) return;
        long shownSince = state.optLong("since");
        if ("end".equals(push.action)) {
            if (shownSince != push.since) return;
            NotificationManagerCompat.from(context).cancel(ID);
            put(state, "bad", 0); put(state, "since", 0); put(state, "asOf", push.asOf);
            store(context, state);
            return;
        }
        if (state.optLong("hidden") == push.since || (shownSince > push.since && state.optInt("bad") > 0)) return;
        JSONObject reading = new JSONObject();
        put(reading, "bad", push.bad); put(reading, "warn", push.warn);
        put(reading, "working", push.working); put(reading, "total", push.total);
        put(reading, "today", push.today); put(reading, "since", push.since);
        show(context, reading, state.optBoolean("english"), push.bad, 0, push.since, false);
        put(state, "bad", push.bad); put(state, "since", push.since); put(state, "asOf", push.asOf);
        store(context, state);
        schedule(context);
    }

    private static final class Answer {
        final int status;
        final JSONObject body;

        Answer(int status, JSONObject body) {
            this.status = status;
            this.body = body;
        }
    }

    private static Answer post(String path, String key) throws Exception {
        HttpURLConnection connection = (HttpURLConnection) new URL("https://" + MainActivity.APP_LINK_HOST + path).openConnection();
        try {
            connection.setConnectTimeout(15000);
            connection.setReadTimeout(25000);
            connection.setRequestMethod("POST");
            connection.setRequestProperty("Content-Type", "application/json");
            connection.setDoOutput(true);
            try (OutputStream out = connection.getOutputStream()) {
                out.write(new JSONObject().put("key", key).toString().getBytes(StandardCharsets.UTF_8));
            }
            int status = connection.getResponseCode();
            if (status != 200) return new Answer(status, null);
            ByteArrayOutputStream bytes = new ByteArrayOutputStream();
            try (InputStream in = connection.getInputStream()) {
                byte[] buffer = new byte[4096];
                for (int n; (n = in.read(buffer)) > 0; ) bytes.write(buffer, 0, n);
            }
            return new Answer(status, new JSONObject(bytes.toString("UTF-8")));
        } finally {
            connection.disconnect();
        }
    }

    private static void show(Context context, JSONObject reading, boolean english, int bad, long downMinutes, long since, boolean alert) {
        if (Build.VERSION.SDK_INT >= 33
            && ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) return;
        NotificationManagerCompat manager = NotificationManagerCompat.from(context);
        manager.createNotificationChannel(new NotificationChannelCompat.Builder(CHANNEL, NotificationManagerCompat.IMPORTANCE_LOW)
            .setName(english ? "Open incident" : "برنامج متوقف").build());
        manager.createNotificationChannel(new NotificationChannelCompat.Builder(ALERTS, NotificationManagerCompat.IMPORTANCE_DEFAULT)
            .setName(english ? "Down and back" : "التوقف والتعافي").build());

        int flags = PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE;
        Intent open = new Intent(context, MainActivity.class).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP);
        Notification publicVersion = new NotificationCompat.Builder(context, CHANNEL)
            .setSmallIcon(R.mipmap.ic_launcher_foreground)
            .setContentTitle(LivePrivacy.publicTitle("unknown", english))
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .build();
        NotificationCompat.Builder builder = new NotificationCompat.Builder(context, alert ? ALERTS : CHANNEL)
            .setSmallIcon(R.mipmap.ic_launcher_foreground)
            .setContentTitle(OrbitLiveLogic.headline(bad, english))
            .setContentText(OrbitLiveLogic.line(reading.optInt("working"), reading.optInt("total"), reading.optInt("today"), downMinutes, english))
            .setContentIntent(PendingIntent.getActivity(context, 0, open, flags))
            .setVisibility(NotificationCompat.VISIBILITY_PRIVATE)
            .setPublicVersion(publicVersion)
            .setCategory(NotificationCompat.CATEGORY_STATUS)
            .setOnlyAlertOnce(!alert)
            .setOngoing(bad > 0);
        if (bad > 0) {
            Intent hide = new Intent(context, OrbitLiveReceiver.class).setAction(HIDE).putExtra(SINCE, since);
            Intent check = new Intent(context, OrbitLiveReceiver.class).setAction(CHECK);
            PendingIntent hidden = PendingIntent.getBroadcast(context, 1, hide, flags);
            builder.setWhen(since).setShowWhen(since > 0).setUsesChronometer(since > 0)
                .setTimeoutAfter(60 * 60 * 1000L)
                // Ambient outages remain ordinary ongoing notifications.
                .setDeleteIntent(hidden)
                .addAction(0, english ? "Check now" : "افحص الآن", PendingIntent.getBroadcast(context, 2, check, flags))
                .addAction(0, english ? "Hide" : "أخفِ", hidden);
        } else {
            builder.setAutoCancel(true).setTimeoutAfter(5 * 60 * 1000L);
        }
        try {
            manager.notify(ID, builder.build());
        } catch (SecurityException refused) {
            Log.w(TAG, "notification refused: " + refused);
        }
    }
}
