# Design.md

Wave's design-system contract — tokens, components, tone of voice, and UX rules. This file is source-of-truth for the visual + interaction language. Implementation lives in `Wave/DesignSystem/`; this doc explains *intent*.

## North Star

**Liquid Vibes** — calm, content-first reading. Liquid Glass lives only in system chrome (navigation bar, tab bar, toolbars, floating controls), never inside content; cards and rows are plain surfaces. Light: white/orange. Dark: the page follows the active reading theme, cards sit one step lighter than the page. iOS 26-native-first; iOS 18.6 only as explicit fallback when a native API is missing.

- **Apple system components first.** Use `TabView`, system bars, native glass APIs, `NavigationStack`, `NavigationSplitView` before reaching for custom controls. Custom visuals only when no native equivalent exists.
- **Reading is the product.** Every chrome decision (toolbars, glass, animation) must give way to the reader. Only two screens go full-bleed: the reader and the Daily Digest cover.
- **Local-first feel.** No spinners on cached content. No loading shimmers where SwiftData can answer synchronously.

## Color System

App chrome accent is user-selectable via six presets (Orange default, Blue, Green, Purple, Red, Teal) under Erscheinungsbild. `WaveApp` applies `.tint(preset.tintColor)` and `\.waveAccentFill`; `DesignTokens.Colors.accent` resolves to `Color.accentColor`. Reading themes keep their own accents and do not follow the chrome preset. Chrome captions prefer `DesignTokens.Colors.textSecondary` over system `.secondary` for WCAG AA.

| Token | Light | Dark | Use |
|---|---|---|---|
| `accent` | preset tint | preset tint | Controls via root `.tint` → `Color.accentColor`. |
| `accentSecondary` | accent @ 85% | accent @ 85% | Hover/highlight state, gradient endpoints. |
| `waveAccentFill` | preset solid | same solid | Pills/buttons/badges with white labels (`onAccent`); via environment only. Never put white labels on `accent`: it turns light in dark mode. |
| `background` | `.white` | reading-theme page | App root follows the active reading theme; values here are the Light theme. |
| `surfacePrimary` | `.white` | one step lighter than `background` | Card / list-row body. In dark mode cards are lifted above the page, never darker. |
| `surfaceSecondary` | `#F5F5F5` | `#1A1A1A` | Filter chips, secondary panels. |
| `surfaceTertiary` | `#EBEBEB` | `#222222` | Decorative containers, separators. |
| `success` / `warning` / `error` | `.green` / `.orange` / `.red` | same | Semantic only. `warning` stays orange — not tied to the user accent. |

Implementation: `AppAccentPreset` + `Wave/DesignSystem/DesignTokens.swift` → `Colors`. Picker: `AccentPresetPickerView` in Appearance settings. Key `appAccentPreset` survives local reset.

## Reading Themes

Six themes drive the **reader body** and the page background of the app (`WaveBackground`), not its controls. Light: Light (default), Sepia, Paper. Dark: Dark, Forest, Ocean. Themes filter by current `colorScheme` — light mode sees only light themes, dark mode only dark themes. Auto-flip when iOS switches via sunset schedule (`AppearanceAutoSyncModifier` at WaveApp root).

Source of truth: `ReadingTheme` enum in `Wave/Models/` + `@AppStorage(Constants.UserDefaultsKeys.readingTheme)`. In dark mode `WaveBackground` adds a subtle tint of the theme's accent.

Reader font lives in parallel: `ReaderFontFamily` (five families — SF Pro (default), New York, Georgia, Palatino, SF Mono). The selected font applies **globally** across the app's content views, not just the reader.

## Typography

Semantic scale, system fonts at the chrome layer, themed serif/sans for the reader body.

| Token | Size · Weight | Use |
|---|---|---|
| `display` | 42 · bold, fixed | Splash only. |
| `headline` | `.headline` | Section heads on settings, profile. |
| `title` | `.headline` | Card titles, article-list rows. |
| `body` | `.callout` | App body. |
| `label` | `.subheadline` · medium | Button labels, control captions. |
| `caption` | `.caption` | Time stamps, secondary meta. |
| `smallCaption` | `.caption2` | Tab badges, micro-meta. |

Reader article headline: **24pt heavy** (`.chromeFont(fontFamily, size: 24, weight: .bold)`, `readingTheme.textColor`) — magazine-style, not system-list-style. It sits **below** the hero image in the reader body, not as an overlay; the hero image carries only the source label + reading-time pill (orange/white on the gradient). The hero/no-hero paths share this headline styling.

Localization: `LocalizedStringKey` everywhere user-facing. Helper components (`StatRow`, `PolicySection`, `BulletPoint`, `FAQItem`) take `LocalizedStringKey`, not `String`, so all literal call sites auto-localize. Dynamic Type supported throughout (the article headline is full-bleed reader text, so it honours all sizes); pin only where layout truly breaks.

Implementation: `DesignTokens.Typography`. Chrome text in the reader's font family uses `.chromeFont(_:size:weight:)`, which follows the environment's `dynamicTypeSize`; text that must stay fixed uses `designUIFont`.

## Spacing + Radius + Shadow

| Spacing | px |  | Radius | px |  | Shadow | radius / opacity / y |
|---|---:|---|---|---:|---|---|---:|
| `xs` | 4 |  | `sm` | 8 |  | `light` | 8 / 0.05 / 2 |
| `sm` | 8 |  | `md` | 12 |  | `medium` | 12 / 0.10 / 4 |
| `md` | 12 |  | `lg` | 16 |  | `heavy` | 16 / 0.15 / 8 |
| `lg` | 16 |  | `xl` | 20 |  |  |  |
| `xl` | 20 |  |  |  |  |  |  |
| `xxl` | 24 |  |  |  |  |  |  |
| `xxxl` | 32 |  |  |  |  |  |  |
| `xxxxl` | 40 |  |  |  |  |  |  |

Reader horizontal padding is **18pt** (between `lg` and `xl`) — intentional outlier for hand-feel on long-form reading.

Implementation: `DesignTokens.Spacing` / `CornerRadius` / `Shadow`.

## Liquid Glass

iOS 26 uses native glass APIs (`.glassEffect`, `.buttonStyle(.glass)` / `.glassProminent`). iOS 18.6 falls back to materials via the **same tier model**, so call sites never branch on iOS version.

No glass inside list rows: one glass layer per scrolling card took Home from about 84 to 36 fps on iPhone Air. Rows use plain fills; glass belongs on floating chrome.

Four tiers, picked by *what's behind the surface*:

| Tier | Fallback material | Border / highlight | Use |
|---|---|---|---|
| `chrome` | `.ultraThinMaterial` | 0.13 / 0.20 | Tab bar, navigation chrome, overlay nav. |
| `control` | `.thinMaterial` | 0.11 / 0.14 | Buttons, filter chips, segmented controls. |
| `container` | `.ultraThinMaterial` | 0.090 / 0.10 | Larger floating panels. Not for cards (plain surfaces) and not for sheets (system glass, see UX Rules). |
| `emphasis` | `.regularMaterial` | (varies) | Accent surfaces — paywall banner, primary CTAs. |

Implementation: `LiquidGlassStyle.style(for:)` + `LiquidGlassModifiers` + `GlassComponents`. Grouping via `waveGlassMorphID` (so adjacent glass surfaces flow rather than tile).

iOS 26-specific attenuation: softer depth than iOS 18.6 — reduced border/highlight/shadow intensity. This is intentional. Do **not** "fix" it to match 18.6.

## Components

The shared component layer lives in `Wave/DesignSystem/`. New screens consume from there; don't reinvent.

- **`GlassButton`** — system-first: `.buttonStyle(.glass)` / `.glassProminent` on iOS 26, Wave fallback rendering on 18.6.
- **`WaveLiquidGlassTabBar`** — custom tab bar for iOS 18.6 with auto-hide scroll tracker, top-lock at `contentOffset.y <= 6`, idle-show, threshold-hide. iOS 26 uses structural `Tab(...)` with `.tabBarMinimizeBehavior(.onScrollDown)`.
- **`ErrorComponents.RefreshErrorBanner`** — two-line banner (errorDescription headline + recoverySuggestion caption) for feed-refresh failures. Used in `ArticleListView`.
- **`ArticleSwipeActions`** — shared `.swipeActions()` set for article rows (read/unread, star, share, delete).
- **`WaveBackground`** — theme-aware screen background. Subtle accent gradient in dark mode only.
- **`ReaderHero` / `FloatingReaderNav` / `ReaderMetaRow` / `ReaderShareStrip` / `ReaderProgressBar` / `ExtractFulltextCard`** — reader-detail composition under `Wave/Views/Reader/`. See Architecture.md for the cinematic-spread layout intent. `FloatingReaderNav`, `ReaderShareStrip` and the meta row's share pill are the iOS 18.6 fallback only; iOS 26+ uses the system bars.

## Daily Digest

A finite "edition of the day", opened from the newspaper button in Home's top bar and presented full screen (newspaper layout with a magazine-style cover).

- **Cover:** the newest image story runs full-bleed beneath the bar, with the nameplate "Der Tag" and the date on top. Only the photo and its scrims extend under side bars and side margins (iPhone Duo, iPhone in landscape); text stays inside the safe area. Scrims belong to the text they protect, not to a fixed part of the photo. A day without any image opens with the plain nameplate instead.
- **Page:** newspaper sections separated by hairlines and small-caps labels ("Im Bild", "Kurz notiert", "Außerdem"). No cards, no shadows, no glass in content. Stories without an image become text briefs.
- **Layout follows the measured width**, never the device type: one column with two-up picture rows when narrow, three- and four-column rows from 620 pt. Accessibility text sizes halve the columns and drop side thumbnails.
- **Type and colour** follow the chosen reader font and the app page colours, like Home.
- **Read state** is never colour alone: a checkmark accompanies the dimmed headline.
- **End of the page:** a clear stop with one action, "Alle als gelesen markieren". Scrolling past an article never marks it read.

## Animation

Two springs cover 90% of cases:

| Token | Response · Damping | Use |
|---|---|---|
| `spring` | 0.30 · 0.70 | Standard UI interaction (button tap, sheet present). |
| `springBouncy` | 0.50 · 0.60 | Playful — onboarding cascades, splash. |

Liquid Glass control transitions use their own tuned springs (`LiquidGlass.controlStateAnimation` 0.30 · 0.86, `iconSwapAnimation` 0.26 · 0.84). Don't mix.

**Reduce Motion is honored everywhere.** `@Environment(\.accessibilityReduceMotion)` is the gate; onboarding cascades + splash particles + dashed-border rotations all branch on it.

Durations: `quick = 0.3s`, `standard = 0.5s`, `slow = 0.8s`. Don't invent custom durations.

## Iconography

SF Symbols only. No imported icon packs. Sizes from `DesignTokens.IconSize` (`sm 12` → `xxxl 56`). Reader bar actions use `bookmark`, `sparkles`, `ellipsis` (system back button on iOS 26+; `chevron.left` in the 18.6 floating nav); the bottom bar uses `square.and.arrow.up`, `doc.on.doc`, `star`. Home's reading-activity bar button uses the outlined `chart.bar` (the filled glyph looked too heavy next to the menu). Paywall banner uses `lock.doc.fill` (hard) / `lock.open.fill` (soft).

State changes via `.contentTransition(.symbolEffect(.replace))` where the symbol itself toggles (read/unread, star/unstar, bookmark/unbookmark).

## Tone of Voice

- **Primary: German (du).** Wave is German-first, English is parallel; ES/FR follow.
- **Sentence case** in UI strings — "Alle als gelesen markieren", not "Alle Als Gelesen Markieren" or "Mark all as read" with title case in English (use sentence case there too: "Mark all as read").
- **Action labels in imperative.** "Abonnieren" / "Subscribe", "Aktualisieren" / "Refresh", not "Abonnierung" / "Subscription".
- **Errors say what + what to do.** Two lines: headline (what happened) + caption (what the user can do). `RefreshErrorBanner` enforces this shape.
- **No emojis in chrome.** Emojis are allowed only where they carry meaning (flag emojis in language picker 🌐🇩🇪🇬🇧🇪🇸🇫🇷, splash/onboarding particles).
- **Never apologize in UI.** "Etwas ist schiefgelaufen" is banned — say what failed and offer a retry.

## UX Rules

- **No backup feature.** Locked decision. Don't reintroduce.
- **No server account system.** Auth = Sign in with Apple or guest. Never expose `signIn(email:password:)` outside `#if DEBUG`.
- **Sync gate: Apple-linked.** No Apple link = local-only mode, no spinners, no "syncing" UI.
- **One sync indicator.** Lives in `AccountSettingsView`. No tab-level sync badges, no scattered status text.
- **Read articles disappear from Home immediately.** Don't ask the user to refresh.
- **Reader is the destination.** Tap an article = full-bleed reader. No interstitial preview, no peek.
- **Reader always uses the system navigation bar** — with or without a hero image. The hero stays full-bleed under the bar; share, copy link and favorite move into a bottom bar. No custom glass discs over the image. Text fades softly under both bars (`scrollEdgeEffectStyle(.soft)`, top and bottom). iOS 26+ only; iOS 18.6 keeps the floating nav over the hero and the actions in the content.
- **Home greeting and actions live in the navigation bar** on iPhone as on iPad (iOS 26+; the 18.6 phone keeps them in the list), above one shared filter row that stacks when it no longer fits.
- **Sheets show system glass.** No custom sheet background (`presentationBackground`); `waveSheetPresentationStyle()` stays as the single hook and adds nothing.
- **Bookmark = "Später lesen" (`isReadLater`).** "Favorit" (bottom bar on iOS 26+, share strip and overflow menu on 18.6) = `isStarred`. These are *different* concepts — don't merge them.
- **Paywall is honest.** Detected hard or soft paywall surfaces a banner with "in Safari öffnen". No silent truncation, no shadow-paywall UX.
- **Preview-only summaries floor at 40 chars.** Sub-floor → hide the summary row entirely. `SummaryNormalizer` is the single gate.

## Platform UI Policy (recap)

- **iOS 26 native-first.** Build the native path first using Apple system components and APIs.
- **iOS 18.6 explicit fallback.** Only after the iOS 26 path is defined and shipped.
- **No custom imitation of native.** If iOS provides it (TabView, NavigationStack, glass APIs), use it. Don't reimplement.
- **iPad: NavigationSplitView, three columns by default** (two columns selectable in the layout menu) via `iPadSidebarView`, branched on `horizontalSizeClass` in `ContentView`. Drag & drop for feed organization. Keyboard shortcuts: `⌘F` search, `⌘,` settings, `⌘1` home, `⌘2` saved, `⌘3` feeds management (no `⌘R`/arrow-key nav yet). Sidebar: Home → Feeds (management = `FeedsTabView`) → Gespeichert → Suche; feed/folder quick list remains for reading. Folder icons carry the folder's own colour, as in the feeds list; only on the solid accent highlight they take the row's foreground, on the pale one the colour stays. As a drop target, name and icon turn to the accent colour; on the solid accent highlight the icon keeps the row's foreground, where an accent icon would be invisible.

## Where to look in code

| Concern | File |
|---|---|
| Tokens | `Wave/DesignSystem/DesignTokens.swift` |
| Liquid Glass tier model | `Wave/DesignSystem/LiquidGlassStyle.swift` |
| Glass modifiers | `Wave/DesignSystem/LiquidGlassModifiers.swift` |
| Shared components | `Wave/DesignSystem/GlassComponents.swift` |
| Error banner | `Wave/DesignSystem/ErrorComponents.swift` |
| Swipe actions | `Wave/DesignSystem/ArticleSwipeActions.swift` |
| Reader spacing | `Wave/DesignSystem/ReaderSpacing.swift` |
| Reader composition | `Wave/Views/Reader/` |
| Theming hooks | `AppAccentPreset`, `ReadingTheme`, `WaveApp` tint + `AppearanceAutoSyncModifier` |
