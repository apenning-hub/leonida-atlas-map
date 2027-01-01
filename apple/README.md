# Leonida Atlas (Apple app)

SwiftUI app for macOS, iPadOS and iOS 26. Unofficial fan project. Not affiliated with or endorsed by Rockstar Games or Take-Two Interactive.

## Build

Needs Xcode 26 and [XcodeGen](https://github.com/yonaskolb/XcodeGen). Run these in `apple/`; nothing here needs signing.

```
brew install xcodegen
xcodegen generate

# Mac
xcodebuild build -scheme LeonidaAtlas -destination 'platform=macOS' -derivedDataPath build-mac -skipPackagePluginValidation
open build-mac/Build/Products/Debug/LeonidaAtlas.app

# iPhone and iPad simulators
xcodebuild build -scheme LeonidaAtlas -destination 'generic/platform=iOS Simulator' -derivedDataPath build-ios -skipPackagePluginValidation EXCLUDED_ARCHS=x86_64
xcrun simctl boot 'iPhone 17'
xcrun simctl install booted build-ios/Build/Products/Debug-iphonesimulator/LeonidaAtlas.app
xcrun simctl launch booted io.github.leonidaatlas.LeonidaAtlas

# iPhone and iPad devices, unsigned (to check that it compiles)
xcodebuild build -scheme LeonidaAtlas -destination 'generic/platform=iOS' -derivedDataPath build-dev -skipPackagePluginValidation
```

The simulator has to run iOS 26 or later; the app won't install on older ones. `EXCLUDED_ARCHS=x86_64` belongs on the command line: the project's own setting doesn't reach the MLX package, which would then be compiled a second time for Intel. Leave it out on an Intel Mac. `build` and `build-*` are ignored by git.

## Tests

```
xcodebuild test -scheme LeonidaAtlas -destination 'platform=macOS' -derivedDataPath build-mac -skipPackagePluginValidation
xcodebuild test -scheme LeonidaAtlas -destination 'platform=iOS Simulator,name=iPhone 17' -derivedDataPath build-ios -skipPackagePluginValidation EXCLUDED_ARCHS=x86_64
```

The simulator tests need developer mode on the Mac (`DevToolsSecurity -status`; turn it on once with `sudo DevToolsSecurity -enable`). Without it they never start and `xcodebuild` waits for ever. To run them without it, change `test` to `build-for-testing` above, then start them in a booted simulator:

```
xcrun simctl spawn booted "$(xcode-select -p)/Platforms/iPhoneSimulator.platform/Developer/Library/Xcode/Agents/xctest" "$PWD/build-ios/Build/Products/Debug-iphonesimulator/LeonidaAtlasTests.xctest"
```

`-stress 1` as a launch argument drives the map along a fixed path for 15 seconds, prints frame times and quits; add `-stressPins 1` to have every place on the map at once.

`-skipPackagePluginValidation` is needed on the command line (and in CI) because the MLX package ships a build plugin. Xcode asks once to trust it.

The map is a set of 1024-px picture blocks in `../tiles`, bundled as folder references (`tiles/terrain` isn't used here and stays out), in two styles (Settings → Map style, `MapStyle`): the Game map (`tiles/game`, gtadb.org's JPEG tiles of the in-game map, zoom 2 to 5 used here, the default; shown darker in dark appearance) and Atlas drawn (`tiles/day` and `tiles/night`, WebP, made by `tools/render_tiles.py` from `data/map.json` and `vector.json`, zoom 0 to 6). Without `tiles/game` the app uses Atlas drawn. District borders are drawn over the pictures on the device (`MapOverlay.swift`); names and road shields are layers over the map, the same size at every zoom (`MapLabels.swift`); from far out the pins are counted in numbered groups that keep clear of the names (`MapPins.swift`); `roads.json` is used for routes and drive times.

## Rockstar's art (`../fanart`)

The postcards and their lettering, Cal, the game's map icons and the stickers of cars, weapons and animals are Rockstar Games' artwork, used without a licence (`../fanart/README.md`; the app says so under Settings → About). They all stay in that one folder, and a build step copies it into the app. Delete the folder and the app still builds and works, with our own drawn titles and pins, and without stickers, postcards and Cal.

`Sources/Data/Fanart.swift` is the only way to the pictures: it says what's there, decodes off the main thread and keeps at most 64 MB. Use it as `Fanart.shared`, or `Fanart(root:)` in a test. The regions' lettering and where it stands on the map are in the same file (`Region`), which car wears its sticker from how far out is `Stickers.room` (`MapPins.swift`), and everything Cal says is in `Sources/Chat/Cal.swift`: always a joke, under an answer and never in it. `Tests/FanartTests.swift` checks all of that, with and without the folder.

To see it: `-demo visit -set vicecity` (a postcard), `-demo passed` (the banner, then Cal), `-demo settings`, `-filters '(vehicle)' -cam '"-7296,470,0.9"'` (stickers; the extra quotes are for the minus sign).

## Signing

`project.yml` builds without signing (`CODE_SIGNING_ALLOWED: NO`). To run on a device, set `DEVELOPMENT_TEAM` and remove the three code-signing-off settings, then change the bundle id if needed. The `com.apple.developer.kernel.increased-memory-limit` entitlement (`Config/iOS.entitlements`, iOS device builds only) needs a signing team; without one the on-device model may hit the default memory limit on phones.

## Chat engines (Settings)

Quick answers (offline, default), Apple Intelligence, Anthropic (direct), any OpenAI-compatible endpoint (OpenAI, OpenRouter, Ollama, LM Studio), and on-device MLX. API keys live in the Keychain, never in UserDefaults. Local endpoints use `NSAllowsLocalNetworking`. MLX models download only after you pick one and confirm the size dialog; MLX is unavailable in the iOS Simulator. `mlx-swift-lm` is pinned to exactly 2.31.3.

Quick answers has one set of rules for the web and Apple apps: `../web/answers.js`, bundled here and run in JavaScriptCore (`Sources/Chat/QuickAnswers.swift`, which adds the drive times and what you've ticked off). Change the rules there, then check both apps against `../tools/questions.json` and the data:

```
node ../tools/check_answers.mjs                                  # the web app, in headless Chrome (about 25 s)
TEST_RUNNER_ANSWERS=/tmp/answers.json xcodebuild test …          # the tests save the Mac app's answers
node ../tools/check_answers.mjs -a /tmp/answers.json
```

Both runs also compare every number in the panel with the data: each kind of place in each area, both sorts of 100%, and the missables and tips of each chapter. What's in an area, and what counts, has one rule in each app: `inDistrict` and `isCounted` in `../web/answers.js`, `within` and `counts` in `Sources/Data/AtlasData.swift`.
