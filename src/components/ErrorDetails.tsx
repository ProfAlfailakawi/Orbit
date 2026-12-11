/** «التفاصيل»: the raw technical text behind a short Arabic sentence, closed until asked for, selectable for copying. */
export function ErrorDetails({ detail }: { detail: string | null | undefined }) {
  if (!detail) return null;
  return (
    <details className="raw">
      <summary>التفاصيل</summary>
      <pre dir="auto">{detail}</pre>
    </details>
  );
}
