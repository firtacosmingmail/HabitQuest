# Google Play: Data safety answers

Play Console → *Policy → App content → Data safety*. Based on the code at
local main d94aea2, Release A (see the privacy policy
[`confirm-pages/privacy.html`](../../confirm-pages/privacy.html), served at
<https://csmf.ro/perseveo/privacy>). Release A has no purchases and no AI; the free version
still shows AdMob ads, so every AdMob row below stays.

The Google Mobile Ads SDK part follows Google's own guidance,
<https://developers.google.com/admob/android/privacy/play-data-disclosure>.
**Re-check that page when you fill the form**: Google updates it when the
SDK changes.

## Overview questions

| Question | Answer | Why |
|---|---|---|
| Does your app collect or share any of the required user data types? | **Yes** | Account data synced to Supabase; AdMob SDK |
| Is all of the user data collected by your app encrypted in transit? | **Yes** | Supabase Edge Functions over HTTPS only; the AdMob SDK uses HTTPS |
| Which account creation methods does your app support? | **Username and password**, **OAuth** (Sign in with Google, Sign in with Apple) | Login screen |
| Do you provide a way for users to request that their data is deleted? | **Yes** | Profile → Delete account (in-app), plus email request |
| Delete account URL (required with account creation) | The published privacy policy, section 8: `https://csmf.ro/perseveo/privacy#delete-account` | Play requires a **web** link where users can request deletion without reinstalling the app. Section 8 of the policy describes the email path |
| Has your app been independently validated against a global security standard? | **No** | |

## Data types

"Collected" = sent off the device. "Shared" = transferred to a third party
(Supabase is our processor/service provider, so sending data to it is **not**
sharing). "Ephemeral" = No unless stated.

| Category → type | Collected | Shared | Optional? | Purposes | Source |
|---|---|---|---|---|---|
| Personal info → **Email address** | Yes | No | Required | App functionality, Account management | Sign-up / Google / Apple sign-in |
| Personal info → **Name** | Yes | No | Optional (email sign-up); provided by Google/Apple | App functionality, Account management | Display name on Profile |
| Personal info → **User IDs** | Yes | No | Required | App functionality, Account management | Supabase user id |
| App activity → **Other user-generated content** | Yes | No | Required | App functionality | Projects, goals (title, deadline, status), plan tasks, time blocks, habits (name, emoji, colour, schedule, reminder time, linked goal) synced to the account; **goal setup answers** (personal: kind of goal, chosen obstacles and helps, optional free-text note) from the guided setup (`goal_profiles`, deleted with the goal and the account). The free text is optional; the rest are fixed choices |
| App activity → **Other actions** | Yes | No | Required | App functionality | Check-ins, attended marks, **focus sessions** (block, day, start, planned end, pauses, work / break lengths, skipped breaks, end, finished/stopped; `focus_sessions`), **session overrides** (moved / done as 10 minutes / let go; `session_overrides`), the internal game state (XP ledger, achievements; not shown in Release A), quote loves |
| App activity → **App interactions** | Yes | **Yes** (Google, ads) | Required | Advertising or marketing, Analytics, Fraud prevention/security | AdMob SDK: ad impressions/taps, app launches |
| Location → **Approximate location** | Yes | **Yes** (Google, ads) | Required | Advertising or marketing, Analytics, Fraud prevention/security | AdMob SDK derives it from the IP address |
| App info and performance → **Diagnostics** | Yes | **Yes** (Google, ads) | Required | Analytics, Fraud prevention/security | AdMob SDK |
| App info and performance → **Crash logs** | Yes | **Yes** (Google, ads) | Required | Analytics | AdMob SDK (per Google's disclosure page) |
| Device or other IDs | Yes | **Yes** (Google, ads) | Required | Advertising or marketing, Analytics, Fraud prevention/security | Advertising ID / App set ID, AdMob SDK |

Notes:

- **Not collected**: precise location, contacts, photos/videos, audio, files,
  calendar, messages, health & fitness data (a planner; the app doesn't read
  health sensors or Health Connect, and the setup's "Health or fitness" kind
  of goal is a planning category, not health data), financial info, web
  browsing, installed apps.
- **Reminders, the focus timer's "Block done" notification and widgets**
  stay on the device (local notifications, exact alarms on Android when
  allowed): no data type for them.
- **Export my plan** builds the files on the device and hands them to the
  system share sheet; the app sends nothing, so it is not "collected" or
  "shared".
- **The onboarding draft** (answers before the plan is created) stays on
  the device until the plan is written; then only the goal profile above
  syncs.
- **The daily quote** (`GET /quotes`) is the same for everyone; signed-out
  requests carry no user data. The quote card and widget are retired in
  Release A.
- **Backend not deployed yet**: the `focus_sessions`, `session_overrides`
  and `goal_profiles` tables and functions exist as code only until the
  Release A backend deploy. Declare them anyway: the app collects them
  locally and syncs them as soon as the backend is live.
- **Passwords** are sent to Supabase Auth only to sign in; Play does not list
  passwords as a data type (they fall under account management).
- *Shared* for the AdMob rows: Google's guidance says ads data is shared with
  Google. If the current guidance page says otherwise, follow it.

## Advertising ID declaration

*App content → Advertising ID*: **Yes**, the app uses an advertising ID;
purpose **Advertising or marketing** (and Analytics if you ticked it above).
The merged manifest gets `com.google.android.gms.permission.AD_ID` from the
Google Mobile Ads SDK.

## Ads declaration

*App content → Ads*: **Yes, my app contains ads.** Free accounts see
AdMob banners (between the habits on the Today tab and on a habit's detail
screen). In Release A every account is free, so everyone sees them.
