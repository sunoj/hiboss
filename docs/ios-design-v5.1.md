# iOS design v5.1

v5.1 redesigns the iOS app's layout and visual style, with iPhone Duo as the primary target and the
regular iPhone drawn alongside it. The approved direction is **A · Instrument + Deck** on the canvas
"HiBoss iOS UI v5.1 — iPhone Duo" (private Claude Design artifact). The macOS app follows the same
direction in a later package. Tokens live in the iOS target (`ios/App/Theme/`, the asset catalog),
so iOS packages do not change the Mac app.

## Principles

- **Content gets the screen.** Each screen states the share of its height that holds the primary
  content. On a folded Duo (466 × 678 pt), a session thread with an open decision shows the full
  question and every option without scrolling, above a one-line composer.
- **Information has a priority.** Each element is primary (what the boss acts on), secondary (one
  quiet line beside it), on demand (behind a tap: host, agent id, start time, peers, signing), or
  removed (duplicates and headings that label the obvious).
- **One connection indicator.** A symbol with a title per state (Live, Connecting, Reconnecting,
  Offline), as a toolbar item: on the Duo's side rail when folded or unfolded in landscape, in the
  navigation bar otherwise. A stream catching up is one in-flow row at the end of its content,
  never an overlay.
- **System chrome stays system.** Toolbars and tab bars move to the Duo's side rail on their own;
  the app supplies items with both a title and a symbol, keeps text buttons to a minimum, and
  orders items Back or Close first (HIG › Designing for iPhone Duo › Vertical controls). The tab
  bar stays visible on pushed screens.

## Visual language

- True black ground; colour marks only priority (critical red, high amber, normal and low grey,
  always with the word) and connection status.
- A decision is a **ticket**: the priority word and glyph, the project line and the question,
  with the countdown and deadline in secondary text, then **equal keyed option tiles** (A, B, C), none pre-filled.
  The default line names the key and label and says that a timeout is not an approval.
- On one-column screens Today shows the decisions as a **deck**: the first ticket with the next
  ones peeking behind it, "1 of N", and one line naming the others with priority and countdown.
  The two-column layout lists every decision, so it has no deck.

## Layout

| Posture | Size (pt) | Layout |
|---|---|---|
| Duo folded | 466 × 678 | One column; toolbar and tab bar on the trailing side rail |
| Duo unfolded, landscape | 951 × 669 | Two columns (list, detail); controls for the list stay above it, the rest on the rail |
| Duo unfolded, portrait | about 669 × 951 | Horizontal bars (HIG); column count to confirm on device |
| iPhone | 393 × 852 | One column; standard navigation bar and floating tab bar |

- Two columns use the system split view, which adapts its columns to the fold.
- Every item opens in the detail column; list-level destinations (History, the Watching wall, Box
  collections, Settings pages) replace the list. The detail column selects the top item.
- Fold and unfold keep the selection, scroll position, drafts and open sheets.
- Sheets close with a symbol (xmark); a Done appears only with Cancel.

## Packages

Each package lands on its own branch and merges only when the app is coherent with it alone.
Geometry is asserted in UI tests (frames fully on screen and hittable), not just existence.

| # | Package | Change | Status |
|---|---|---|---|
| 0 | Device facts | A display diagnostics page (window size, size classes, safe-area insets, reserved regions) so the shell is designed from the device's real values | done (e77cf204, Settings › About › Display facts) |
| 1 | Ticket and thread | Palette tokens; the decision ticket with keyed tiles; the session thread with details behind the title, no headings or meta lines, the pinned ticket, an in-flow catch-up row and a one-line composer | done (501e18e7) |
| 2 | Today | Deck on one column; header with one summary line; checking row of the ticket's height; Watching and Working below | done (f32a1779) |
| 3 | Shell | System split view; detail-column selection; rail toolbar items; one connection indicator; sheet close symbol; tab bar kept on push | system split on wide windows; unfolded Duo geometry awaits device verification |
| 4 | Sessions and History | Lists, search, History replacing the list column | open |
| 5 | Watching, Box, Progress, Settings | From the phase 2 boards | partly done: Settings (215563ee); Watching, Box and Progress still at v5 layouts |
| 6 | Live Activity | The ticket's language on the lock screen and the Dynamic Island, including the Duo's limited-width circle | open |
| 7 | macOS | The same direction on the Mac, after its own boards | out of scope for iOS v5.1 |
