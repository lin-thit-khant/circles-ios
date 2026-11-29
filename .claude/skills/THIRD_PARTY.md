# Third-party skills

Copied unmodified from these repos on 2026-11-29. Each folder keeps its own LICENSE.
To update a skill, re-copy its folder from the source repo and update the commit here.

| Skill folder(s) | Source | Commit | License |
|---|---|---|---|
| ponytail, ponytail-review, ponytail-audit, ponytail-debt, ponytail-help, ponytail-gain | https://github.com/DietrichGebert/ponytail | ebd8654 | MIT |
| graphify | https://github.com/Graphify-Labs/graphify | 5d962d2 | MIT / Apache-2.0 |
| appllama-usage, appllama-app-design-skill | https://github.com/appllama/appllama-skills | 7682d2c | MIT |
| supabase, supabase-postgres-best-practices | https://github.com/supabase/agent-skills | c9be0e9 | MIT |
| swiftui-expert-skill | https://github.com/AvdLee/SwiftUI-Agent-Skill | 62bd760 | MIT |
| ios-simulator-skill | https://github.com/conorluddy/ios-simulator-skill | 86fb9ba | MIT |
| ios-accessibility | https://github.com/dadederk/iOS-Accessibility-Agent-Skill | dcc3a36 | MIT |
| swift-testing-pro | https://github.com/twostraws/Swift-Testing-Agent-Skill | 2d6bba1 | MIT |

Notes:
- graphify installs the `graphifyy` Python package (via uv or pip) the first time it runs.
- ios-simulator-skill needs `idb` on the Mac: `brew install facebook/fb/idb`.
- appllama-app-design-skill targets Expo / React Native; Circles is SwiftUI, so apply only its general design rules.
