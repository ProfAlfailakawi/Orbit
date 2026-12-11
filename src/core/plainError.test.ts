import test from 'node:test';
import assert from 'node:assert/strict';
import { plainFailure, plainStatus } from './plainError.ts';

test('ordinary Arabic statuses pass through, with product names and status codes', () => {
  for (const text of ['يعمل', 'اختبارات GitHub الأخيرة فشلت · آخر نشر لم ينجح', 'الصفحة الرئيسية ترجع خطأ (HTTP 404)', 'ملف التطبيق index-a1b2.js لا يُحمَّل (HTTP 404)']) {
    assert.deepEqual(plainStatus(text), { plain: text, detail: null });
  }
});

test('server log lines keep their Arabic meaning and move the raw line aside', () => {
  const raw = 'خطأ في سجلات الخادم: TypeError: Cannot read properties of undefined (6 مرات خلال نصف ساعة) [النسخة api-00042]';
  assert.deepEqual(plainStatus(raw), { plain: 'خطأ في سجلات الخادم', detail: raw });
});

test('an engine sentence after an Arabic label is moved aside, and the visitor count stays', () => {
  const raw = 'خطأ برمجي: Cannot read properties of null (زائران)';
  assert.equal(plainStatus(raw).plain, 'خطأ برمجي (زائران)');
  assert.equal(plainStatus(raw).detail, raw);
  assert.equal(plainStatus('GitHub repository API returned HTTP 500').plain, 'خطأ تقني');
});

test('a failed action shows Arabic only', () => {
  assert.deepEqual(plainFailure(new Error('اكتب اسم البرنامج أولاً.'), 'x'), { plain: 'اكتب اسم البرنامج أولاً.', detail: null });
  assert.deepEqual(plainFailure(new TypeError('Failed to fetch'), 'تعذر إضافة البرنامج.'), { plain: 'تعذر إضافة البرنامج.', detail: 'Failed to fetch' });
  assert.deepEqual(plainFailure('Origin rejected', 'تعذر الدخول.'), { plain: 'تعذر الدخول.', detail: 'Origin rejected' });
  assert.deepEqual(plainFailure(undefined, 'تعذر.'), { plain: 'تعذر.', detail: null });
});
