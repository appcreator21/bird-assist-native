# Bird Assist Native

The native app (SwiftUI, iOS 26+) for iPhone, iPhone Duo, iPad and Mac (Designed for iPad), bundle id `com.matthuber.birdassist.app`.
The web app in `../Bird Assist Commercial/app/static` is the reference for every screen and rule.
`../Bird Assist Commercial iOS` (Capacitor) is the fallback and is untouched. It uses the same bundle id,
so installing this app on a phone replaces that one.

Open `BirdAssist.xcodeproj`. Every file under `BirdAssist/` is part of the app automatically.

| Folder | |
|---|---|
| `App/` | app entry, tab bar (`RootView`), colours and button styles (`Theme`), confetti, debug hooks |
| `Home/` | home screen, hero slideshow, slide-to-scan / slide-to-listen (`SlideToAct`) |
| `Photo/` | crop with auto-framing, scanning screen, result |
| `ML/` | Core ML: photo ID (829 species, T = 0.75) and the bird finder (detect.js port) |
| `Data/` | `Catalog` (species.json, photos), SwiftData life list / streak days / recent scans |
| `Models/` | `.mlpackage` files from `../Bird Assist Commercial/coreml/c2_convert_mac.py` |
| `Media.bundle/` | species.json, 829 bird photos + thumbnails, the tall hero photos, and `looks/` (all 4,637 More looks, named by iNaturalist photo id; list in photos.json). All commercial-use licences. Every JPEG recompressed at the lightpress.pages.dev default (MozJPEG via jSquash, quality 75 - 10 = 65, no resize) |

Simulator note: Core ML runs on the CPU there (its GPU path returns zeros). Phones use the Neural Engine.

Debug launch hooks (Debug builds only), e.g.
`SIMCTL_CHILD_BA_OPEN=/path/photo.jpg xcrun simctl launch booted com.matthuber.birdassist.app`
- `BA_OPEN`: open a photo straight into the crop screen
- `BA_SELFTEST`: run a folder of photos through the Swift pipeline, writes `../swift_selftest.txt`

Swift pipeline vs ONNX on the 100 test photos (centre crop): same top-1 on 99/100.

## Pro and purchases (step 4)
- Products (must match App Store Connect): `com.matthuber.birdassist.pro.yearly` ($19.99/yr, 7-day free trial),
  `...pro.monthly` ($2.99), `...pro.lifetime` ($39.99, non-consumable). Subscription group "Bird Assist Pro".
- `Products.storekit` mirrors them for testing; the shared scheme uses it, so **Run from Xcode** to test purchases
  (Simulator or iPhone). Installing by command line uses the real App Store, where the products don't exist yet.
- `App/Purchases.swift` (StoreKit 2), `App/Pro.swift` (free rules + paywall), Redeem a code = Apple offer/promo codes.
- Free: 4 photo IDs a day (only scans that find a bird), 10-bird life list (locked save card on #11), first 2 More looks,
  Sound ID behind the paywall. Debug builds: long-press the logo on Home to toggle Pro.

## Widgets
`Widgets/` target (BirdAssistWidgets.appex): Streak (small, lock screen) and Today's challenge (small, medium). Data via
App Group `group.com.matthuber.birdassist` (`Data/WidgetData.swift`); photos read from the app's Media.bundle.
Streak reminder: `App/StreakReminder.swift`, 7 pm on an at-risk day, permission asked at a 2-day streak.

## Bigger screens (1.1)
iPhone, iPad and Mac share one target (`TARGETED_DEVICE_FAMILY = 1,2`, `SUPPORTS_MAC_DESIGNED_FOR_IPHONE_IPAD`). iPhone stays
portrait; iPad turns every way. Layouts go by the width they get, never by the device (`App/Adaptive.swift`: `Wide.two` 640
for two columns, `Wide.roomy` 900 for the split hero, `Wide.page` 1240 max content width), so split view, Stage Manager, a
resized Mac window and the iPhone Duo (466 x 678 closed, 951 x 669 open) all work. Big flows use page-sized sheets.
Also: drag a photo onto the app to identify it, menu bar commands and shortcuts (`BirdCommands` in `BirdAssistApp.swift`),
and the word "iPhone" in the UI follows the device (`Device.name`).

More debug hooks: `BA_FRAME=1376x1032` lays the app out in a window of that size (landscape iPad, Mac window) scaled to fit
the Simulator; `BA_TAB=sound|list`, `BA_SPECIES=<slug>`, `BA_TRAITS=/path` (logs size classes). The Simulator now lives in
Xcode's Device Hub, which has the Duo's Closed / Partially Open / Open buttons.
iPad App Store screenshots: `AppStore/make_screenshots_ipad.py` from `AppStore/raw-ipad/`.
