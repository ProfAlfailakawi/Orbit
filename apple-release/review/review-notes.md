# ملاحظات المراجعة — أوربت (Orbit Systems Monitor)

## App Review notes (EN) — also pasted into App Store Connect

Orbit is a native iOS shell (Capacitor) around our production service https://orbitq8.web.app. It is a monitoring dashboard that checks the health of the owner's own websites and code repositories and sends alerts. The real service is protected by a private operator passkey, so there is NO account to sign up for and nothing to buy.

HOW TO REVIEW (no account needed):
1. Open the app. On the login screen, in the field «رمز الدخول» (access code), type this code exactly: <REVIEW-CODE — kept in Google Secret Manager secret ORBIT_REVIEW_DEMO_CODE (project orbit-one-orbit-2026) and in the owner's Drive; paste it here only in App Store Connect, never commit it>
2. Tap «دخول». The app opens an isolated DEMO with synthetic data only (a banner says «وضع تجريبي»). Nothing real is reachable from it.
3. Try: the platform list and status cards, tap a platform for its details and incident explanation, tap «تحديث» (refresh), and add a sample platform with a name. Tap «خروج» to leave the demo.

No account and no registration: operator access is by a private passkey; there is no self-service account creation, so there is no account-deletion flow to review. The demo stores nothing and is erased automatically after 30 minutes.

Native features: offline detection with banner and automatic recovery, pull-to-refresh, swipe-back navigation, resume at the last page and iPad multitasking.
Payments: none. Third-party analytics/ads: none. Privacy policy: https://orbitq8.web.app/privacy-policy.html

- حساب التجربة: رمز الدخول أعلاه يفتح العرض التجريبي المعزول (بيانات وهمية فقط).
- المدفوعات: لا يوجد.
- مخاطر المراجعة: 4.2/3.2 (أداة لجمهور محدود) — العلاج: عرض تجريبي كامل ومعزول يرى منه المراجع وظائف التطبيق.
- في التحديثات القادمة: انسخ هذه الملاحظات كما هي (الرمز ثابت).
