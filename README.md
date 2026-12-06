# reenote · NJ LCSW hours

A personal hours and supervision tracker. React + Vite on GitHub Pages; Supabase Free provides authentication and private cloud storage. Logged records, supervisor details, backups and personal hours must not be committed to this public repository.

## One-time free setup

1. Create a **Free** project at https://supabase.com/dashboard. Keep the project on Free; no paid add-ons or custom domain are needed.
2. In its SQL Editor, run `supabase/setup.sql`, then `supabase/weekly_schedule.sql`. This creates a workspace table with row-level policies so each signed-in user can only read and update their own record. The save function checks revisions to prevent one device silently overwriting another.
3. In Supabase Authentication → URL Configuration, set the Site URL and allowed redirect URL to the actual GitHub Pages site URL (including its repository path and trailing slash). Enable email authentication. Keep email confirmation enabled.
4. In `public/config.json`, enter the project's HTTPS URL and **publishable** API key. This key is intended for browser apps; account sessions and database policies protect records. Never put a secret/service-role key here.
5. In GitHub repository Settings → Pages, choose GitHub Actions as the source. The included workflow builds and deploys the site on pushes to `main`.
6. Open the site, create a tracker login, confirm its email, and sign in. This login is separate from GitHub. Sign into the same tracker account on each device.

## Move existing hours

Use Settings → Download backup / Restore backup. Restore is validated and replaces the signed-in account’s workspace only after confirmation. Existing activity records, references, supervisor arrangements and audit history remain in the data model.

## Weekly log

The overview and weekly table use Sunday–Thursday date ranges and count reported work immediately; optional weekly review does not gate totals. The recurring template is 20 therapy + 12 other = 32 hours, with 1 supervision hour INCLUDED within the 12. Supervision has its own column, total and running log. Internally the legacy weekly record stores 11 other + 1 supervision, preserving the existing data format without double-counting. The remaining other work is kept together, without inventing category allocations.

Recurring schedules are private account settings, never embedded in public source. A private Postgres worker runs hourly via pg_cron, adding only completed, missing weeks at the configured Eastern-time close. The app also catches up on load. Existing records, including zero-hour vacation weeks, are never overwritten by recurrence. Settings can pause updates or change future hours, supervisor, start date and week close. Defaults for new accounts have recurrence disabled until configured. If the Free project is paused, background updates resume when it is active and missing weeks are caught up.

Detailed activities are optional and replace matching time within a weekly allocation. If recorded activities exceed an allocation, the greater amount is shown. All totals describe reported work; licensure interpretations and supervisor eligibility are retained separately as tentative reference notes.

## Appearance and work-week changes

The moon/sun control switches between light and dark mode. The choice is saved on the device, and the initial choice follows the system preference. Theme loading happens before paint on both the sign-in page and workspace.

Existing installations can run `supabase/sunday_calendar.sql` to move all historical Monday week labels to their containing Sunday, without changing activity dates, tracking start dates, hours, IDs or exception/review data. The conversion is idempotent. Legacy backups are converted on restore. A stale pre-conversion browser must refresh before saving, preventing duplicate Monday allocations. The configured Thursday close remains 4 PM Eastern.

The intended Pages URL after the repository rename is `https://faerieree.github.io/reenote/`. Rename the GitHub repository to `reenote`, then update Supabase’s Site URL and allowed redirect URL to that address and deploy from the renamed repository. Relative asset paths support either repository name.

## Free-plan limits

GitHub Pages requires a public repository on GitHub Free. Supabase Free has usage limits, may pause after a week of inactivity, and does not include automatic database backups. Use Full backup regularly. Do not upload identifiable client information; use anonymous activity codes and keep clinical records in the employer-approved system.

## Development

Use Node 24. Run `npm ci`, `npm test`, then `npm run build`. `npm run dev` serves a development version. Built assets use relative paths to work in a GitHub Pages project subdirectory. `public/config.json` is the only runtime connection configuration.

Tests cover 20 + 12 accounting, separate supervision totals, Eastern-time and daylight-saving boundaries, automatic catch-up, preserved vacation edits, recurrence idempotence, matching browser/database calculations, and account isolation in Postgres.

Official references:
- https://docs.github.com/en/pages/getting-started-with-github-pages/what-is-github-pages
- https://supabase.com/pricing
- https://supabase.com/docs/guides/database/postgres/row-level-security
- https://supabase.com/docs/guides/getting-started/api-keys



