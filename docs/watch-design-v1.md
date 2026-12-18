# HiBoss on Apple Watch — v1 design and build plan

Goal: answer a decision from the wrist. The visual spec is the private Claude Design canvas
"HiBoss Apple Watch" (seven pages: Notifications, App, Forms, Glance, Gestures, Stress, Architecture).

## Decisions

| Topic | Decision |
|---|---|
| Answer path | The Watch app hands the answer to the iPhone over WatchConnectivity. The iPhone submits it through `DecisionReplyGate`, signed with its existing Secure Enclave key. No server, CLI or agent change. |
| Confirmation | Every answer is two taps: choose an option, then Send. A notification option button opens the Watch app on the confirm sheet. |
| Gestures | Double Tap and the Action button never send an answer. No `handGestureShortcut(.primaryAction)`. |
| Default option | Shown as "Default 'X' at 14:32 if unanswered"; after expiry "taken automatically · not an answer from the boss". Never styled as an approval. |
| Offline | No queued answers. With the iPhone unreachable, options show as unavailable with the reason. |
| Private mode | A decision push in private mode offers only Open (today's Reply… is dropped for decisions). |
| Forms | Item review with up to 6 items is answered on the Watch; a ranking with `topK = 1` is a plain choice; other rankings and panel questionnaires continue on the iPhone. |
| Live Activity | The Watch shows a `.small` layout without answer buttons. |

Limits the design follows: 1–5 options per ask (`MAX_MESSAGE_OPTIONS`, `MAX_CHOICES`), no cap on
option label length (labels wrap, never truncate), deadlines 60 s–24 h, asks without a deadline
expire after a day. A plain ask is never withdrawn; it closes as replied or expired.

## Packages, in build order

1. **W1 — Bridge (iPhone).** A `WatchBridge` owning `WCSession`:
   - publishes a `WatchDecisionSnapshot` (open decisions: id, title, Markdown excerpt, options,
     default, deadline, priority, origin, form kind) with `updateApplicationContext` whenever the
     inbox's open decisions change;
   - answers `submit` messages `{requestId, messageId, choice}` by calling `DecisionReplyGate` and
     replying with the outcome (sent, already answered and by which device, expired, failed);
     a repeated `requestId` returns the first outcome.
   Snapshot and message types live in a small shared source folder compiled into the iOS app and
   the Watch app (HibossKit stays macOS/iOS).
2. **W2 — Watch app.** watchOS 26 SwiftUI target: queue, detail (Digital Crown scroll), confirm
   sheet, sending, answered, failed with retry, closed (expired / session ended / answered on
   another device), iPhone unreachable, empty, Always On.
3. **W3 — Notifications.** The Watch app's notification scene for `HIBOSS_OPTIONS`: real labels for
   1–3 options, one "Choose from N options" button for 4–5, each opening the confirm sheet. Server
   and iOS: a private decision category with only Open.
4. **W4 — Glance.** WidgetKit complications (inline, rectangular, circular) and a Smart Stack card
   from the Watch's latest snapshot; `.small` supplemental family for `DecisionLiveActivity`.
5. **W5 — Forms.** Item review on the Watch; hand-off (`NSUserActivity`) for the rest.

W1 and W2 together are the first shippable slice: answering from the Watch app.

### As built (W1 + W2)

- The Watch also asks for a fresh list (`refresh`), which wakes an iPhone app that is not
  running; the iPhone answers from `fetchRequiredInputs` without the inbox. Every snapshot
  carries its time and the queue shows its age. The iPhone republishes once its session activates.
- An answer's fate is never guessed. A message that never reached the iPhone is "Not sent"; a
  lost reply is "Not confirmed", and "Check again" resends the same request, which the iPhone
  answers at most once. When the decision is already closed the iPhone reads the message and
  reports the recorded answer and device, an automatic default (never shown as the boss's
  answer), or an unanswered expiry.
- Locked iPhone: the signing key and the keychain items are `AfterFirstUnlockThisDeviceOnly`
  with no user-presence flag, so the iPhone signs while locked after its first unlock.
- A tapped notification opens the Watch app on that message. An open decision shows its
  options; any other message shows its whole text, which the iPhone loads with `fetchMessage`
  (a `message` request). Until it arrives the Watch shows the push's message snapshot, or the
  notification's shortened text, marked as partial when the iPhone is out of reach. The
  notification's Approve button opens the confirm sheet on the first option and never sends.
- Tapping a decision Live Activity in the Smart Stack opens the Watch app
  (`WKSupportsLiveActivityLaunchAttributeTypes` = `DecisionActivityAttributes`) instead of the
  system's "Open on iPhone" view. watchOS does not document how it names the tapped activity:
  the app opens that decision when it receives the `hiboss://message?id=` link, and otherwise
  shows the queue. It logs what arrives (subsystem `ai.hiboss.app.watchkitapp`, category `Open`).
- Not built yet: Reply… (typed answers), Open on iPhone (hand-off), and the Always On
  "Raise wrist to read" hiding. Until W3, the notification keeps the iPhone's Approve/Reject
  buttons.

## Verification

- Unit tests: snapshot encoding round trip, bridge deduplication by `requestId`, outcome mapping,
  the default-option wording.
- Watch screens: previews rendered at 41, 46 and 49 mm, light text sizes and the largest size,
  compared with the canvas.
- Device check on a paired Watch: answer from the app and from a notification, iPhone locked and
  in the background, iPhone out of range.
- `ios/scripts/watch-shots.sh` captures the demo screens; `ios/scripts/watch-pair-smoke.sh` runs
  both apps on a paired simulator. On simulators a directly installed Watch app is not
  registered as the iPhone's companion (`isWatchAppInstalled` stays false), so the round trip
  is accepted on a real paired Watch through TestFlight.
