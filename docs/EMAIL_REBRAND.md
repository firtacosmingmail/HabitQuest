# Auth email rebrand: HabitQuest → Perseveo

Status: **prepared, not applied.** Nothing on the live project, the deployed
functions or `gh-pages` was changed. Applying it is a separate step that needs
Cosmin's go-ahead (see "Apply" below).

## Where "HabitQuest" reaches the user today

Checked on 2026-11-30 with a read-only
`GET /v1/projects/fwikodmrfoorbstmkedx/config/auth`, plus the published pages.

### 1. The live email itself: no "HabitQuest" in the text

The live sign-up email uses the plain stock template. None of the 14
`mailer_subjects_*` fields and none of the 13 `mailer_templates_*_content`
fields contain "HabitQuest". Live confirmation email:

- **Subject:** `Confirm your email address`
- **Body:**

  ```html
  <h2>Confirm your email address</h2>

  <p>Follow the link below to confirm this email address and finish signing up.</p>
  <p><a href="{{ .ConfirmationURL }}">Confirm email address</a></p>
  ```

The other live templates are generic too, with no product name:

| Template | Subject |
|---|---|
| recovery | `Reset your password` |
| magic_link | `Your sign-in link` |
| email_change | `Confirm your new email address` |
| invite | `You've been invited` |

So the email body never names the product: no HabitQuest, and no Perseveo.

### 2. The confirmation link URL

`{{ .ConfirmationURL }}` expands to
`https://fwikodmrfoorbstmkedx.supabase.co/auth/v1/verify?token=…&type=signup&redirect_to=<success page>`.
The user sees this on hover or long-press. `redirect_to` is the GitHub Pages
URL: the `CONFIRM_SUCCESS_URL` secret that `auth-register` passes as
`emailRedirectTo`, and also the live `site_url`.

When this was checked (2026-11-30) the live values still used the old Pages
path `https://firtacosmingmail.github.io/HabitQuest/`. The GitHub repo has
since been renamed to `firtacosmingmail/Perseveo`, so the pages now live at
`https://firtacosmingmail.github.io/Perseveo/` and the old path returns 404.
Moving the live `site_url`, `uri_allow_list` and the `CONFIRM_*` secrets is
described in README "Email confirmation" > "Pages address after the repo
rename". Target values:

- `site_url`: `https://firtacosmingmail.github.io/Perseveo/`
- `uri_allow_list`: `https://firtacosmingmail.github.io/Perseveo/`,
  `https://firtacosmingmail.github.io/Perseveo/error.html`,
  `https://fwikodmrfoorbstmkedx.supabase.co/functions/v1/auth-confirm`,
  `habitquest://auth-callback`

### 3. The page the link lands on: the main visible "Habit Quest"

The published `gh-pages` (commit `5e534ab`, 2026-10-12) still has the old copy:

- `index.html`: title "Email confirmed · Habit Quest", button "📱 Open Habit Quest",
  "Go back to Habit Quest and log in", footer "Habit Quest".
- `error.html`: the same, with "Link problem · Habit Quest".
- Both buttons open `habitquest://auth-callback?...`. **Current Perseveo builds
  only register `perseveo://`** (AndroidManifest, iOS Info.plist), so on the
  new app the "Open" button does nothing.

`confirm-pages/` in the repo was already rebranded in the app rename (86fc41c)
but was never republished.

### 4. Sender

The From line is Supabase's default: "Supabase Auth"
`<noreply@mail.app.supabase.io>`. `smtp_sender_name` and `smtp_admin_email`
are **not set**. Supabase's built-in email provider doesn't let you change the
sender name or address. That needs custom SMTP, the separate (failed) SMTP
task. Until then the From line can't say "Perseveo".

## State of the repo

Everything that's user-visible here already says Perseveo:

- `supabase/templates/confirmation.html`: "Welcome to Perseveo!", link
  `https://fwikodmrfoorbstmkedx.supabase.co/functions/v1/auth-confirm?token_hash={{ .TokenHash }}&type=signup`
  (independent of `{{ .SiteURL }}`).
- `supabase/config.toml`: `[auth.email.template.confirmation]` with subject
  "Confirm your Perseveo account". It's still **commented**, like today: the
  live project uses Supabase's default email provider, and `config push` with
  a template fails the whole auth update (HTTP 400). Don't use
  `supabase config push` for this anyway; use the PATCH below.
- `confirm-pages/index.html`, `error.html`: Perseveo text, `perseveo://` links.
- Edge functions (`auth-confirm`, `auth-register`, `_shared/supabase_auth.ts`):
  no user-visible HabitQuest text. The default success-page URL is
  `https://firtacosmingmail.github.io/Perseveo/` (moved with the repo rename).

No other template files were added: the live recovery, magic link, email
change and invite templates don't mention HabitQuest.

## Apply (later task, after go-ahead)

### A. Republish the confirm pages to gh-pages: **needed**

This removes the visible "Habit Quest" and fixes the "Open" button for
Perseveo builds. Copy only `confirm-pages/index.html`, `error.html` and
`style.css` to the root of the `gh-pages` branch, then commit and push.
**Don't** copy `privacy.html`: it's an unapproved draft with placeholders, and
publishing it belongs to the release task. The URLs stay the same, so no
secret or auth setting changes.

### B. PATCH the confirmation template: optional, and may be rejected

The body is in [`docs/email_rebrand_patch.json`](email_rebrand_patch.json):
`mailer_subjects_confirmation` = "Confirm your Perseveo account", and
`mailer_templates_confirmation_content` = `supabase/templates/confirmation.html`
verbatim. No other fields.

```bash
# token: README "Config push caveat" (never print it)
curl -sS -X PATCH https://api.supabase.com/v1/projects/fwikodmrfoorbstmkedx/config/auth \
  -H "Authorization: Bearer $SUPABASE_ACCESS_TOKEN" -H "Content-Type: application/json" \
  --data-binary @docs/email_rebrand_patch.json -o /dev/null -w "%{http_code}\n"
```

Notes:

- **It may come back HTTP 400.** On the free tier with the built-in email
  provider, Supabase has refused template changes before (see the
  `config.toml` comment). If so, the email copy can't change until custom
  SMTP is set up. Step A still fixes the landing page.
- If it succeeds, the link no longer goes through `/auth/v1/verify`. It goes
  to the `auth-confirm` Edge Function, which then redirects to the same pages.
  `auth-confirm` is already deployed (v3, `verify_jwt` off) and the
  `CONFIRM_SUCCESS_URL` / `CONFIRM_ERROR_URL` secrets exist (their SHA-256
  digests from `supabase secrets list` match the two **old** `/HabitQuest/`
  page URLs, which now 404: move them first, see README "Pages address after
  the repo rename"). The new link has no `HabitQuest` in it.
- Rollback: PATCH back the two values quoted in "The live email itself" above.

### C. Edge functions: **no redeploy needed**

No function code changed in this rebrand.

## Known leftovers (left on purpose)

- The GitHub repo is now `firtacosmingmail/Perseveo`, and the Pages path
  `https://firtacosmingmail.github.io/Perseveo/`. The repo files
  (`config.toml`, `DEFAULT_CONFIRM_SUCCESS_URL` in `_shared/supabase_auth.ts`,
  docs) use the new path; the live `site_url`, `uri_allow_list` and CONFIRM_*
  secrets still need moving (README "Pages address after the repo rename").
- `habitquest://auth-callback` in the live redirect allow-list and in
  `config.toml` (the legacy scheme for old builds).
- `perseveo://auth-callback` isn't in the live allow-list yet (README "Auth
  settings"). The pages open it directly, so the email flow doesn't need it.
- Internal identifiers that users never see: `project_id = "habit-quest"` and a
  section comment in `config.toml`.
- Sender "Supabase Auth" `<noreply@mail.app.supabase.io>` until custom SMTP.
