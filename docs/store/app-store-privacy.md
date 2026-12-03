# App Store: App Privacy ("nutrition label") answers

App Store Connect → the app → *App Privacy* → *Get Started*. Based on the code
at local main d94aea2 (Release A: no purchases, no AI; the free version
still shows AdMob ads, so the AdMob rows stay). The AdMob part follows Google's guide,
<https://developers.google.com/admob/ios/privacy/data-disclosure>; **re-check
it when you fill the form**.

**Do you or your third-party partners collect data from this app?** → **Yes**.

"Linked" = linked to the user's identity. "Tracking" = used to track the user
across other companies' apps/sites (needs the ATT prompt, which the app shows).

| Data type | Purposes | Linked to user? | Used for tracking? | Source |
|---|---|---|---|---|
| Contact Info → **Email Address** | App Functionality | **Yes** | No | Account (email, Google, Apple; may be an Apple private relay address) |
| Contact Info → **Name** | App Functionality | **Yes** | No | Display name (Profile), from sign-up / Google / Apple |
| User Content → **Other User Content** | App Functionality | **Yes** | No | Projects, goals, plan tasks, time blocks and habits (incl. the linked goal) synced to the account; **goal setup answers** (personal: kind of goal, chosen obstacles and helps, optional free-text note) from the guided setup, deleted with the goal and the account |
| Identifiers → **User ID** | App Functionality | **Yes** | No | Supabase account id |
| Identifiers → **Device ID** | Third-Party Advertising, Analytics | No | **Yes** | IDFA (only if the user allows tracking) / IDFV, AdMob SDK |
| Usage Data → **Product Interaction** | App Functionality (our sync); Third-Party Advertising, Analytics (AdMob) | **Yes** for our data; No for AdMob | No for our data; **Yes** for AdMob | Check-ins, attended marks, **focus sessions** (start, planned end, pauses, work / break lengths, skipped breaks, end, outcome), **session overrides** (moved / 10 minutes / let go), internal game state (not shown in Release A), quote loves (ours); app launches/taps (AdMob) |
| Usage Data → **Advertising Data** | Third-Party Advertising | No | **Yes** | Ads seen / tapped, AdMob SDK |
| Location → **Coarse Location** | Third-Party Advertising, Analytics | No | **Yes** | Derived from IP by AdMob |
| Diagnostics → **Crash Data**, **Performance Data**, **Other Diagnostic Data** | Analytics, Third-Party Advertising | No | No | AdMob SDK |

App Store Connect asks per data type; when one type has both "ours" and
"AdMob" uses (Product Interaction), tick the union: purposes App
Functionality + Third-Party Advertising + Analytics, **linked: Yes**,
**tracking: Yes**. Over-declaring is safe; under-declaring gets rejected.

**Not collected**: health & fitness, financial info, precise location,
sensitive info, contacts, emails or text messages, photos/videos, audio,
gameplay content, customer support, browsing/search history, purchases
(Release A has no in-app purchases). Reminders and the focus timer's
"Block done" notification (local notifications), widgets (App Group
storage), the onboarding draft and *Export my plan* (built on the device,
handed to the share sheet) stay on the device.

The goal setup answers are fixed choices about planning ("Not enough
time", "Phone and distractions", "Shorter sessions", …) plus an optional
note. The kind of goal can be "Health or fitness", which is a category the
user picks, not health data: keep **Health & Fitness** and **Sensitive
Info** as not collected (the same answer is used on Play). If the optional
note ever becomes more than a free-text planning note, revisit this.

The new Release A tables (`focus_sessions`, `session_overrides`,
`goal_profiles`) are code only until the backend deploy; declare them now,
the app syncs them once it is live.

The resulting label will show three sections: **Data Used to Track You**
(Device ID, Advertising Data, Coarse Location, Product Interaction),
**Data Linked to You** (Contact Info, User Content, Identifiers, Usage Data),
**Data Not Linked to You** (Diagnostics).

## Related Info.plist / privacy manifest facts

- `NSUserTrackingUsageDescription` is set (ATT prompt after Google UMP).
- Google Mobile Ads ships its own `PrivacyInfo.xcprivacy`; the app's
  required-reason APIs come from Flutter plugins' manifests. Xcode's
  *Product → Archive → Generate Privacy Report* summarises them; App Store
  Connect warns on upload if something is missing.
