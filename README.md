# Shipweek

Invite-only circles of 10 mobile developers. Each member posts one update a week and is guaranteed 2 real replies within 48 hours.

Spec: `circles-handoff.md` in the project files.

## Layout

- `project.yml`: the Xcode project, generated with [XcodeGen](https://github.com/yonaskolb/XcodeGen). The `.xcodeproj` is not committed.
- `Shipweek/`: the SwiftUI app (iOS 17+, iPhone only).
- `ShipweekTests/`: Swift Testing tests.
- `supabase/`: local Supabase config, migrations and database tests.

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
