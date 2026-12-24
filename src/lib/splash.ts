/* الافتتاحية مرسومة في index.html قبل أي حزمة. تنصرف حين تظهر أول شاشة حقيقية لا حين تظهر «لحظة»:
   أي شاشة انتظار تحمل data-splash-hold تُبقيها، فلا يرى الداخل سطر تحميل خامًا بينهما.
   الحدّ الأدنى من لحظة فتح الصفحة (لا من وصول الحزمة) فلا تُطيل على من انتظر الشبكة، والأقصى ثماني ثوانٍ. */
const MIN_MS = 700;
const MAX_MS = 8000;

export function releaseSplash(): void {
  const splash = document.getElementById('splash');
  const root = document.getElementById('root');
  if (!splash || !root) return;
  let leaving = false;
  const leave = () => {
    watch.disconnect();
    window.clearTimeout(limit);
    splash.classList.add('out');
    window.setTimeout(() => splash.remove(), 520);
  };
  const check = () => {
    if (leaving || root.childElementCount === 0 || root.querySelector('[data-splash-hold]')) return;
    leaving = true;
    window.setTimeout(leave, Math.max(0, MIN_MS - performance.now()));
  };
  const watch = new MutationObserver(check);
  const limit = window.setTimeout(leave, MAX_MS);
  watch.observe(root, { childList: true, subtree: true });
  check();
}
