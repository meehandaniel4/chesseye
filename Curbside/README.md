# Curbside

A car-spotting game for iPhone. Point the camera at a car, **hold the button for 3 seconds**, and Claude identifies it: make, model, years and market value. Every new model goes into your garage, and your garage value is your score.

## Gameplay
- **Hold to scan:** the photo is taken when you press and recognition runs while the ring fills. Let go early to cancel.
- **Value:** base value is the middle of the car's US market range, plus:
  - **Rarity bonus** by base value: Common (+$250), Uncommon $20k+ (+$1k), Rare $40k+ (+$2.5k), Epic $80k+ (+$7.5k), Legendary $250k+ (+$20k), Mythic $1M+ (+$50k).
  - **Screen icon** (+25%) for models famous from film, TV or games.
  - **Beater bonus** (+$1.5k) for cars worth under $6k.
  - **Streak bonus:** +2% at 3 days, 5% at 7, 10% at 14, 15% at 30 days in a row with a new car.
- **Duplicates:** the same make and model again earns no new value, but it still counts for bounties.
- **Daily bounties:** three targets a day (body type, paint colour, era, rarity…), the same for everyone on a given date, plus a bonus for all three.
- **Milestones:** garage value badges from $100k to $100M.
- **Garage:** search, sort (highest/lowest/newest/type), rarity filters, detail page with the value breakdown, fun fact, delete.
- **Share cards:** a 1080×1350 image of any spot with your garage value.
- **Leaderboard:** Game Center (garage value and car count) plus your local records.

## Setup
1. Install `Curbside.ipa` from the GitHub Actions run or release (sideload with Sideloadly, AltStore or SideStore).
2. Open **Settings** (gear icon) and paste an Anthropic API key from console.anthropic.com → API Keys. It's stored in the Keychain. Each scan is one Claude request billed to that key; pick Opus 5.5 (most accurate, default), Sonnet 5.5 or Haiku 5.5 (cheapest).

### Game Center leaderboard
Game Center needs the app signed with your own Apple Developer team, the Game Center capability, and two leaderboards in App Store Connect: `curbside.garage_value` and `curbside.car_count`. Without that (e.g. sideloaded), the Leaderboard screen shows your local records.

## Build
`brew install xcodegen && cd Curbside && xcodegen generate`, then open `Curbside.xcodeproj`. Every push that touches `Curbside/` builds an unsigned IPA in GitHub Actions; pushes to `main` also publish a `curbside-v1.0.N` release.

All data (cars, photos, streaks) stays on the phone; only the scan photo is sent to the Claude API for recognition.

## Web version
`web/index.html` is the same game as a Claude artifact page: https://claude.ai/artifact/5qCSg49xQFuFEH7tYd7RTe
- Car recognition runs on each player's own Claude account (no API key).
- Each player's garage is saved privately to their account; a shared leaderboard ranks everyone the page is shared with (Contributor access needed to post a score).
- The page can't open a live camera, so "Take photo" uses the phone's camera picker, then you hold to scan the photo.
