# Leonida Atlas (Apple app)

SwiftUI app for macOS, iPadOS and iOS 26. Unofficial fan project. Not affiliated with or endorsed by Rockstar Games or Take-Two Interactive.

## Build

```
brew install xcodegen
xcodegen generate
xcodebuild -scheme LeonidaAtlas -destination 'platform=macOS' -derivedDataPath build -skipPackagePluginValidation build
xcodebuild -scheme LeonidaAtlas -destination 'generic/platform=iOS Simulator' -derivedDataPath build -skipPackagePluginValidation build
xcodebuild test -scheme LeonidaAtlas -destination 'platform=macOS' -derivedDataPath build -skipPackagePluginValidation
```

`-skipPackagePluginValidation` is needed on the command line (and in CI) because the MLX package ships a build plugin. Xcode asks once to trust it.

The map is a set of 1024-px picture blocks in `../tiles`, bundled as a folder reference, in two styles (Settings → Map style, `MapStyle`): the Game map (`tiles/game`, gtadb.org's JPEG tiles of the in-game map, zoom 2 to 5 used here, the default; shown darker in dark appearance) and Atlas drawn (`tiles/day` and `tiles/night`, WebP, made by `tools/render_tiles.py` from `data/map.json` and `vector.json`, zoom 0 to 6). Without `tiles/game` the app uses Atlas drawn. District borders are drawn over the pictures on the device (`MapOverlay.swift`); names and road shields are layers over the map, the same size at every zoom (`MapLabels.swift`); `roads.json` is used for routes and drive times.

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
