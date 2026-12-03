# Google Play: store listing draft

Play Console → *Grow users → Store presence → Main store listing*. Developer:
VV Software, contact vvsoftware2022@gmail.com. Limits: name 30,
short description 80, full description 4000 characters.

Release A (local main d94aea2): the guided setup, block reminders with
"Start focus", the focus timer, the Today / Week / Goals screens, the
"plans change" sheet, habits linked to goals and Export my plan. **No
purchases and no AI yet**: never present a paid plan or AI as available.
The only Pro mention allowed is the one the setup's last screen makes
("Coming with Pro", no price, "Everything you set up today stays free").
The free version shows ads: say so.

## App name (8/30)

```
Perseveo
```

## Short description (77/80)

```
Pick one goal, book the time, get a nudge and focus. Finish what you started.
```

## Full description (~2,700/4,000)

```
Perseveo helps you finish one goal. Not a hundred habits, not a to-do list that keeps growing: one thing you want to get done, a plan for it and time in your week to work on it.

🧭 SET UP YOUR GOAL IN A FEW MINUTES
• Say what you want to finish and by when
• Tell the app what usually gets in the way and what would help (pick from a short list; a note is optional)
• Choose the days, the part of the day and how long. Perseveo books your work blocks without clashing with anything you already planned
• Get three first steps to start from, and edit them as you like
• Leave with your first week booked

🔔 A NUDGE BEFORE, A BUTTON AT THE START
• A reminder 15 minutes before each block, so you can wrap up what you are doing
• A reminder when the block starts, with a "Start focus" button that opens the timer
• On Android, reminders use exact alarms when you allow them, so they arrive on time

⏱️ A FOCUS TIMER FOR EACH BLOCK
• Start, pause, finish early or stop: the timer keeps going even if the app is closed
• A notification when the block is done
• Focus for at least half the block (and at least 10 minutes) and the block counts as attended
• A home-screen widget shows the countdown, or your next block

📅 YOUR WEEK AT A GLANCE
• Today: your next block, the tasks due and today's habits
• Week: every work block of the week, coloured per project, with your deadlines
• Goals: your projects, goals, plans and time blocks

🌱 PLANS CHANGE, AND THAT'S FINE
When a block goes by without you, Perseveo doesn't scold you. The next time you open the app it asks what would help with that block now:
• Move it to one of three free slots this week
• Do 10 minutes now
• Let it go
No streak to lose and no "failed" days.

✅ HABITS THAT SERVE YOUR GOAL
• Link habits to a goal, with the schedule that fits: every day, chosen weekdays, every few days or a number of times per week
• Check them off on Today or from the home-screen widget
• When a goal is done, its habits are archived for you

📦 YOUR PLAN IS YOURS
• Works offline; sign in with email, Google or Apple and your plan syncs to your account in the background
• Export my plan: a JSON file and a readable Markdown file, built on your phone and shared wherever you choose
• Delete your account and all its data from the app at any time (Profile → Delete account)

🔒 PRIVACY
We don't sell your data, and your goals, habits and answers are never shared with advertisers.

Perseveo is free. The free version shows a few small, clearly labelled banner ads on the Today screen and on a habit's details. In the EU/UK you choose how ads use your data before any ad is shown. Pro features are coming later; everything you set up stays free.

One goal, one block at a time. 🌱
```

> Check the recurrence list against README *Recurrence types* and the ad
> placements against README *Where ads appear* before publishing.

## Category and tags

- App category: **Productivity** (Productivity avoids the extra health-app
  declarations).
- Tags: Productivity, Planner / To-do list, Habit tracker, Time management
  (pick what Play offers).

## Contact details

- Email: `vvsoftware2022@gmail.com` (required, shown publicly)
- Website: the developer site (must match where `app-ads.txt` will live; see
  the app-ads.txt task)
- Privacy policy: `https://csmf.ro/perseveo/privacy` (live once the csmf.ro
  change is deployed)

## Graphics (to prepare)

- App icon 512×512 PNG (from `assets/` / the launcher icon)
- Feature graphic 1024×500: ready, [`feature-graphic.png`](feature-graphic.png)
  (RGB PNG, no alpha), built from the icon vector art in
  [`feature-graphic.svg`](feature-graphic.svg) (Fredoka 600 + Nunito)
- Phone screenshots: the Release A set (wizard result, start reminder,
  focus timer, week view, missed-block sheet). Captions:
  [`screenshot-captions.md`](screenshot-captions.md). Take them from a test
  account; avoid personal data.

## App access

Sign-in is required, so reviewers need credentials. In *App content → App
access* choose *All or some functionality is restricted* and add:

- Name: `Reviewer account`
- Username: a dedicated test email account you create in the app (confirm the
  email first)
- Password: its password (stored only in Play Console and your password manager)
- Notes: `Sign in with email and password on the login screen. Google and
  Apple sign-in are optional alternatives. A new account opens the guided
  setup; an account that already has a project goes to Today.`

## Alpha release notes (en-US, ≤500)

```
Perseveo now helps you finish one goal. Please try: the guided setup on a new account, the reminder 15 minutes before a block and the "Start focus" button at its start, the focus timer (also with the app closed) and its widget, the Week tab, and the sheet that appears when a block went by. Export my plan (Profile → Settings → Your data) should open the share sheet. Tell us what breaks or feels confusing!
```
