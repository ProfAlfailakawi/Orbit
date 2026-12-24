/* الافتتاحية أول ما يُرسم: ملفات التنسيق في <head> توقف أول رسم حتى تصل، فتبقى الشاشة بيضاء على الاتصال البطيء.
   تُنقل هنا إلى ما بعد العلامة <!-- /splash --> في index.html: المتصفح يرسم الافتتاحية من الصفحة نفسها فورًا،
   والتطبيق (وحدة مؤجّلة) ينتظر التنسيق كما كان، فلا يظهر شيء بلا تنسيق. */
const MARK = '<!-- /splash -->';

/** @param {string} html */
export function moveStylesAfterSplash(html) {
  if (html.split(MARK).length !== 2) throw new Error(`index.html must hold ${MARK} exactly once`);
  /** @type {string[]} */
  const links = [];
  const rest = html.replace(/[ \t]*<link\b[^>]*\brel="stylesheet"[^>]*>\n?/g, (tag, at) => {
    if (at > html.indexOf(MARK)) return tag;
    links.push(tag.trim());
    return '';
  });
  return rest.replace(MARK, () => [MARK, ...links].join('\n    '));
}

/** @returns {import('vite').Plugin} */
export function splashFirst() {
  return { name: 'splash-first', transformIndexHtml: { order: 'post', handler: moveStylesAfterSplash } };
}
