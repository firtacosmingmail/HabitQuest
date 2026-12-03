# Content rating and target audience notes

Release A (local main d94aea2): a planner for finishing one goal (guided
setup, time blocks, reminders, focus timer, habits). No purchases, no AI,
no user-to-user features. The free version shows Google AdMob banners.

## Google Play: IARC questionnaire

Play Console → *Policy → App content → Content rating → Start questionnaire*.

- Email: `vvsoftware2022@gmail.com` (IARC sends the certificate there)
- Category: **All other app types** (a productivity app: not a game, not
  social/communication. The game layer (XP, levels, achievements) is hidden
  in Release A; only the mascot remains, on the splash and login screens)

| Question (summary) | Answer | Note |
|---|---|---|
| Violence, blood, fear | **No** | Mascot and emoji only |
| Sexuality, nudity | **No** | |
| Language (profanity, crude humour) | **No** | All app copy is plain and calm. Goal, task and habit names are user content |
| Controlled substances (drugs, alcohol, tobacco) | **No** | Users may name a goal or habit "quit smoking": that is user content, not app content |
| Gambling (real or simulated) | **No** | No loot boxes, no random rewards, no money |
| Users can interact or exchange content with each other | **No** | No chat, no sharing between users, no public profiles. Goals, plans and habits are private to the account. "Export my plan" hands the user's own files to the system share sheet; the app sends nothing itself |
| Shares the user's current physical location with other users | **No** | |
| Allows users to purchase digital goods | **No** | No in-app purchases in Release A (the guided setup only mentions that Pro will come later, with no price and no payment step) |
| Contains ads | (not part of IARC; declared under *App content → Ads*: **Yes**) | Free accounts see AdMob banners |
| Unrestricted internet access (web browser) | **No** | |

Expected result: **PEGI 3 / ESRB Everyone / USK 0 / IARC 3+**.

## Google Play: Target audience and content

- Target age groups: **13–15, 16–17, 18+** (do **not** select under 13).
  Selecting under-13 groups brings the app under the Families policy (only
  Families-certified ad SDKs, no advertising ID for kids, teacher-approved
  rules), which the current AdMob setup is not configured for.
- *Could the app unintentionally appeal to children?* Less than before:
  the game UI is gone and the listing talks about goals, planning and
  focus. The mascot is still on the splash and login screens; answer
  honestly. If Play asks, explain it is a productivity tool for teens and
  adults, with no child-directed content. If you ever target kids, AdMob
  must be set to child-directed treatment first.
- Store listing must not suggest it is for children.
- *Ads*: **Yes, my app contains ads** (free version, AdMob banners on the
  Today tab and on a habit's detail screen).

## App Store: Age rating

All content questions → **None / No**; *Unrestricted web access* → No;
*Gambling* → No; *Made for Kids* → **No**. Result: **4+**. (Ads don't need
a higher rating on their own; the AdMob max ad content rating is the
AdMob-side setting; consider setting it to *G* or *PG* in AdMob → Blocking
controls so ads suit a 4+/PEGI 3 app.)
