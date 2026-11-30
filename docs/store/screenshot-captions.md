# Screenshot set (Release A): caption proposals

Proposals only: no screenshots are taken yet. One caption per screen, in
story order (set up → nudge → focus → week → plans change). Each has a
headline (short, on the image; keep ≤ 30 characters so it fits on a small
phone) and an optional sub-line. All copy is checked against the app's own
strings (local main d94aea2); keep the screenshots consistent with it.

Rules for the set:

- Centred on finishing one goal. No paid plan or AI shown as available.
  Don't capture the "Coming with Pro" card at the bottom of the last setup
  step, or crop above it.
- No streak, XP, level or "missed"/"failed" wording (the app has none on
  these screens).
- Use a test account with a made-up goal (e.g. "Finish the first draft of
  my novel", the setup's own hint). No real names, emails or personal
  goals. Status bar: a clean time, full battery, no personal notifications.
- Ads: none of these five screens shows ads (ads only appear between the
  habits on Today and on a habit's details), so the set is honest without
  ad frames. The listing text says the free version has ads.
- Same order and captions on Play and the App Store.

| # | Screen | How to get it | Headline | Sub-line |
|---|---|---|---|---|
| 1 | **Wizard result**: the setup's last step, "Your first week" (booked sessions, "Start with" the first step, the "Two reminders per block" card) | New test account → guided setup (`/welcome`) → reach step 7. Crop above the Pro card | **Leave with your week booked** | A few questions, a goal, first steps and time that fits your days. |
| 2 | **Start reminder**: the notification at a block's start, expanded to show the **Start focus** action | A block starting in a few minutes; lock screen or pulled-down shade. Title like "Draft chapter starts now", body "Novel, 09:00. Start when you are ready." | **A nudge, then one tap to start** | 15 minutes before, and a Start focus button when it begins. |
| 3 | **Focus timer**: `/focus` running, countdown and "Until HH:mm" | Tap Start focus on the reminder (or on Today's next block). Optionally pair it with the Focus home-screen widget | **Focus on one block** | The timer keeps going even if you close the app. |
| 4 | **Week view**: Week tab, the work week with the goal's blocks coloured, a 🚩 deadline | Week tab (default Work split view) on a week with a few blocks booked | **Your goal, in your week** | Every block in one view, clashes never allowed. |
| 5 | **Missed-block sheet**: "Plans change. What would help with this block now?" with Move it / Do 10 minutes now / Let it go | Let a short test block pass without starting it, then reopen the app | **Plans change. That's fine.** | Move it, do 10 minutes now, or let it go. |

Alternatives (pick one per screen if the first reads badly in the frame):

1. "Set up a goal in minutes" / "From goal to booked week"
2. "Reminded before, ready at the start"
3. "One block, full focus" / "A calm timer for each block"
4. "See the week you planned"
5. "No guilt, just a next step"

## Notes for whoever takes them

- Release A flags are on by default, so a plain debug or release build
  shows every screen above; `FF_PAYWALL` / `FF_AI` stay off.
- Screen 2 on Android needs notifications allowed; for an on-time reminder
  also "Alarms & reminders". On iOS, long-press the notification to show
  the action.
- Screen 5 only appears for a block that ended without an attended mark
  and without a focus session, once per session per device; use a fresh
  test block each time.
- Capture sizes: Play phone screenshots (16:9 or 9:16, 320–3840 px); App
  Store 6.9" (1320×2868) and 6.5" (1284×2778) sets.
- Delete the test project afterwards through the app.
