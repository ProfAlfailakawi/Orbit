/**
 * Status lines and failed actions as a person reads them: one short Arabic sentence, with the raw technical text kept aside for
 * «التفاصيل». The raw text is never changed or dropped: the report pasted into Claude is still built from the original lines.
 */
export interface Plain { plain: string; detail: string | null }

const ARABIC = /[؀-ۿ]/;
// An error class (`TypeError`, `FirebaseError: …`) or a run of four Latin words: an engine's sentence, not a product name or a status code.
const ENGINE_TEXT = /[A-Za-z]*(?:Error|Exception)\b|(?:[A-Za-z][A-Za-z'’]*[ ]+){3}[A-Za-z]{2,}/;
// The visitor count a sensor finding ends with, and the revision a server-log line names.
const SERVER_LOG = /^(خطأ في سجلات الخادم|خطأ عابر في سجلات الخادم|نسخة لا تخدم الزوار سجّلت خطأ):/;
const VISITORS = /\((?:زائر واحد|زائران|\d+ (?:زائر|زوار|زوّار|زائرًا|زائراً))\)\s*$/;

function plainPart(part: string): string {
  const log = SERVER_LOG.exec(part);
  if (log) return log[1];
  if (!ENGINE_TEXT.test(part)) return part;
  // Keep the Arabic lead («فشل الاتصال …», «خطأ برمجي في الصفحة») and drop what the engine said after the colon.
  const lead = part.split(':')[0].trim();
  const visitors = VISITORS.exec(part)?.[0].trim();
  const head = lead !== part && ARABIC.test(lead) && !ENGINE_TEXT.test(lead) ? lead : 'خطأ تقني';
  return visitors ? `${head} ${visitors}` : head;
}

/** A status line; several findings are joined with « · ». */
export function plainStatus(text: string): Plain {
  const plain = [...new Set(text.split(' · ').map(plainPart))].join(' · ');
  return plain === text ? { plain, detail: null } : { plain, detail: text };
}

/** A caught failure: ORBIT's own Arabic sentence is shown as it is; anything else becomes the fallback with the raw text aside. */
export function plainFailure(error: unknown, fallback: string): Plain {
  const raw = (error instanceof Error ? error.message : typeof error === 'string' ? error : '').trim();
  if (raw && ARABIC.test(raw) && !ENGINE_TEXT.test(raw)) return { plain: raw, detail: null };
  return { plain: fallback, detail: raw || null };
}
