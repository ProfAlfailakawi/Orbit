/**
 * Reviewer demo access for Apple App Review (and the owner's own tour).
 *
 * There is NO visible demo button in the app. The isolated demo sandbox opens
 * when the reserved access code is typed in the login field («رمز الدخول»)
 * and the normal «دخول» button is tapped.
 *
 * The code itself is NOT in the repository. The server reads it from the
 * ORBIT_REVIEW_DEMO_CODE environment variable (Cloud Run secret of the same
 * name in Secret Manager); the browser only sends what was typed and the
 * server decides. If the variable is unset the demo cannot be entered.
 * The code is documented only in the App Review notes kept on Google Drive.
 *
 * It is not a credential: it opens the isolated sandbox (synthetic data only,
 * nothing real is reachable — see src/server/demoSandbox.ts).
 */

/** Case/space-insensitive on purpose: iOS capitalises the first letter of text fields. */
export function normalizeReviewDemoCandidate(value: unknown): string {
  return String(value ?? '').replace(/\s+/g, '').toLowerCase();
}

/** Shape only (no secret): lets the login form decide whether to ask the server about the demo first. */
export function looksLikeReviewDemoCode(value: unknown): boolean {
  return typeof value === 'string' && /^[a-z0-9]{10,40}$/.test(normalizeReviewDemoCandidate(value));
}

/** The server-side code, or '' when the demo entry is not configured. */
export function configuredReviewDemoCode(env: NodeJS.ProcessEnv = process.env): string {
  return normalizeReviewDemoCandidate(env.ORBIT_REVIEW_DEMO_CODE);
}

/** True only for exactly the configured code. Length is checked first, then every char (no early exit on mismatch). */
export function isReviewDemoAccessCode(value: unknown, expected: string = configuredReviewDemoCode()): boolean {
  // Strings only: String([code]) / String({toString}) coercions must never match.
  if (typeof value !== 'string' || expected.length < 10) return false;
  const a = normalizeReviewDemoCandidate(value);
  const b = normalizeReviewDemoCandidate(expected);
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < b.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}
