# ORBIT — حالة الإنتاج والنشر

## الحالة الحالية

- المشروع المستقل: `orbit-one-orbit-2026`، منفصل عن NAHJ.
- رابط التطبيق المنشور: [https://orbitq8.web.app](https://orbitq8.web.app). اسم `orbit-one.web.app` غير متاح.
- Firebase Hosting يقدّم واجهة React/Vite ويوجّه `/api/**` إلى خدمة Express على Cloud Run: `orbit-api` في `me-central1`.
- بعد كل نشر، تقارن الصفحات المفتوحة بصمة البناء من endpoint غير مخزن مؤقتاً كل دقيقتين، وعند العودة إلى التبويب. تعيد تحميل نفسها تلقائياً عند اكتشاف إصدار أحدث، وتؤجل ذلك إذا كان هناك حوار مفتوح أو حقل قيد التحرير؛ لا حاجة إلى تحديث يدوي أو مسح ذاكرة المتصفح.
- Cloud Run يعمل بـ`min-instances=0` و`max-instances=1`. الحالة الدائمة والجلسات وقفل المزامنة وبيانات المستودعات محفوظة في Firestore.
- تم التحقق من HTTPS، وواجهة الصحة، والدخول والخروج، واستمرار الجلسة، وإضافة مستودع ORBIT ومزامنته فعلياً مع GitHub. ظهرت الحالة `Live` وآخر Commit وحالة Actions من GitHub API.
- قراءة المستودعات العامة تعمل بلا رمز. يمكن إضافة `GITHUB_READ_ONLY_TOKEN` لاحقاً للمستودعات الخاصة بصلاحيات قراءة Contents وActions فقط.
- لا ينفذ ORBIT أي Push أو Merge أو تعديل للمستودعات المراقبة.

## المراقبة المجدولة

يفحص GitHub Actions مواقع البرامج كل خمس دقائق على runner قياسي مجاني لأن مستودع Orbit عام. يجلب الـ runner عناوين المواقع من endpoint محمي، ويفحصها بنفس قواعد الزيارة الآمنة، ثم يرسل النتائج إلى Orbit عبر OIDC. لا نستخدم Cloud Scheduler لفحص المواقع، ولا يحمّل Cloud Run صفحات المواقع في الفحص الدوري. يعمل `.github/workflows/orbit-monitor.yml` شهرياً، والزائر بالمتصفح `.github/workflows/orbit-visitor.yml` أسبوعياً يوم الأحد. تشغيل مراقبة المواقع لا يعتمد على فتح التطبيق أو لوحة التحكم.

يحتفظ الخادم بقفل Firestore وشرط 72 ساعة بين الفحوص الناجحة؛ لذلك يُنفذ فحص GitHub الفعلي كل ثلاثة أيام تقريباً، ويُتخطى التشغيل المجدول عندما لا يحين موعده. إذا تعذر الفحص لا يسجل نجاحاً، ويُعاد في التشغيل المجدول التالي أو عند فتح اللوحة أو الضغط على «تحديث». توجد أيضاً مزامنة يدوية من زر اللوحة. GitHub يذكر أن أحداث الجدولة قد تتأخر أحياناً عند ضغط الخدمة؛ لذلك هذا رصد دوري وليس مراقبة لحظية.

تبقى وظيفة Cloud Scheduler الموجودة `orbit-github-sync` لمزامنة GitHub يوم الاثنين الساعة 06:00 بتوقيت الكويت. يحافظ `scripts/configure-scheduler.sh` على هذه الوظيفة وحدها؛ لا ينشئ مجدولاً لفحص المواقع. يظل فحص GitHub الكامل محدوداً بقفل Firestore إلى مرة كل 72 ساعة.

## تسجيل الدخول والجلسة

- مفتاح `ORBIT_OPERATOR_PASSKEY` مخزن في Secret Manager ولا يصل إلى المتصفح.
- الجلسة عشوائية، صالحة 8 ساعات، ويُحفظ digest الرمز وموعد الانتهاء في Firestore حتى تبقى صالحة بعد إعادة تشغيل Cloud Run.
- Firebase Hosting يزيل الكوكيز عادة عند تمرير الطلبات إلى Cloud Run. لذلك تعيد استجابة الدخول رمز الجلسة إلى الواجهة، تحفظه في `sessionStorage`، وترسله في ترويسة `Authorization`. يبقى الكوكي الآمن `HttpOnly` متاحاً للاتصال المباشر بـCloud Run. الطلبات المعدلة تتحقق من Origin.
- لأن رمز جلسة Hosting موجود في `sessionStorage`، ينبغي حماية الواجهة من XSS وعدم إدخال HTML غير موثوق.

## التكلفة والحدود

- مشروع Google Cloud مربوط بحساب فوترة منفصل `My Billing Account 1` (`01FBE0-42DCB4-1AA803`) بموافقتك.
- يوجد حد إنفاق فعلي شهري لخدمة Cloud Run بقيمة **2 USD**، وتنبيهات عند 50% و80% و100%. يوجد كذلك تنبيه حساب عام عند **5 USD**، لكنه تنبيه وليس سقفاً.
- سقف Cloud Run لا يوقف Firestore أو Secret Manager أو Firebase أو الخدمات الأخرى، وقد يحدث تأخر في تقدير الإنفاق أو كلفة لطلبات بدأت قبل تطبيق السقف. لا أضمن أن المشروع مجاني بالكامل.
- GitHub Actions القياسي مجاني للمستودعات العامة وفق [توثيق GitHub](https://docs.github.com/en/actions/concepts/billing-and-usage)، ويمكن تأخير الأحداث المجدولة عند ضغط GitHub وفق [دليل الاستكشاف](https://docs.github.com/en/actions/how-tos/troubleshoot-workflows). يستخدم الفحص الدوري هذا الـ runner المجاني، ولا يضيف مجدول مواقع مدفوعاً.
- إرسال FCM لا يفرض رسماً لكل إشعار وفق [صفحة Firebase Cloud Messaging](https://firebase.google.com/products/cloud-messaging). يظل Orbit يستخدم APNs وFCM الموجودين بالفعل، ولا يضيف مزود إشعارات مدفوعاً. خدمات Cloud Run وFirestore الحالية ما زالت ضمن مشروع فوترة وحسابها يتبع الاستهلاك والحصص؛ هذا التغيير لا يضمن أن فاتورة المشروع كله صفر.

## إعداد GitHub Actions وWIF

الإعداد الحالي يتطلب هذه القيم في إعدادات مستودع `ProfAlfailakawi/Orbit`:

- Secrets: `GCP_WIF_PROVIDER` و`GCP_DEPLOY_SERVICE_ACCOUNT`.
- Variables: `GCP_PROJECT_ID` و`ORBIT_SCHEDULER_SERVICE_ACCOUNT` و`ORBIT_RUNTIME_SERVICE_ACCOUNT` و`FIREBASE_DATABASE_ID`.

مزود WIF يسمح بفرع `main` للمستودع نفسه فقط. حساب النشر يستطيع إصدار رمز قصير الأجل لهوية خدمة المراقبة، وحساب خدمة المراقبة يملك `roles/run.invoker` على خدمة `orbit-api`. لا تستخدم مفاتيح JSON طويلة العمر.

عند الانتقال إلى مستودعات خاصة، أضف سر `GITHUB_READ_ONLY_TOKEN` في Secret Manager بصلاحيات Contents: Read-only وActions: Read-only للمستودعات المعنية فقط، ثم أعد تشغيل Workflow النشر. لا تضعه في `VITE_*` أو مخرجات Workflow.

## النشر والتراجع

Workflow **Deploy ORBIT production** يفحص `npm ci` و`npm run check` أولاً، ثم ينشر Cloud Run وبعد نجاح فحص `/healthz/` ينشر Firebase Hosting. المصادقة إلى Google تتم عبر WIF. عند فشل Backend يعيد المرور إلى آخر revision معروف، وعند فشل فحص Hosting يحاول استعادة آخر release.

لإعادة النشر: افتح GitHub Actions، اختر **Deploy ORBIT production**، ثم **Run workflow** على `main`. لا يملك Workflow صلاحية كتابة في المستودعات المراقبة.

## الأوامر المحلية

```bash
npm ci
npm run check
bash -n scripts/configure-scheduler.sh
```

إعداد Firebase وCloud Run الحالي موجود في `firebase.json` و`Dockerfile` و`.github/workflows/deploy-production.yml`. لتحديث وظيفة مزامنة GitHub الموجودة، استخدم `scripts/configure-scheduler.sh` بعد ضبط `PROJECT_ID` و`REGION` و`SERVICE_ACCOUNT` و`SERVICE_URL`. يضبط السكربت هذه الوظيفة وحدها على الاثنين 06:00 بتوقيت الكويت ما لم يُمرّر `SCHEDULE_CRON` صراحةً. مراقبة المواقع تعمل عبر `orbit-watch.yml` في GitHub Actions.
