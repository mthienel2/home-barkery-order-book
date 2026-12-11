# Crumblebake — home bakery order book

iPhone and iPad order book and pricing tool for home bakers. Internal code names (the `Crumb` target, folders and types) are left as they were.
Swift + SwiftUI (iOS 17+), SwiftData for the offline cache, Supabase for backup and sync.
Design: the **Sprinkles** direction (pastels, chunky rounded cards, Nunito).

## Getting started

```bash
brew install xcodegen
xcodegen generate        # creates Crumb.xcodeproj from project.yml
open Crumb.xcodeproj
```

1. In Xcode, pick your team under *Signing & Capabilities* (or set `DEVELOPMENT_TEAM` in `project.yml`). Sign in with Apple needs a paid Apple Developer team.
2. Run on an iPhone or iPad simulator. Debug launch arguments (Edit Scheme › Run › Arguments):
   - `-seedSampleData` starts with orders like the mockups
   - `-skipPaywall` treats you as subscribed
3. Purchases in the simulator use `Crumb/Crumb.storekit` (already set on the Run scheme): the paywall, the yearly plan's free week, renewals and cancellation all work locally. Manage test purchases in Xcode › Debug › StoreKit › Manage Transactions.
4. **Supabase** (project `aoxabllbrpnstrrnnmwk`):
   - *Authentication › Sign In / Providers › Allow anonymous sign-ins*: on.
   - *Authentication › Sign In / Providers › Apple*: enabled, with `com.mthienel.crumblebake` under Client IDs (no secret needed for the native button).

`Config/Crumb.xcconfig` holds the Supabase URL and publishable key (safe to ship; row-level security protects the data). Put overrides for another project in `Config/Secrets.xcconfig` (gitignored).

## Crash reports & analytics

- **Sentry** (`max-thienel/crumblebake-ios`): DSN is in `Config/Crumb.xcconfig`. Errors, app hangs and 20% performance traces; no IPs, no Session Replay.
  Readable stack traces need debug symbols: `brew install getsentry/tools/sentry-cli`, create an auth token at
  sentry.io › Settings › Auth Tokens (scope `project:releases`, `project:write`), and put `SENTRY_AUTH_TOKEN = …` in `Config/Secrets.xcconfig`.
  Archives then upload dSYMs automatically (the "Upload debug symbols to Sentry" build phase skips quietly otherwise).
- **PostHog**: `POSTHOG_API_KEY` in `Config/Crumb.xcconfig`. Events are listed in `Crumb/App/Telemetry.swift` (onboarding funnel,
  paywall, subscription, orders, payment requests). Users are identified by their anonymous Supabase id only.

## Website (crumblebake.com)

`site/` is a static site: home, `/support/` and `/privacy/`. Host it with Cloudflare Pages:
Workers & Pages › Create › Pages › Connect to Git › this repo, framework preset **None**, build command empty,
build output directory **`site`**, then Custom domains › `crumblebake.com`. Every push to `main` redeploys it.

## Layout

```
Crumb/
  App/            app entry, tab root, first-run seed + sample data
  DesignSystem/   Sprinkles tokens (colors, Nunito styles), cards, pills, chips, tab bar
  Domain/         PricingEngine, CapacityPlanner, units, PDFs, CSV, local reminders
  Models/         SwiftData models (mirror the Supabase tables)
  Features/       Today, Calendar, Orders (list, detail, new/edit), Pricing, More, Paywall
  Sync/           SyncService (anonymous session, push/pull, photo upload) + row DTOs
  Resources/      Nunito (SIL OFL) static weights, asset catalog
CrumbTests/       pricing + capacity tests
shared/           pricing-cases.json — the cases both the Swift and (Phase 2) TypeScript pricing must pass
supabase/         SQL migrations (applied to the project)
```

## Pricing formula

```
cost  = ingredients + packaging + overhead + labor hours × hourly rate
price = round half-up to the rounding step ( cost × (1 + margin) )
wage  = (price − ingredients − packaging − overhead) ÷ labor hours
```

8″ two-layer, Detailed: 14 + 4 + 3 + 3.5 × 25 = $108.50 → × 1.2 = $130.20 → **$130**, about **$31/h**.

## Phase 1 plan (Crumblebake; Phase 2 adds Crumblebake Storefront)

- [x] Foundation: project, design system, models, pricing engine + shared tests, capacity planner, the eight Sprinkles screens, orders (new/edit/duplicate/cancel), deposits and payments, PDF quote/invoice, CSV export, local reminders, Supabase schema with RLS, sync
- [x] Recipes & ingredient library, calendar week/day views, top products on Today
- [x] Pick customers from Contacts, birthday nudges, photo sync across devices
- [x] Onboarding (3 questions + starter templates), StoreKit 2 paywall with 7-day trial, read-only mode when a subscription lapses
- [x] Sign in with Apple (moves the anonymous bakery to the Apple ID), in-app account deletion (Edge Functions `claim-bakery`, `delete-account`)
- [ ] Before TestFlight: App Store Connect products `crumblebake_monthly` (no trial) / `crumblebake_annual` (1-week free trial), privacy policy URL, app icon, Sentry + PostHog keys, optional RevenueCat in observer mode for webhooks

## RevenueCat

RevenueCat watches purchases; it doesn't make them. `SubscriptionStore` still buys and finishes
every purchase with StoreKit 2 and decides whether the app is unlocked. `RevenueCatBridge` hands each purchase
to RevenueCat (`purchasesAreCompletedBy: .myApp`) and logs in with the same anonymous Supabase id
that Sentry and PostHog use. Paste the public Apple SDK key (`appl_…`) into `REVENUECAT_API_KEY`
in `Config/Crumb.xcconfig`; with it empty, RevenueCat stays off. RevenueCat needs an App Store Connect In-App Purchase
key (.p8) in its dashboard, or StoreKit 2 purchases won't show up there.

## Shipping a TestFlight build

`./scripts/ship.sh` pulls `main`, runs `xcodegen generate`, archives a Release build and uploads it
to App Store Connect with the Apple account signed into Xcode (Settings → Accounts). Bump
`CURRENT_PROJECT_VERSION` in `project.yml` before each upload; Apple rejects a build number it has
already seen.
