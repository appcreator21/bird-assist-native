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
| `Media.bundle/` | species.json, the 829 main bird photos, the tall hero photos. range.bin, photos.json and credits.html are stored LZFSE-compressed (`*.lzfse`, read by `Catalog.data`). Thumbnails are made from the main photos on first launch (Caches/Thumbs). All commercial-use licences, MozJPEG quality 65 |
| `AssetPacks/BirdPhotos/` | the 4,637 More looks photos (named by iNaturalist photo id; list in photos.json): an optional download, not in the app. See "Offline photos" below |
| `Downloader/` | the Background Assets downloader extension (Apple-hosted asset packs) |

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
- Free: 4 photo IDs a day (only scans that find a bird), 10-bird life list (locked save card on #11),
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

## Offline photos and app size (1.2)
The app ships one main photo per bird. The 4,637 More looks photos (295 MB) are an Apple-hosted Background Assets
asset pack, `BirdPhotos`, download policy on demand. Onboarding (page 8) and Settings > Bird photos offer the download;
free and Pro both get every photo. Until it is downloaded, each look is shown from iNaturalist (`hi`/`url` in
photos.json) and kept in a 400 MB URL cache. Code: `Data/PhotoPack.swift`, `App/OfflinePhotos.swift`.
- Build the pack: `AssetPacks/make_pack.sh` -> `build/BirdPhotos.aar`. Upload it to App Store Connect (Transporter,
  or the app's Asset Packs page) before the build that uses it goes to TestFlight or review.
- Local test without App Store Connect: `xcrun ba-serve build/BirdPhotos.aar --host <mac ip>`, then point the device
  at it (Settings > Developer > Development Overrides, or `ba-serve url-override` on the device).
- The three Core ML models are 8-bit (per-block linear quantization, coremltools 9): photo block 128, sound and finder
  block 32. Against the 16-bit models: photo same top-1 on 100/100 test photos, sound 25/25 recordings, finder found
  the same birds on 100/100 photos. Release app: about 199 MB (was 603 MB).
