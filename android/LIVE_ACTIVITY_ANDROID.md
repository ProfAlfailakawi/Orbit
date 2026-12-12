# Android live notification — Orbit

The existing incident card is one ongoing notification. The app reads `/api/live/status` on open/close and through its 30-minute `JobService`; Doze can delay a read. An outage is an ambient event, so this notice remains ordinary even on Android 16. The status text contains counts and elapsed time. The secure lock screen uses the fixed public text “تحديث التطبيق” / “App update”; it contains no program name or incident detail.

`LiveKit` is linked and verified byte-for-byte against Order's source, but native FCM registration and server start/update/end are not connected. No real FCM delivery or Android device rendering was tested. Rolling back the app restores the prior notification; no server change is included in this PR.

Android 16 eligibility checked 2026-12-12: https://developer.android.com/develop/ui/views/notifications/live-update

An active incident notice expires 60 minutes after its last good reading, rather than leaving an old count indefinitely.
