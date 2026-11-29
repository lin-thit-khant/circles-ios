# Shipweek

Invite-only circles of 10 mobile developers. Each member posts one update a week and is guaranteed 2 real replies within 48 hours.

## How it works

- **Circle:** invite-only, up to 10 members. You join with an invite code and pick one project.
- **Weekly update:** one per week (Monday to Sunday): what you shipped, what's next, and one specific ask. An optional TestFlight, Play or App Store link.
- **Give 2, get 2:** posting assigns you 2 other members' updates to reply to. Replies are at least 20 characters.
- **Reply lock:** you see the replies on your own update only after finishing your 2 reviews. The database enforces this.
- **Helpful:** you can mark replies on your update as helpful.
- **History:** past updates stack into your project's history.
- **Push:** you're notified when a review is assigned, when a reply arrives, and on Sunday to post.

Screens: Join, This week, Post update, Review, Project. Tabs: This week | Review | Project.

## Layout

- `project.yml`: the Xcode project, generated with [XcodeGen](https://github.com/yonaskolb/XcodeGen). The `.xcodeproj` is not committed.
- `Shipweek/`: the SwiftUI app (iOS 17+, iPhone only).
- `ShipweekTests/`: Swift Testing tests.
- `supabase/`: local Supabase config, migrations and database tests.
- `.claude/skills/`: open-source agent skills used while building.

## Run it

```sh
brew install xcodegen supabase/tap/supabase
cp Config/Secrets.example.xcconfig Config/Secrets.xcconfig   # then fill in
xcodegen generate
open Shipweek.xcodeproj
```

Sign-in is a 6-digit email code. The local stack uses the templates in `supabase/templates/`, and you can read the emails at http://127.0.0.1:54324. On the hosted project, paste `supabase/templates/magic_link.html` into Authentication > Email Templates for both "Magic Link" and "Confirm signup", so the email shows the code instead of a link.

Local backend (needs Docker):

```sh
supabase start
supabase test db
```

Never commit credentials: the APNs `.p8` key, Supabase service keys or `.env` files.

## Push notifications

Three pushes: **You have a review** (a review is assigned to you), **You got a reply** (someone replied to your update) and **Time to post** (Sundays 12:00 UTC, to members who haven't posted that week).

How it works: triggers and a pg_cron job add rows to `notifications`; every minute the `shipweek-send-push` cron job calls the `send-push` Edge Function, which sends them through APNs and records the result. The app asks for permission right after you join a circle, and tapping a push opens Review, Project or This week.

Setup on the hosted project:

1. Deploy the function: `supabase functions deploy send-push`.
2. Set the function secrets (names in `supabase/functions/.env.example`):
   `PUSH_CRON_SECRET` (any long random string), `APNS_KEY_ID`, `APNS_TEAM_ID`, `APNS_PRIVATE_KEY` (the .p8 file's contents) and `APNS_BUNDLE_ID`.
   Without the APNS ones the function does a dry run and leaves notifications queued.
3. In the SQL editor, give the cron job the function URL and the same secret:

```sql
select vault.create_secret('https://<project-ref>.supabase.co/functions/v1', 'shipweek_functions_url');
select vault.create_secret('<PUSH_CRON_SECRET>', 'shipweek_push_cron_secret');
```

Debug builds register sandbox tokens; TestFlight and App Store builds register production ones.

## Hosting a Circle

Run these in the Supabase SQL editor. Clients can't call anything in the `admin` schema.

```sql
-- Create a Circle (pass your user id and name to join it as host). Returns the invite code.
select admin.create_circle('Mobile devs', '<your user id>', 'My app', 'Your name');

-- This week's updates with fewer than 2 reviewers still on time.
select * from admin.updates_needing_reviewers;

-- Add a reviewer, or move a missed review to someone else.
select admin.assign_reviewer('<update id>', '<user id>');
select admin.reassign_review('<assignment id>', '<new user id>');

-- Moderation: reported content is hidden until you decide.
select * from admin.open_reports;
select admin.resolve_report('<report id>', 'visible');  -- or 'removed'
```

Weeks run Monday to Sunday in UTC.
