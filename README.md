# Crumb — home bakery order book

iPhone and iPad order book and pricing tool for home bakers (working name: Crumb).
Swift + SwiftUI (iOS 17+), SwiftData for the offline cache, Supabase for backup and sync.
Design: the **Sprinkles** direction (pastels, chunky rounded cards, Nunito).

## Getting started

```bash
brew install xcodegen
xcodegen generate        # creates Crumb.xcodeproj from project.yml
open Crumb.xcodeproj
```

1. In Xcode, pick your team under *Signing & Capabilities* (or set `DEVELOPMENT_TEAM` in `project.yml`).
2. Run on an iPhone or iPad simulator. To start with orders like the mockups, edit the scheme and add the launch argument `-seedSampleData` (Debug only).
3. **Supabase:** in the dashboard for project `aoxabllbrpnstrrnnmwk`, turn on *Authentication → Sign In / Providers → Allow anonymous sign-ins*. Without it the app still works offline; backup just shows "Offline".

`Config/Crumb.xcconfig` holds the Supabase URL and publishable key (safe to ship; row-level security protects the data). Put overrides for another project in `Config/Secrets.xcconfig` (gitignored).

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

## Phase 1 plan (Pro app, ~5 weeks)

- [x] **Week 1 — foundation:** project, design system, models, pricing engine + shared tests, capacity planner, all eight Sprinkles screens on local data, new/edit/duplicate/cancel orders, deposits and payments, PDF quote/invoice, CSV export, local reminders, Supabase schema with RLS, sync skeleton
- [ ] **Week 2:** recipes & ingredient library UI, calendar week/day views, pick customer from Contacts, birthday reminders, iPad polish
- [ ] **Week 3:** sync hardening (photo download, conflict tests, retry/backoff), Sign in with Apple to link the anonymous account
- [ ] **Week 4:** onboarding (3 questions + starter templates), RevenueCat paywall and entitlements, read-only mode for lapsed subscribers
- [ ] **Week 5:** account deletion (Edge Function removes storage + auth user), Sentry + PostHog, accessibility pass, TestFlight with beta bakers
