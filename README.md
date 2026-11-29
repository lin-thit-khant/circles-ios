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
xcodegen generate
open Shipweek.xcodeproj
```

Local backend (needs Docker):

```sh
supabase start
supabase test db
```

Never commit credentials: the APNs `.p8` key, Supabase service keys or `.env` files.
