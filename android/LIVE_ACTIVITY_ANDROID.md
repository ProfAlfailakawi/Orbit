# Android live notification — Orbit

The existing incident card is one ongoing notification. The app reads `/api/live/status` on open/close and through its 30-minute `JobService`; Doze can delay a read. An outage is an ambient event, so this notice remains ordinary even on Android 16. The status text contains counts and elapsed time. The secure lock screen uses the fixed public text “تحديث التطبيق” / “App update”; it contains no program name or incident detail.

`LiveKit` is linked and verified byte-for-byte against Order's source. The Android app now registers an FCM token under its existing bearer device key after notification permission. The existing server watch sends numeric, data-only start/update/end messages to that device. The service applies a recent message without opening the WebView, honours the hidden incident and removes the notice on end. Server code must deploy before the Android build; sending is off by default until `ORBIT_ANDROID_LIVE_FCM=1` is set. Disable that flag and ship the previous Android build to roll back. CI builds have no `google-services.json`; the release build must inject the file stored outside GitHub. An Android 16 emulator test with synthetic numeric data verified one private notice, generic public version, end, and hide. Real FCM delivery, Doze, and Android device rendering across light/dark and RTL have not been tested.

Android 16 eligibility checked 2026-12-12: https://developer.android.com/develop/ui/views/notifications/live-update

An active incident notice expires 60 minutes after its last good reading, rather than leaving an old count indefinitely.
