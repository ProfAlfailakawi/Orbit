package kw.edu.orbit.app;

import android.Manifest;
import android.content.ActivityNotFoundException;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.webkit.WebView;
import androidx.core.app.ActivityCompat;
import androidx.core.content.ContextCompat;
import com.getcapacitor.BridgeActivity;

public class MainActivity extends BridgeActivity {

    /** Android App Links: the host verified by https://orbitq8.web.app/.well-known/assetlinks.json */
    static final String APP_LINK_HOST = "orbitq8.web.app";

    @Override
    public void onCreate(Bundle savedInstanceState) {
        registerPlugin(NavShortcutsPlugin.class);
        super.onCreate(savedInstanceState);
        // The page appears over the ground of the opening frame (day and night), never over a flash of another colour.
        if (getBridge() != null) getBridge().getWebView().setBackgroundColor(getColor(R.color.splash_background));
        if (savedInstanceState == null) openAppLink(getIntent());
    }

    private static final int NOTIFICATIONS_REQUEST = 71;

    /** The ongoing incident notification (OrbitLiveNotice) is refreshed on the way in and on the way out. */
    @Override
    public void onResume() {
        super.onResume();
        refreshIncidentNotice(true);
    }

    @Override
    public void onPause() {
        refreshIncidentNotice(false);
        super.onPause();
    }

    /**
     * The Android page publishes nothing for the shell (that is iOS only), so the page itself is asked, with its own
     * session: signed in as the operator (not a Demo tab), which language, and, once, for the device key (the same request
     * the iPhone app makes). The page is not changed. Answers are parked in a window variable and read back, because
     * evaluateJavascript does not wait for a promise.
     */
    private boolean noticeAsking;

    private void refreshIncidentNotice(boolean onScreen) {
        // One round at a time: quick resumes must not ask for several device keys.
        if (noticeAsking) return;
        noticeAsking = true;
        WebView webView = getBridge() == null ? null : getBridge().getWebView();
        if (webView == null) { noticeAsking = false; return; }
        String url = webView.getUrl();
        // Only Orbit's own page answers for who is signed in.
        if (url == null || !APP_LINK_HOST.equalsIgnoreCase(Uri.parse(url).getHost())) { noticeAsking = false; return; }
        android.content.Context app = getApplicationContext();
        boolean haveKey = OrbitLiveNotice.hasKey(app);
        // The WebView session may disappear when the process stops; that alone must not revoke background notifications.
        webView.evaluateJavascript("(function(){try{var s=window.sessionStorage;var demo=/^demo_[0-9a-f]{64}$/.test(String(s.getItem('orbit.demo.session')||''));"
            + "var t=s.getItem('orbit.operator.session');var h=t?{Authorization:'Bearer '+t}:{};var en=(document.documentElement.lang||'ar').indexOf('en')===0;"
            + "if(demo){window.__orbitLive='demo';return}"
            + "fetch('/api/auth/session',{headers:h,credentials:'same-origin'}).then(function(r){return r.json()}).then(function(a){"
            + "if(!a.authenticated){var x=false;try{x=localStorage.getItem('orbit.live.explicit-signout')==='1'}catch(e){};window.__orbitLive=x?'signed-out':'out';return}"
            + (haveKey || !onScreen ? "window.__orbitLive=en?'in-en':'in-ar';" :
               "return fetch('/api/push/live-device',{method:'POST',headers:h,credentials:'same-origin'}).then(function(r){return r.json()}).then(function(k){window.__orbitLive=(en?'in-en ':'in-ar ')+(k&&k.key||'')})")
            + "}).catch(function(){window.__orbitLive='unknown'})}catch(e){window.__orbitLive='unknown'}})()", null);
        webView.postDelayed(() -> webView.evaluateJavascript("(function(){var v=window.__orbitLive||'';delete window.__orbitLive;return v})()", (value) -> {
            noticeAsking = false;
            String answer = value == null ? "" : value.replace("\"", "");
            if (OrbitLiveLogic.shouldRevokeDeviceKey(answer)) {
                OrbitLiveNotice.signOut(app);
                webView.evaluateJavascript("(function(){try{localStorage.removeItem('orbit.live.explicit-signout')}catch(e){}})()", null);
                return;
            }
            if (answer.equals("out") || answer.equals("demo")) {
                return;
            }
            if (!answer.startsWith("in-")) return;
            boolean english = answer.startsWith("in-en");
            OrbitLiveNotice.setLanguage(app, english);
            String key = OrbitLiveLogic.keyFrom(answer);
            if (!key.isEmpty()) {
                OrbitLiveNotice.setKey(app, key, english);
                // Android 13+: asked once, only after a signed-in owner has something to be told about.
                if (Build.VERSION.SDK_INT >= 33
                    && ContextCompat.checkSelfPermission(this, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
                    && !getPreferences(MODE_PRIVATE).getBoolean("askedNotifications", false)) {
                    getPreferences(MODE_PRIVATE).edit().putBoolean("askedNotifications", true).apply();
                    ActivityCompat.requestPermissions(this, new String[] { Manifest.permission.POST_NOTIFICATIONS }, NOTIFICATIONS_REQUEST);
                }
            }
            if (OrbitLiveNotice.hasKey(app)) {
                OrbitLiveNotice.schedule(app);
                OrbitFcmService.registerCurrent(app);
                new Thread(() -> OrbitLiveNotice.refresh(app, false)).start();
            }
        }), 3000);
    }

    @Override
    public void onRequestPermissionsResult(int requestCode, String[] permissions, int[] grantResults) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults);
        if (requestCode == NOTIFICATIONS_REQUEST && grantResults.length > 0
            && grantResults[0] == PackageManager.PERMISSION_GRANTED) {
            OrbitFcmService.registerCurrent(getApplicationContext());
        }
    }

    @Override
    protected void onNewIntent(Intent intent) {
        super.onNewIntent(intent);
        openAppLink(intent);
    }

    /**
     * Mirrors the exclusions in apple-app-site-association for Android versions before 15,
     * which ignore the manifest's uri-relative-filter-group: such links go back to the browser.
     */
    static boolean staysInBrowser(Uri uri) {
        return false;
    }

    /** Loads a verified link (https://orbitq8.web.app/...) inside the app, like a universal link on iOS. */
    private void openAppLink(Intent intent) {
        if (intent == null || !Intent.ACTION_VIEW.equals(intent.getAction())) return;
        Uri uri = intent.getData();
        if (uri == null || !"https".equals(uri.getScheme()) || !APP_LINK_HOST.equalsIgnoreCase(uri.getHost())) return;
        // MainActivity is exported, so another app can send an explicit ACTION_VIEW for any URL on this
        // host (explicit intents skip the intent filter). Only the paths the manifest's App Links filter
        // claims open in the signed-in WebView; anything else goes to the browser.
        if (!AppLinkPaths.allows(uri.getPath(), uri.getPort()) || staysInBrowser(uri)) {
            openInBrowser(uri);
            return;
        }
        WebView webView = getBridge() == null ? null : getBridge().getWebView();
        if (webView != null) webView.post(() -> webView.loadUrl(uri.toString()));
    }

    private void openInBrowser(Uri uri) {
        Intent browser = new Intent(Intent.ACTION_VIEW, uri);
        browser.addCategory(Intent.CATEGORY_BROWSABLE);
        browser.setSelector(Intent.makeMainSelectorActivity(Intent.ACTION_MAIN, Intent.CATEGORY_APP_BROWSER));
        try {
            startActivity(browser);
        } catch (ActivityNotFoundException ignored) {
            // No browser installed: the app stays on its current page.
        }
    }
}
