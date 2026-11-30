# App Store: listing draft

App Store Connect → the app → *App Store* tab (version page) and *App
Information*. Not needed for internal TestFlight, but drafted now. Limits:
name 30, subtitle 30, promotional text 170, description 4000, keywords 100.

Release A (local main d94aea2): same rules as the Play draft
([`play-listing.md`](play-listing.md)): centred on finishing one goal, no
paid plan or AI presented as available (only the setup's "Coming with Pro"
line, no price), and the ads of the free version are stated.

## Name (8/30)

```
Perseveo
```

## Subtitle (27/30)

```
Plan it, book it, finish it
```

## Promotional text (≤170)

```
Pick one goal and Perseveo books the time for it. A nudge 15 minutes before, a Start focus button when it begins, and a kind way back when plans change.
```

## Description

Same text as the Play full description
([`play-listing.md`](play-listing.md#full-description-27004000)), with
"Google or Apple" kept, and with these two changes:

1. In "A NUDGE BEFORE, A BUTTON AT THE START", drop the Android exact-alarm
   bullet (iOS delivers scheduled notifications on time without it).
2. Replace the ads paragraph (it mentions the EU/UK consent form, which
   Play-only wording covers) with:

```
Perseveo is free. The free version shows a few small, clearly labelled banner ads on the Today screen and on a habit's details. You decide whether the app may track you for ads; saying no still gives you the full app. Pro features are coming later; everything you set up stays free.
```

## Keywords (99/100)

```
goal,planner,focus,timer,time blocking,reminder,habit,productivity,schedule,routine,widget,deadline
```

## Other fields

- Primary category: **Productivity**; secondary: none (or *Lifestyle*). Not
  *Health & Fitness*: the app is a planner.
- Age rating: answer *None* everywhere → **4+** (see
  [`content-rating.md`](content-rating.md)). Ads don't change it.
- Support URL: the developer site or the GitHub Pages site (required)
- Privacy policy URL: `https://firtacosmingmail.github.io/HabitQuest/privacy.html`
  (the draft is not published yet)
- Copyright: `2026 {{DEVELOPER_NAME}}`
- In-App Purchases: **none** in Release A.
- Sign-in information for App Review: the same reviewer email account as for
  Play (*App Review Information → Sign-in required*).
- Review notes: `Sign in with email/password (account provided) or Sign in with
  Apple. A new account opens a short guided setup that creates one goal and
  books its first week; an account that already has a project opens on
  Today. Ads are Google AdMob banners on the Today screen and a habit's
  details (free version); the ATT prompt appears after the Google consent
  form. The "Coming with Pro" card at the end of the setup only announces
  future features: there is no purchase in this version. Account deletion:
  Profile (the person icon at the top of Today) → Delete account.`

## TestFlight "What to Test" (internal)

```
Perseveo now helps you finish one goal. Please try: the guided setup on a new account, the reminder 15 minutes before a block and the "Start focus" action at its start, the focus timer (also after closing the app) and the Focus widget, the Week tab, and the sheet that appears when a block went by (Move it / Do 10 minutes now / Let it go). Export my plan (Profile → Notifications → Your data) should open the share sheet.
```
