# Wave Architecture

## Core Principles
- Local-first behavior by default.
- Single-profile app model.
- Apple-linked CloudKit sync for a narrow data scope.
- UI platform policy: iOS 26 native-first implementation, then explicit iOS 18.6 fallback.
- Design policy: prefer Apple design language and system controls over custom imitation when native APIs are available.

## Sync Policy
- `Sign in with Apple` is the product gate for sync policy.
- If user is not Apple-linked: `useICloudSync = false`.
- If user is Apple-linked: `useICloudSync = true`.
- Settings-based policy changes keep restart requirement until a matching container exists. Dismissing the restart alert does **not** clear `syncPolicyRestartRequired`.
- Apple unlink hot-switches to a local-only container via `DataResetManager.ensureLocalOnlyContainer` (same path as local reset). Reload failure keeps the restart flag for the next launch.
- Onboarding uses runtime hot-switch first (timeout fallback to next launch).
- `appleAccountLinked` is a UserDefaults mirror of Apple-link status for launch. A **missing** key is unknown (legacy, or cleared by iCloud wipe so CloudKit can export deletes). An explicit `false` detaches CloudKit before the first container is built.

## Data Ownership Model

### iCloud-Synced
- `RSSFeed`
- `Folder`
- `SyncedProfile` — slim card keyed by Apple User ID (`displayName` + avatar bytes + LWW timestamps). Local `User` stays the prefs/onboarding anchor; name and image are mirrored via `ProfileSyncService`. Never syncs email, prefs, or `hasCompletedOnboarding`. A name/photo typed in onboarding but not yet confirmed (kept after a returning-user adoption) is `User.nameIsProvisional`/`imageIsProvisional` and is pushed with `ProfileSyncService.provisionalStamp` (1970-01-01T00:00:01Z): it fills only undecided card fields, comes back after a reinstall, and every real value beats it in pull and duplicate merge.

### Local-Only
- `Article`, `ReadingProgress`, `ReadingProfile`, `ReadingStats`, `User`
- `FeedLocalState` — per-feed unread counter keyed by `RSSFeed.id` (not a relationship). `feedID` is unique on the local store. Collapse of extra rows is unsaved-context hygiene only; after save, unique is authoritative.
- App preferences (`UserDefaults`)

## SwiftData Container Layout
`ModelContainerFactory` builds split configurations:

1. Cloud configuration
- schema: `RSSFeed`, `Folder`, `SyncedProfile`
- `cloudKitDatabase`: `.automatic` when `useICloudSync == true`, otherwise `.none`

2. Local configuration
- schema: `Article`, `ReadingProgress`, `User`, `ReadingProfile`, `ReadingStats`, `FeedLocalState`
- `cloudKitDatabase`: `.none`

Store files and recovery:
- Which files hold the two stores is `StoreFileNames` (one UserDefaults value; default `WaveLocal`/`WaveCloud` keeps the original `ModelConfiguration` initializer). Every disk open — launch, `reloadCurrent()`, App Intents via `current`, the BG task — goes through `makeModelContainer`, which reads these names.
- If launch cannot open the stores even without CloudKit, `recoverUnreadableStore` lets SQLite judge each store (read-only `quick_check`, 2 s budget). Only a **provably corrupt** store is replaced: the file stays untouched as the backup and the store switches to a fresh, uniquely suffixed name. Nothing is moved or deleted. Unknown causes (full disk, failed migration, check out of time) run the launch in memory without touching files; stores that cannot be checked (locked, I/O) keep the old stop.
- `ModelContainerFactory.isRunningInMemory` marks the in-memory last resort until a successful `reloadCurrent()`. A pending local wipe is not acknowledged against it.
- "Delete all data" (`DataResetManager.wipeAllContent`) removes retired store files first (exact names, never an active one) and throws before deleting rows if that fails.
- Do not reintroduce moving store files: it caused split stores and failed rollbacks.

Failure paths for store, save, reset and recovery changes. Every change to these paths answers each row; a new failure mode adds a row.

| Failure | Allowed state afterwards |
|---|---|
| Open fails for an unknown cause (full disk, migration, check out of time) | Launch in memory; no file touched; no recovery state written |
| Store cannot be checked (locked, I/O error) | Old stop; no file touched |
| Store is provably corrupt | Old file kept as backup; fresh, collision-free name; nothing moved or deleted |
| Writing the recovery state or the new store names fails | No switch; next launch sees the previous names |
| Recovery state is incomplete or unreadable | Treated as "not recovered"; never unlocks an open |
| Reload after a recovery fails | Recovery state and pending notice survive; no "fixed" message |
| In-memory fallback is active | A pending local wipe is not acknowledged; the notice is not lost |
| Sync policy or container changes while recovery state exists | State is re-checked against the new container, not reused |
| Deleting retired store files or backups fails | Reset throws before any row is deleted; no success message |
| Tests touch recovery or backup folders | Only their own temporary folders, never the shared ones |

Saving:
- No `try? context.save()`. Use `context.save(.userAction | .background, "action", center:)` or `SaveReporting.perform`. Every failure is logged; `.userAction` failures show the acting window's `SaveFailureCenter` notice (one per `ContentView`, passed via optional environment). Never `rollback()` the shared main context to undo a single operation.
- DEBUG launch argument `WAVE_SIMULATE_SAVE_FAILURE` fails every user-action save to check the notice on a simulator.

## Article ↔ Feed Link
- `Article.feedID: UUID?` is used instead of model relationship.
- Feed deletion performs explicit article cleanup by `feedID` and removes the matching `FeedLocalState` row.

## Startup + Migration
- Existing architecture migration (`SyncMigrationManager`) remains in place.
- `SyncPolicyLaunch.prepareDefaultsBeforeContainer()` runs **before** `ModelContainerFactory.current`: pending local wipe and an explicit Apple-unlink both force `useICloudSync = false` so the first container is not CloudKit-backed against a local policy.
- Additional startup policy enforcement in `WaveApp` still aligns SwiftData `User` to the Apple-linked policy **after** the container exists. If that pass still has to correct policy, `syncPolicyRestartRequired` stays set because the just-built container is stale; otherwise the flag is cleared.
- A non-destructive policy migration marker tracks rollout.
- Startup no longer performs CloudKit zone cleanup.
- Reinstall/startup must not delete remote feed/folder data.
- **Duplicate-article backfill is deferred past the first frame** via `BackfillExecutor` (`@ModelActor`, owns a non-Main `ModelContext`), spawned once-per-process from `WindowGroup.onAppear` behind an `OSAllocatedUnfairLock<Bool>` guard. The guard is process-scoped (not scene-scoped) so iPad/macOS multi-window installs run the backfill exactly once. `DuplicateArticleBackfillManager.run(...)` itself is `nonisolated` — a pure data operation over the passed-in context.

## Runtime Activation (Onboarding)
- `WaveApp` owns `AppContainerRuntime` as dynamic container host.
- Onboarding completion uses `OnboardingSyncActivationManager`:
  - checks `syncPolicyRestartRequired`
  - attempts runtime container reload (`ModelContainerFactory.makeModelContainer()`)
  - success: clears restart-required flag for current session
  - timeout/error: keeps restart-required flag and defers activation to next launch
- UX behavior:
  - short blocking splash while activating sync
  - no forced app exit in onboarding
- DEBUG launch argument `WAVE_UITEST_SKIP_ONBOARDING` finishes onboarding as a local guest for UI tests and refuses while `useICloudSync` is enabled; `WAVE_UITEST_IN_MEMORY` opens an isolated in-memory local container instead of disk stores.

## First-Sync Safety
- `InitialSyncGuardManager` gates first render on empty Apple-linked devices.
- A short splash waits for remote feed/folder pull (timeout fallback).
- Guard execution is bound to Apple-ID + guard-state changes in `ContentView`, so the guard cannot silently fail to start when UI state flips.
- Timeout uses a fixed per-run deadline (8s) to avoid re-trigger loops that could keep splash visible indefinitely.
- On timeout, guard completion is marked and UI proceeds; the splash is one-time per Apple-ID completion key.
- Goal: prevent premature local-empty workflows during first CloudKit convergence.
- **Returning-user probe (`ReturningUserProbeManager`):** runs at Apple link + successful container activation (onboarding profile step and Settings link). If remote feeds/folders/`SyncedProfile` arrive within ~8s, onboarding is completed and category seeding is skipped. Timeout ends only the blocking overlay; **stille Nachübernahme** keeps applying cloud profile onto local placeholders in the background.
- Feed subscribe dedups by canonical URL so seeding + cloud pull cannot create duplicate feed rows.
- **Live sync needs push:** CloudKit announces remote changes through silent pushes. `Wave.entitlements` therefore carries `aps-environment` next to the `remote-notification` background mode. Without the entitlement that notification path is missing and cross-device imports can stay delayed (observed: a folder created on iPad reached the iPhone only after a relaunch). The pushes are silent — no permission prompt, no `registerForRemoteNotifications` call of our own; SwiftData's managed CloudKit mirroring handles them. The file says `development`; Xcode derives the final value from the provisioning profile, and TestFlight / App Store builds use `production`. Sync stays opportunistic: a push does not guarantee immediate delivery.
- **Release note (schema deploy):** Production never creates record types or fields on demand — only Development does. Every new record type **and every new stored property or relationship** on `RSSFeed`, `Folder` or `SyncedProfile` needs a Production schema deploy before release; otherwise CloudKit rejects the upload of each record that carries the new field. A field first appears in Development only once a Debug build has actually exported a non-nil value for it, so rarely-set fields can be missing in both environments.
- **Schema deploy procedure:** export both environments with `xcrun cktool export-schema` and diff them against the models. Add missing fields to Development (`cktool import-schema`, or one Debug sync run), then promote via CloudKit Console → **Deploy Schema Changes…**. `cktool` cannot validate or import against Production (`endpoint not applicable in the environment 'production'`). Deployed fields cannot be removed from Production.

- **Release note:** `FeedLocalState` is local-only — no CloudKit Production schema deploy. Existing production `CD_RSSFeed` records may still carry historical `unreadCount` bytes; the app neither reads nor writes that field. Do not migrate or delete it remotely. Local `feedID` uniqueness is the persisted invariant for this new type; it is not a CloudKit unique constraint and not a migration of persisted duplicate local rows.

## Color System
- High-contrast adaptive palette: white/orange (light) + OLED black/orange (dark).
- Defined in `DesignTokens.Colors`:
  - `background`: white (light), black (dark)
  - `surfacePrimary`: white / #111111
  - `surfaceSecondary`: #F5F5F5 / #1A1A1A
  - `surfaceTertiary`: #EBEBEB / #222222
  - `accent`: `.orange` — used for unread badges, active controls, accent highlights
  - `accentSecondary`: #FF8C42 / #FF9F5A
- `Color(light:dark:)` convenience initializer for adaptive colors.
- Legacy gradients retained as subtle orange tint overlays (non-distracting on both modes).
- `LiquidGlassModifiers` adapts for dark mode: orange highlights replace white, overlay opacity scaled to 50%.

## Navigation Architecture
- iOS 26: 5-tab `TabView` — Home, Feeds, Saved, Settings, Search (rightmost).
- iOS 18.6 fallback: 4-tab custom `WaveLiquidGlassTabBar` — Home, Feeds, Saved, Settings + search button → sheet.
- Per-view search toggles removed; all search goes through the global SearchView.
- `trackScrollDirection` is no-op on iOS 26 (native `.tabBarMinimizeBehavior` governs).

## Article List Architecture
- HomeView, ArticleListView, FolderArticlesView use SwiftUI `List` (not `ScrollView/LazyVStack`) for native swipe action and pull-to-refresh support.
- List styling: `.listStyle(.plain)`, `.scrollContentBackground(.hidden)`, `.listRowBackground(Color.clear)`, `.listRowSeparator(.hidden)` to preserve custom glass-morphism card appearance.
- `.articleSwipeActions()` modifier provides leading (Read Later) and trailing (Mark Read/Unread) swipe actions.
- `.refreshable` on List provides native pull-to-refresh with feed-by-feed concurrent refresh via `FeedManager.refreshAllFeedsWithResult()`. After `URLSession.data` returns, XML/FeedKit parse hops off the main actor via `RSSParser.parseOffMain` (`@concurrent`); article inserts stay on `ModelContext`. Full-text extract in `ArticleFullTextService` and offline download in `OfflineManager` use `ArticleExtractor.extractOffMain` the same way.
- Card preview images load through `RetryingAsyncImage` → `FeedImageDownsampler`. Network I/O may suspend on the caller; ImageIO decode/thumbnail work runs behind an explicit `@concurrent` boundary so it leaves the main actor under `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`. Byte cache remains `URLSession`/`URLCache`; decoded thumbnails are not cached across card reuse.
- Feeds that ship no media in RSS (e.g. ESPN) get `imageURL` via Open Graph: post-subscribe/refresh prefetch up to `maxOGImageArticles` (100) then byte-warm. Visible cards without an image enqueue through `ArticleOGImageResolver` (max 2 concurrent HTML fetches, pending capped, `generation` re-arms after pull-to-refresh). Persistence is by article ID on `ModelContext`, not card closures.

## UX Baseline

### Liquid Glass System
- Wave now uses a tiered liquid-glass design system with iOS-version fallback:
  - iOS 26+: native SwiftUI glass (`glassEffect`, `GlassEffectContainer`)
  - iOS 18.6 fallback: material-based rendering with matched borders/highlights/shadows
- Implementation rule: define and validate the iOS 26 native path first, then add iOS 18.6 fallback path.
- Shared tiers:
  - `chrome` (global navigation/tab shell)
  - `control` (buttons, toggles, pickers, fields)
  - `container` (cards, rows, section panels)
  - `emphasis` (active/selected pills)
- Shared implementation lives in:
  - `Wave/DesignSystem/LiquidGlassStyle.swift`
  - `Wave/DesignSystem/LiquidGlassModifiers.swift`
- App surfaces are migrated to these modifiers; direct per-screen material styling is now treated as an exception and should be replaced during normal touch-ups.
- On iOS 26, `waveLiquidGlass` uses native glass with full tier token values; iOS 18.6 keeps material fallback treatment.
- System-owned context-menu chrome remains platform-controlled and is intentionally not force-styled.
- HomeView puts greeting and actions in the navigation bar on iOS 26+ on every device; the iOS 18.6 phone hides the bar and keeps them inline. The reader uses the system bar with and without a hero on iOS 26+, with share, copy link and favorite in a bottom bar; iOS 18.6 keeps the floating nav over the hero. Other views follow system adaptive nav bar behavior.

### Settings
- One account-level sync status indicator.
- No manual iCloud sync toggle.
- Apple-linked users can run manual soft refresh (`Jetzt synchronisieren`) without restart.
- Manual soft refresh does not delete data and does not force push/pull direction.
- OPML export in Settings/Import views uses native `fileExporter` (save dialog), not share-sheet export.
- Reader settings expose background refresh transparency:
  - `Letzte Ausführung` (attempt timestamp)
  - `Letzter Erfolg` (successful run timestamp)
  - iOS background-refresh availability hint (when disabled/restricted)
- Manual sync UI feedback:
  - inline status toast (info/success/error)
  - success states auto-dismiss
  - last manual sync request timestamp is displayed
- Data management offers two destructive paths:
  - **Nur lokal zurücksetzen** — wipes every on-device SwiftData record (feeds, folders, synced profile card, articles, local unread counters, progress, profiles, users) after detaching CloudKit so deletes do not propagate. Sync is forced off; initial-pull / returning-user probe keys clear so a later Apple re-link re-waits for iCloud. Display prefs survive.
  - **Alles inkl. iCloud löschen** — wipes the live CloudKit-backed container, waits for a completed CloudKit **export** of the deletes, then detaches to local-only. Empty local cloud tables still wait (another device or a not-yet-imported zone may still have rows). Copy stays “Wird an iCloud gesendet…” until export succeeds; a timeout keeps `useICloudSync` on plus `pendingICloudDeleteExport` / `pendingICloudDeleteExportStartedAt` so the next launch does not turn CloudKit off and still filters export events to this wipe. Refuses the path when sync is off or a policy restart is still pending (live container may not be CloudKit).
- Apple link/unlink in Settings still uses explicit restart flow.

### Onboarding
- Flow: Welcome -> Profile/Apple -> Quick Setup -> Completion.
- No dedicated iCloud setup step.

### Home Refresh + Filter
- Home pull-to-refresh uses feed batch refresh with result accounting (success/partial/failure).
- Home refresh feedback is outcome-based instead of blind success.
- Home includes persisted read filter: `Ungelesen | Alle` (default: `Ungelesen`).
- Home article context menu includes directional bulk-read actions:
  - `Mark all above as read`
  - `Mark all below as read`
  - operates on currently loaded list order and unread-only targets, excluding the current item.
- **Home unread badge** is a sum over the denormalised local `FeedLocalState.unreadCount` of `showInHome`-feeds plus a `fetchCount` for orphan unread articles (`feedID == nil`) — never a full-table `Article` materialisation. `HomeUnreadCountAggregator.homeFeedSum(feeds:unreadCounts:)` (`nonisolated static`, lives in `Wave/Services/`) holds the pure aggregation logic. The aggregation trusts the denormalised counter, which means every mutator must keep it honest: `UnreadCountService.reconcileUnreadCount` after every refresh, per-mutation deltas in `markAsRead`/`markAsReadBatch`/`markAllAsRead`/`deleteArticle`, and `forceResetUnreadCounter` (which also marks the underlying articles read). A local reset deletes feeds entirely (after CloudKit detach), so no post-reset counter zero-out is required. `unreadCount` must not live on CloudKit `RSSFeed` — articles are local, so a synced counter lies across devices.

### Daily Digest

`DailyDigestView` is a full-screen cover over Home with its own `NavigationStack`; articles open inside it, also on the three-column iPad.

- **Local only.** An edition is built on demand from unread `Article` rows of the last 24 hours (`publishedAt`), filtered through `HomeSourceFilter` (all Home feeds or one folder) and the same cross-feed dedup as Home. Candidates are read feed by feed with source and time limits inside each fetch, so a busy feed or articles outside the source cannot push eligible ones out. Nothing is fetched from the network and nothing syncs.
- **Selection and placement are pure logic** in `DailyDigestComposer` (no SwiftData, unit-tested): feeds take turns so a prolific feed cannot fill the edition, capped at 24 articles; image stories get cover, top and picture places, the rest become briefs.
- **An edition is stable.** `DailyDigestStore` keeps it as JSON in `UserDefaults` (article IDs and their places), together with the chosen source. It is rebuilt only on request, on a source change, when it is older than 24 hours, or when it is empty (also when every article it pointed to is gone). Articles pruned since are dropped without reshuffling. A failed read is never stored as an edition. Both keys are wiped by a local reset.
- **Read state** goes through `FeedManager.markAsReadBatch` so the per-feed unread counters stay correct; Home drops read rows when the cover closes.

### Directional Bulk Read
- Shared helper `unreadDirectionalTargets(...)` computes above/below unread targets from rendered list order.
- `FeedManager.markAsReadBatch(_:)` applies bulk mark-read in one save cycle:
  - sets `isRead = true`
  - clears `isReadLater`
  - decrements per-feed unread counters safely
  - updates badge once

### Tab Bar Auto-Hide
- iOS 26+ now uses native structural `Tab(...)` model inside `TabView(selection:)`.
- iOS 26+ tab minimization is explicit: `.tabBarMinimizeBehavior(.onScrollDown)`.
- iOS 26 no longer uses Wave's custom tab-shell rendering path.
- iOS 18.6 keeps the custom fallback bar (`WaveLiquidGlassTabBar`) with `ScrollDirectionTracker` + `TabBarAutoHideEngine`.
- Auto-hide user preference toggle has been removed; fallback behavior is fixed-enabled.
- Fallback top-lock safety remains: when `contentOffset.y <= 6`, bottom tab bar is forced visible and hide accumulation is reset.

### Content Surface Policy
- Article cards were rebalanced for readability:
  - feed-title lookup is resolved by parent views (no row-local feed query in `ArticleCardView`)
  - read/unread differentiation uses semantic text color and metadata, not global row opacity dimming
  - card background is now calmer (`systemBackground`-based surface + subtle border/shadow) to avoid over-glassing long lists.
- Article cards are `Equatable` and rendered with `.equatable()` in list surfaces to reduce unnecessary redraws in long scrollers.
- Reader long-form text now renders on calmer `systemBackground` body surfaces (decorative glass kept to chrome/actions only).
- Search hierarchy mirrors this split:
  - chrome controls keep control-tier glass treatment
  - filter panel and result rows use calmer `systemBackground` cards for readability and depth separation.
- Search filter state badges are computed from `SearchFilters.activeFilterCount` / `SearchFilters.hasActiveFilters` to keep UI indicators deterministic.

### Control/Modal Policy
- `GlassButton` is system-first:
  - iOS 26: native `.buttonStyle(.glass)` / `.buttonStyle(.glassProminent)` with semantic tinting
  - iOS 18.6: existing fallback shape/material path
- Modal sheets use `waveSheetPresentationStyle()`:
  - iOS 26: no custom background or corner radius, so sheets show system glass.
  - iOS 18.6: unchanged platform default sheet presentation

## Reader Engine v2

### Reading Themes
- `ReadingTheme` model defines 6 built-in themes: Light (default), Dark, Sepia, Forest, Ocean, Paper.
- Each theme specifies background, text, accent, link and code colors and generates CSS for web content. The font is a separate setting (see Font System).
- Persisted via `UserDefaults` key `readingTheme` (Constants).
- `ThemePickerView` provides live-preview theme selection in Reader settings.

### Font System
- `ReaderFontFamily` enum: SF Pro (default), New York, Georgia, Palatino, SF Mono.
- Persisted via `UserDefaults` key `readerFontFamily`.
- Applied in `ReaderView` and `ContentBlockView` for consistent typography.

### Content Block Rendering
- `ContentBlock` extended with `.table`, `.embed`, `.video` cases.
- `ContentBlockView` renders tables, videos, and embeds natively in SwiftUI with theme-aware styling.
- `WebContentBlockView` provides inline `WKWebView` fallback for embed content requiring JavaScript.
- `ArticleExtractor` enhanced to extract `<table>`, `<iframe>`, and `<video>` tags into typed content blocks.

### Article Extraction Pipeline (SwiftSoup)
- Dependency: **SwiftSoup 2.6+** — pure Swift DOM parser (first SPM dependency in project).
- `ReadabilityExtractor` uses SwiftSoup DOM tree + scoring-based candidate selection. Replaces prior regex-based `DOMNode` parser.
- `ArticleExtractor` uses SwiftSoup CSS selectors for container matching, element removal, and meta tag extraction. Replaces ~400 lines of regex patterns.
- Class-token matching: class/id values split on whitespace + hyphens + underscores before matching against negative patterns. Prevents `article-content-header` from matching `header` while still catching `social-share-list` → "share".
- Hero image deduplication: `FeedManager.extractFullContent` filters leading `.image` blocks that match `article.imageURL` to prevent double-rendering.
- 4-tier fallback: Readability DOM scoring → SwiftSoup CSS container selectors → fallback selectors → paragraph extraction.
- Card preview-image selection (feed-mapping time, not full-content): `RSSMapper` runs a two-pass over a feed's items — collect each item's ordered image candidates (`media:thumbnail` → `media:content` → enclosure → all deny-passing `<img>` via `HTMLStripper`), then pick the first that is neither named chrome (`ImageFiltering` deny list + precise site-logo rule, query/proxy-aware) nor feed-wide boilerplate (`FeedBoilerplateImageFilter`: images recurring across most articles of a feed, e.g. a "subscribe" banner, with a feed-size-proportional threshold). Falls back to the first candidate so a card is never left blank.

### Favicon Pipeline
- Multi-source priority: RSS `<image><url>` / Atom `<icon>` → direct paths (8 common locations, apple-touch-icon first) → SwiftSoup HTML `<link rel=icon>` parsing → Google Favicon API (sz=128).
- Size-based icon selection from HTML link `sizes` attribute; prefers largest.
- Retry on feed refresh with persisted weekly cooldown via `RSSFeed.faviconLastAttempt`.
- HEAD-405 → ranged GET fallback for servers that reject HEAD requests.

### Appearance Auto-Sync
- `AppearanceAutoSyncModifier` on `WaveApp` root watches `\.colorScheme`.
- When iOS schedules a light/dark switch and `appearanceMode == "system"`, auto-flips `readingTheme` between `.light` and `.dark`.

## AI Summarization

### Architecture
- **iOS 26+ path:** `FoundationModelsSummary` uses Apple Foundation Models for on-device generative summaries.
- **Fallback path:** `ArticleSummaryService` uses `NLLanguageRecognizer` + `NLTokenizer` for extractive sentence-ranking summaries.
- **UI:** `AISummaryCardView` toggled via sparkles toolbar button in `ReaderView`.
- **Data:** `Article` model extended with `aiSummary: String?` and `estimatedReadingTimeMinutes: Int?` fields.
- All processing is on-device — no external API calls.

### Reading Time
- Estimated from word count at extraction time (200 words/minute).
- Stored on `Article.estimatedReadingTimeMinutes`.
- Displayed as badge on `ArticleCardView` in article lists.

## iPad Layout

### Navigation
- `ContentView` branches on `horizontalSizeClass`: `.regular` → iPad split (three columns sidebar → list → reader by default; two columns selectable via `IPadColumnLayoutMode`), `.compact` → iPhone tabs. A nil first-frame size class mounts neither graph (and does not claim an intent as iPhone).
- **iPhone Duo:** Widescreen open (hinge fully open, landscape, regular width) uses the iPad split. Book (open, portrait) and the outer display stay on the iPhone tab shell, including `tabBarOnly`. Tent has no layout of its own. Crossing between those shells clears iPhone paths and restores that window's last-opened article via its own `LayoutContinuityStore`. On iOS 27.1, fixed reader chrome reads live `reservedRegions`. Deployment stays 18.6. Tent still has no layout of its own. The add-feed sheet is presented by `ContentView` through the scene-owned `AddFeedPresentation`, above the swap, so the sheet and a typed address survive it; a sheet owned by one shell is dismissed with that shell. The Daily Digest follows the same rule through `DailyDigestPresentation`. Its readers do not report to `LayoutContinuityStore`, because they survive with the cover and would otherwise be restored a second time on Home. Nothing navigates beneath the cover: an intent that opens another article closes the digest first, and the claimed route stays pending until the dismissal has finished. Whichever shell is mounted by then takes it over.
- `iPadSidebarView` implements `NavigationSplitView` with sidebar (Home → Feeds management → Saved → Search → feed/folder quick list → Settings), an article-list content column in three-column mode, and detail.
- **Three-column Settings:** Settings root list stays in the middle column; the selected `SettingsSection` opens in the detail column (`SettingsSectionDestination`, stack `.id(section)` so a nested push resets when the row changes). `IPadDetailColumnPolicy.detailContent` is the single decision: an article selection (intent or tap) is `.reader` even on Settings; Settings without a selection is `.settings`; Feeds without a selection is `.empty`. Two-column / iPhone keep stack push via `SettingsListMode.stackPush`.
- **Column resize:** Preferred widths via `navigationSplitViewColumnWidth` plus clamp ranges (`sidebarMin` ≥ 240, `contentMin` ≥ 380). No extra hard `frame(minWidth:)` so narrow windows can still collapse the split.
- Sidebar `.feeds` shows `FeedsTabView` in the content column. Opening a feed or folder pushes `ArticleListView` on that stack. Those pushed lists do not inherit the column's selection environment, so `feedArticleListDestination` / `feedsFolderDestination` re-apply it. A tap then selects the reader in the detail column, including while the sidebar item is still `.feeds`. Tapping a feed or folder in the sidebar quick list still opens that article list directly.
- `onChange(of: selectedSidebarItem)` resets detail `NavigationPath` when switching sidebar items.
- The detail `NavigationStack` registers the article→reader destination once via `.articleReaderDestination()` (`ArticleReaderDestination.swift`). iPhone tab stacks (Home, Feeds, Saved, Search) and the fallback search sheet register the same helper on the hosting stack. `HomeView`, `FeedsTabView`, `SavedView`, and `SearchView` do **not** register an `Article` destination — a second registration on the iPad detail stack is undefined. Feed → `ArticleListView` registers once via stack-level `.feedArticleListDestination()` for both unfoldered and in-folder rows (no extra ID→model `@Query` hop). Folder hierarchy uses typed `FeedsFolderRoute` (`.feedsFolderDestination()`) for folder → Alle — not view-builder `NavigationLink`s under lists whose unread badges refresh after `markAsRead`. Do not dual-register `RSSFeed` under `FeedsTabView` / `FolderArticlesView`. `ArticleListView`/`FolderArticlesView` keep delegating article pushes to the host.
- **iOS 18, three columns:** the system tiles all columns into any width. When the window leaves the reader less than 320 pt, the sidebar gives way (on launch, on width changes and when an article opens; `IPadColumnPresentation.fitSidebar`). Wave only hides it; iOS 18 itself shows it again when the iPad turns to landscape. Opened by hand it stays until the next article. iOS 26 and later do this themselves.
- Apart from that, an article opened by an intent leaves `columnVisibility` alone; forcing `.all` would slide the sidebar over the content on iPhone Duo. Only list picks may hide columns that cover the reader (`IPadColumnPresentation`), because their width measurement is current.
- `columnVisibility` defaults to `.all` so the sidebar stays visible; detail screens must keep a navigation bar so the system sidebar-toggle remains reachable (e.g. `HomeView` only hides its bar in `.compact`/iPhone width, never on iPad).
- Each centered detail screen is wrapped by `iPadDetailColumn()` (clamps content to 700pt and paints `WaveBackground` across the full pane) so the column-clamped per-screen background no longer exposes the split-view's system backdrop as a dark-mode seam.

### Input
- Keyboard shortcuts: `⌘F` search, `⌘,` settings, `⌘1`–`⌘3` Home/Saved/Feeds, `L` save for later in the reader. No `⌘R` refresh or arrow-key navigation yet.
- `.hoverEffect(.highlight)` on interactive elements (no-op on iPhone, active on iPad trackpad/mouse).
- Drag & drop feed organization in sidebar.
- Stage Manager: verified multi-window and resizable window support.

## Smart Features

### Reading Profile & Stats
- `ReadingProfile` model tracks preferred categories, reading speed, and engagement patterns.
- `ReadingStats` model tracks per-article time spent, scroll depth, and completion.
- Updated during reading flow in `ReaderView`.

### Feed Recommendations
- `FeedRecommendationEngine` analyzes current subscriptions and reading patterns.
- Matches against curated feed catalog by category.
- `DiscoverSectionView` renders "Empfehlungen" section in `HomeView`.

### Reading Insights
- `ReadingInsightsView` dashboard accessible from Settings.
- Uses Swift Charts for: articles read per day, category breakdown, reading streaks.
- Data sourced from `ReadingStats` and `ReadingProfile`.

## Article Translation
- Uses Apple Translation framework via `.translationPresentation()` modifier in `ReaderView`.
- System translation sheet handles language detection and on-device translation.
- Available on iOS 17.4+ (safe given iOS 18+ deployment target).

## App Intents (Siri / Spotlight / Shortcuts)
- Eight intents under `Wave/Intents/`: `OpenArticleIntent` (Spotlight taps), `ShowUnreadIntent` (ReturnsValue chaining for follow-ups), `SummarizeArticleIntent`, `TranslateArticleIntent`, `MarkAsReadIntent`, `SaveArticleIntent` (read-later), `AddFeedIntent`, `ArticleTitleAndLinkIntent` (title and link as a `String` for other apps, because Shortcuts hands an entity over as a file). Named Siri phrases in `WaveReaderShortcuts` (`AppShortcutsProvider`).
- **Three layers:** (1) `SwiftDataArticleStore` (`@ModelActor`) over the shared container — `@Model` objects never cross the actor boundary, only Sendable snapshots (`ArticleSnapshot`/`FeedSnapshot`); `setRead` mirrors `UnreadCountService` accounting exactly (breadcrumbed both ways). (2) `ArticleEntity`/`FeedEntity` + queries (`EntityStringQuery`; logic in `nonisolated static` helpers for testability). (3) Thin `AppIntent` wrappers; all Siri-reachable errors go through the string catalog (`IntentsError`, `SummarizeIntentError` via `CustomLocalizedStringResourceConvertible`).
- **Localization:** intent titles, descriptions, parameter titles, errors, and the spoken confirmation dialogs all resolve through `Localizable.xcstrings` (de source, en/es/fr). Titles embedded in dialogs are quoted via `String.localizedQuoted()` (`LocalizedQuotes`), which reads the delimiters from the localization the bundle resolved — never hard-coded German „…“. Bundle display name, photo-library usage strings, and the OPML document type live in `Wave/InfoPlist.xcstrings` (same four languages). The **trigger phrases** in `WaveReaderShortcuts` live in their own, exactly-named `Wave/AppShortcuts.xcstrings` — App Shortcuts phrases are not part of `Localizable.xcstrings`. Each entry is keyed by the first German phrase of its `AppShortcut` and carries a `stringSet` per language (several spoken variants possible); every phrase must contain `${applicationName}`. The phrases are compiled into `<lang>.lproj/nlu.appintents/nlu.lzfse` and are not readable bundle resources, so they cannot be unit-tested — verify by inspecting those NLU models after a build.
- **Container contract:** `ModelContainerFactory.current` (+ `reloadCurrent()`) is the single source of truth for the live container; `AppContainerRuntime` reloads THROUGH the factory and does not retain the previous instance. Intents resolve `current` at call time via `CurrentContainerArticleStore`/`...Summarizer` (a launch-time capture would go stale after iCloud activation). The headless BGTask path may cache its own container for the task lifetime; `reloadCurrent()` / DEBUG `setCurrent` drop that cache via reload observers so two CloudKit stacks never outlive a policy swap. Settings Apple-unlink reloads the live container to local-only in-session; a failed reload keeps `syncPolicyRestartRequired` instead of pretending the process is already local. The UI gets the container through a **view-level** `.modelContainer(appContainerRuntime.modelContainer)` inside the `WindowGroup`, re-evaluated with `generation`; a scene-level modifier stays pinned to the launch container, so after an in-session reload the UI read the old store while restore and sync wrote the new one.
- **Summarize:** reuses `ArticleSummaryService` (cache-hit on `aiSummaryShort`, mirror of the reader call-site persist); cache-miss runs full-content extraction first (`ArticleFullTextService`, now cancellation-safe with rollback) raced against an 8s deadline (Siri budget ~10s).
- **Translate:** translation is UI-bound, so the intent opens the app and routes via `IntentRouteCenter` (`pendingArticleRoute` + `visibleArticleIDs` guard against duplicate pushes). The UI claims with `claimNavigation(forLayout:)` only after `horizontalSizeClass` is `.compact` or `.regular`. **Same layout:** first window wins. **Layout-kind change** (one window rotating iPhone↔iPad) or an `AppContainerRuntime` generation bump re-arms a still-pending claim so the new `NavigationPath` can push. Two Stage Manager scenes with different size classes can each claim once while the route is live; `shouldNavigate` still skips if the article is already visible. `ReaderView` consumes the route and presents the existing translation sheet. Intent type names, entity IDs, enum raw values, and App Shortcut phrases are unchanged.
- **Spotlight:** `ArticleSpotlightIndexer` mirrors the saved articles (favourites, read later, downloads) as `ArticleEntity: IndexedEntity`. It compares the whole set when the app turns active or goes to the background, because saved flags change on many paths; hooks on single paths would drift. The Settings toggle (`spotlightSavedArticles`, default on) empties the index when off. A local wipe sets a cleanup marker that stays until Spotlight confirms the removal, and an opt-out is re-read inside each run. The index stays on the device.
- **Siri AI (iOS 27.3, Developer Preview):** not offered. Wave 2.5 briefly made six intents tools for Siri's model, with two App Skills and a `WaveSiriEvaluations` target. On a device Siri only ran Show Unread, read its dialog back as the answer and never chained the requested action, so the tools came out again before release; App Shortcuts work as before, because an app with tool intents loses them under Siri AI. The richer intent titles, descriptions and parameter summaries from that work stay, since Shortcuts reads them too.
- Everything article-related stays on-device (local schema; only `SystemLanguageModel`, never Private Cloud Compute). 109 deterministic unit tests under `WaveTests/Intents/` (FoundationModels never invoked in tests via DEBUG seams).

## Removed Components
- Backup subsystem (`ICloudBackupManager`, backup models/UI/tests)
- CloudDocuments/KVS usage for app data sync

## Secret & Key Management
- Apple Auth keys (`.p8`), provisioning profiles, third-party service keys
  (`GoogleService-Info.plist`, `.env*`) MUST NOT be committed.
- Store these files outside the repo or in a
  password manager / secret vault.
- CI/CD secrets via GitHub Actions Secrets / Xcode Cloud Environment, never
  checked in.
- `.gitignore` enforces the rule (`*.p8`, `*.pem`, `*.key`, `*.cer`,
  `*.mobileprovision`, `GoogleService-Info.plist`, `.env`, `.env.*`).
