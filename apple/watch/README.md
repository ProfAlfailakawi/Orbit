# Orbit on the Apple Watch

Phase 8 of the family's watch work (spec §6.8, level ب): watch faces, a Smart Stack card and one simple screen. The
operator (Orbit's only role) sees whether all of his programs are running. When a program stops, the watch taps once.
When every program is back, it taps again. Nothing else taps.

Not built or run here: this repository has no Xcode or Swift toolchain. The targets need the owner's Xcode build and a
run on his Apple Watch. The logic is unit-tested in `apple/NativeTests`, which CI runs on macOS.

## Data flow

```
the page's reading (OData) ──► OrbitNative.publishSystem ──► OrbitWatchLink.readingChanged
                                                             │  counts, names, three moments
                                                             ▼
                                     OrbitWristBuilder.snapshot ──► WatchSnapshot (shared kit)
                                                             │  WatchKitPhoneLink: application context,
                                                             │  complication transfer only when the face changes
                                                             ▼
                      watch: WatchReceiver ──► WatchVault (keychain) ──► app screen, faces, Smart Stack, taps
```

- The iPhone sends only fresh readings of the signed-in page. It never sends the offline cache, a failed reading or the demo.
- After a relaunch, before the page answers, the briefing the widgets keep stands in (at most three names).
- Signing out, or switching to another account, sends «signed out» and forgets the open incident.
- The watch makes no network call and has no sign-in. It shows only what the iPhone sent.

## Targets (apple/ios/App/App.xcodeproj)

| Target | Bundle id | Sources |
| --- | --- | --- |
| OrbitWatch (watchOS 11) | com.dralfailakawi.orbit.watchkitapp | `App/`, `Shared/`, `Common/`, the kit's `Core/` and `Views/` |
| OrbitWatchWidgets | com.dralfailakawi.orbit.watchkitapp.widgets | `Widgets/`, `Shared/`, `Common/`, the kit's `Core/` (without the link and the haptic player) and its theme |
| App (iPhone) | unchanged | adds `OrbitWatchLink.swift`, `Shared/OrbitWrist.swift`, the kit's `WatchKitSnapshot.swift` and `WatchKitLink.swift` |

The watch app and its widgets share the keychain group `$(AppIdentifierPrefix)com.dralfailakawi.orbit.watch`.
`apple/WatchKit` is the family's shared kit. It must stay byte-identical to schedule-kw's copy
(`node apple/WatchKit/verify.mjs`).

## What the wrist shows

All of it is a fixed word or a number, except one thing: a program's own name, taken from the operator's own list on
his iPhone and clipped by the kit. No account, email, link, cookie, token, error text or server sentence crosses to the watch.

- **Screen:** level symbol, count, headline, «X من Y تعمل», «منذ أول رصد · 14 د», «فُحص 09:05», «قراءة قديمة», the down and
  slow names (6, then «و N غيرها على الآيفون»), «افحص الآن على الآيفون», «برامجك على الآيفون».
- **Faces** (circular, corner, inline, rectangular): a dot and the number down, or the headline. Program names never
  appear on a face.
- **Smart Stack:** the rectangular card. It rises while a program is down and for half an hour after recovery.
- **States:** «افتح أوربت على الآيفون» (nothing yet), «سجّل الدخول من تطبيق الآيفون» (signed out), «لا قراءة حديثة» with
  «آخر تحديث …» (a reading older than 12 hours).
- Under an iPhone Focus that hides program names (`OrbitFocus.hideNames`), only counts cross, and the screen says
  «الأسماء مخفية في وضع التركيز».

The headline and the «X من Y تعمل» line use the Lock Screen card's own words (`OrbitLivePhrase`, `OrbitFocus.countsHeadline`).
A test checks that they match.

## Haptics

| When | Kind | Why |
| --- | --- | --- |
| The first reading that shows a program down, within 30 minutes of the iPhone seeing it | `call` | An outage is the one thing worth a tap |
| The first reading that shows every program back, within 30 minutes | `done` | Closes the incident |

- Each incident taps once. Its id is `orbit.down.<minute>` or `orbit.up.<minute>`, and the kit's ledger remembers it.
- A warning never taps. A refresh never taps. An old reading never taps.
- Quiet hours (22:00 to 07:00) and the system's Focus silence taps.
- The only call to `WKInterfaceDevice` is the kit's `WatchKitHaptic.play`.

## «افحص الآن» from the wrist

The watch has no network. The button, and the Action button on an Apple Watch Ultra (`CheckOnPhoneIntent`), offer the
iPhone a Handoff with the route `check`. The iPhone's own «افحص الآن» then runs. Asking the iPhone directly, with no
Handoff, would need a change to the shared kit's message handling (not done here).

## Waits on the owner's decision

- §9 #6, quiet hours: `OrbitWristCues.quietHours` is `.standard` (22:00 to 07:00), the family's default. An outage at
  night does not tap. The Smart Stack and the faces still show it.

## Not built (no data on the iPhone)

- The nearest certificate, domain or key expiry: the server knows these dates, but the page does not publish them.
- A running deploy stage: there is no event source for it (see `apple/LIVE_ACTIVITY.md`).
- A silent push straight to the watch (§4.5): the watch takes only what the iPhone sends.
