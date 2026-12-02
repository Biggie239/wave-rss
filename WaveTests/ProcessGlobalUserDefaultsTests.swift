import Testing

/// Parent suite for every Swift Testing type that mutates `UserDefaults.standard`.
/// `@Suite(.serialized)` on a single suite does not serialize *other* suites;
/// nesting them here keeps `useICloudSync` / badge keys from racing.
@Suite(.serialized)
enum ProcessGlobalUserDefaultsTests {}
