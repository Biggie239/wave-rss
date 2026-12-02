# Wave

Wave is a local-first RSS reader for iPhone and iPad, built with SwiftUI, SwiftData and the native iOS 26 glass APIs. Your articles, reading progress and statistics stay on your device; only your feeds, folders and reading profile sync through your own iCloud account.

Get the app on the App Store. This repository is the public source mirror of each released version. Development happens in a private repository, and every release arrives here as one commit.

## Building

Requirements: Xcode 27 or later. The app runs on iOS 18.6 and later and uses the native iOS 26 design where it is available.

1. Open `Wave.xcodeproj`.
2. In the `Wave` target, set your own development team and bundle identifier.
3. iCloud sync and Sign in with Apple need a paid Apple Developer account and a CloudKit container that you own. Change the container in two places: `Wave/Wave.entitlements` and `containerIdentifier` in `Wave/Utilities/Constants.swift`. Without a paid account, remove the iCloud and Sign in with Apple capabilities; Wave then runs local-only, and guest mode works without signing in.
4. Build and run the `Wave` scheme.

Run the unit tests on a simulator:

```sh
xcodebuild test -project Wave.xcodeproj -scheme Wave -only-testing:WaveTests \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro'
```

Make an unsigned device build:

```sh
xcodebuild build -project Wave.xcodeproj -scheme Wave -configuration Release \
  -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO
```

Real-world article fixtures from third-party feeds are not part of this mirror, so the tests that need them are skipped.

## Documentation

[Architecture.md](Architecture.md) describes data, sync, navigation and the technical rules; [Design.md](Design.md) describes the visual and UX rules. Both are the public version of the documents the app is developed with. The demo mode with invented content is described in [DemoContent/README.md](DemoContent/README.md).

## License

Copyright © 2026 Biggie239

The source code is licensed under the GNU General Public License, version 3 or (at your option) any later version (SPDX: `GPL-3.0-or-later`); see [LICENSE](LICENSE).
The name "Wave" and the app icon are excluded as trademarks under section 7 of the GPL; the icon artwork itself is GPL like the rest. If you publish a modified version, please give it a different name and a different icon, so nobody mistakes it for the official Wave app. See [NOTICE](NOTICE).
The demo photos in `DemoContent/` are CC0; see [DemoContent/CREDITS.md](DemoContent/CREDITS.md).

Third-party code keeps its own license:

- Swift packages used by the app: FeedKit (MIT) and SwiftSoup (MIT).
- Test target only: Mozilla Readability (`Readability.js`, Apache 2.0) and `JSDOMParser.js` (MPL 2.0); see `WaveTests/Vendor/MozillaReadability/VENDOR.md`.

## Contributing

Bug reports and ideas are welcome as issues. Pull requests are turned off, and code is not accepted; see [CONTRIBUTING.md](CONTRIBUTING.md).
