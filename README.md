# PrismDock — A Dock Where You Don't Get Lost

A native SwiftUI + AppKit segmented macOS Dock by **YF Apps** (`com.yfapps.prismdock`) that gets out of the way when you're in flow—and groups your Coding Agents, Browsers, Comms, and active sessions into rotating aurora or macOS Liquid Glass pods without touching Apple's native Dock.

## Highlights
- **Dynamic Bucketing:** Start from an empty list or add 1-click curated segments (*Coding Agents*, *Browsers & Web*, *Communication*, *Productivity*, *Creative & Media*, *System & Utilities*, *Other Active*).
- **Trash Access:** The Finder Trash is available as a dock destination. Click it to open Trash, or drop files onto it to move them to Trash.
- **Active Sessions & Recency Sorting:** Prioritizes frontmost apps and active on-screen windows via CoreGraphics + Spotlight `kMDItemLastUsedDate`.
- **Spatial Intelligence:** *Smart Dodge* auto-tucks into an icon-only colored pill on window overlap; *Reserve Space* keeps regular windows clear via macOS Accessibility; *1-click Minimize/Restore*.
- **Living Surfaces & Tag Studio:** 120Hz GPU-composited rotating aurora solid gradients, Liquid Glass + Gradient, Regular/Clear Liquid Glass, plus per-segment tag visibility, alignment, font family, and pill styles.
- **Direct-Sale Licensing:** One-time purchase (no subscriptions) with built-in license activation, daily validation, and per-Mac slot deactivation supporting **Polar.sh** (default), **Gumroad**, and offline **YF Apps Direct Keys**.

## Landing Page Analytics

The landing page has a GA4 integration in `landing/index.html`. Set `GA4_MEASUREMENT_ID` to the site's Measurement ID (`G-…`) to enable page views and checkout click events. It is blank by default, so the page sends no analytics until the GA4 property ID is supplied. Native macOS app analytics still needs its own Firebase Analytics configuration.

## Build, Sign, Notarize & Package DMG

```bash
./scripts/release-dmg.sh
```

### One-Time Apple Developer ID Notarization Setup (YF Apps · Team `8A56WMQ4Z8`)
1. In Xcode → **Settings → Accounts → YF Apps (`8A56WMQ4Z8`) → Manage Certificates… → `+` → Developer ID Application**.
2. Store an App-Specific Password once in Keychain:
   ```bash
   xcrun notarytool store-credentials "yfapps-notary" \
     --apple-id "YOUR_APPLE_ID_EMAIL" \
     --team-id "8A56WMQ4Z8" \
     --password "YOUR_APP_SPECIFIC_PASSWORD"
   ```
3. Re-run `./scripts/release-dmg.sh` — it automatically detects your Developer ID certificate, deep-signs with Hardened Runtime, submits to Apple Notarization, staples the ticket, and verifies with `spctl`.

## Generate Offline Founder / Reviewer Keys

```bash
swift scripts/generate-key.swift PRO FOUNDER1
```
