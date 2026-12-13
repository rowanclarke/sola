# Sola Architecture Integration Plan

This plan consolidates the useful work from `develop`, `feature/page-layout`,
and `feature/gesture` into a clean reader architecture. It is a planning
document only: implementation should happen as small commits on a new branch
from `develop`.

## Current branch evidence

### `develop`

`develop` is the real application. Keep its production pipeline:

- app bootstrap and Provider wiring
- session persistence
- language, library, Bible, renderer, and search repositories
- Rust-backed rendering
- page-at-a-time reading through `BookPages`
- `ReaderViewModel`, `SearchViewModel`, and translation management logic
- settings and translation-management screens where they perform real work

The reader UI in `develop` is superseded by the new direction. Remove the
permanent top panel, pull-down search chrome, translation switcher chip, and
scrubber once equivalent search/settings access exists through the palette.

The existing onboarding startup is also superseded. Startup should go to the
reader. If no translation is available, the reader shows the no-translation
notice and directs the user to Settings > Translations.

### `feature/page-layout`

This branch contains a standalone layout demo in `lib/main.dart`. Keep the
layout idea, not the demo app:

- choose half-page, one-page, or two-page mode from available dimensions
- use safe-area/display-aware dimensions
- keep hysteresis to avoid flicker near thresholds

The important product mapping is:

| Reader mode | Rendered page columns | Visible rendered pages |
| --- | ---: | ---: |
| half-page | 1 | 1 |
| one-page | 2 | 1 |
| two-page | 2 | 2 |

Two-page mode does not need a separate render. It displays two one-page renders
side by side.

### `feature/gesture`

This branch is a standalone Flutter gesture demo and should not be merged. Keep
the palette interaction idea:

- drag down anywhere in the reader
- reveal a palette
- release over an action to trigger it

The production reader palette should initially expose only:

- Search
- Settings

The palette is the sole UI for the reader. Settings keeps its own UI.

## Target end-to-end pipeline

```text
main.dart
  -> AppBootstrap.initialize()
    -> repositories/services/viewmodels
    -> SolaApp starts at ReaderScreen

ReaderScreen
  -> if no current translation:
       WARN: No translations available; ACTION: Go to Settings > Translations.
  -> else:
       MediaQuery/LayoutBuilder -> ReaderViewport
       ReaderLayoutEngine.choose(...) -> ReaderLayout
       ReaderViewModel.load(layout.renderConfig)
       RendererRepository opens/renders BookPages for PageRenderConfig
       SearchViewModel initializes from RenderedTranslation
       SinglePageReader or TwoPageReader displays pages
       PaletteContextMenu provides Search and Settings actions
```

The high-level reader code should make this flow obvious. Low-level details
such as renderer cache keys, Rust dimensions, indices file paths, spread math,
and palette drag calculations should be behind named types/widgets.

## Core contracts and data structures

### `ReaderViewport`

Purpose: describe the visual space available to the reader before reader layout
decisions are made.

Example shape:

```dart
class ReaderViewport {
  final Size displaySize;
  final EdgeInsets safePadding;
  final Size contentSize;
  final TargetPlatform platform;
}
```

Created by `ReaderScreen` from `MediaQuery`, `View.of(context)`, and
`LayoutBuilder` constraints. Consumed only by the layout engine.

### `ReaderLayout`

Purpose: the app-level output of page layout. It describes both display and
render requirements.

Example shape:

```dart
enum ReaderLayoutMode { halfPage, onePage, twoPage }

class ReaderLayout {
  final ReaderLayoutMode mode;
  final int visiblePageCount;
  final Size displaySize;
  final Size pageSize;
  final PageRenderConfig renderConfig;
  final double scale;
}
```

Examples:

```dart
// Half-page: one visible one-column rendered page.
ReaderLayout(
  mode: ReaderLayoutMode.halfPage,
  visiblePageCount: 1,
  pageSize: Size(360, 720),
  displaySize: Size(360, 720),
  renderConfig: PageRenderConfig(... columns: 1 ...),
  scale: 0.94,
)

// One-page: one visible two-column rendered page.
ReaderLayout(
  mode: ReaderLayoutMode.onePage,
  visiblePageCount: 1,
  pageSize: Size(420, 720),
  displaySize: Size(420, 720),
  renderConfig: PageRenderConfig(... columns: 2 ...),
  scale: 0.97,
)

// Two-page: two visible two-column rendered pages.
ReaderLayout(
  mode: ReaderLayoutMode.twoPage,
  visiblePageCount: 2,
  pageSize: Size(420, 720),
  displaySize: Size(856, 720),
  renderConfig: PageRenderConfig(... columns: 2 ...),
  scale: 0.96,
)
```

### `PageRenderConfig`

Purpose: package every value that affects rendered page output. This replaces
loose `width`, `height`, `columns`, and `gutter` parameters across the render
and search pipeline.

Example shape:

```dart
class PageRenderConfig {
  final Size pageSize;
  final int columns;
  final double gutter;
  final double headerHeight;
  final double dropCapPadding;
  final ReaderRenderStyle style;

  String get cacheKey => ...;
}
```

The cache key must include every render-affecting value that changes the page
output, including at least:

- page width/height
- columns
- gutter
- header height
- drop-cap padding
- style key

### `ReaderRenderStyle`

Purpose: name the current hardcoded rendering assumptions without building a
full settings system.

Example shape:

```dart
class ReaderRenderStyle {
  final String cacheKey;
  final String fontFamily;
  final String fontAsset;

  static const defaultStyle = ReaderRenderStyle(
    cacheKey: 'style-default-v1',
    fontFamily: 'AveriaSerifLibre',
    fontAsset: 'assets/fonts/AveriaSerifLibre-Regular.ttf',
  );
}
```

This keeps the cache honest. Future typography settings can change this value
later, but this integration should not build that settings system.

### `RenderedTranslation` and `RenderedBookInfo`

Purpose: describe rendered artifacts for downstream components. Search should
consume this instead of reconstructing renderer paths from dimensions.

Example shape:

```dart
class RenderedTranslation {
  final String translationId;
  final PageRenderConfig config;
  final List<RenderedBookInfo> books;

  List<String> get bookIds => [for (final book in books) book.bookId];
}

class RenderedBookInfo {
  final String bookId;
  final String title;
  final int pageCount;
  final List<String> verseRanges;
  final Uint8List indicesBytes;
}
```

This keeps renderer file layout hidden inside `RendererRepository`. It also
fixes the existing risk where search reconstructs rendered paths using only
width and height, while render cache identity also depends on columns.

### Renderer repository contract

Target shape:

```dart
Future<BookPages> openBook({
  required String translationId,
  required String bookId,
  required PageRenderConfig config,
});

Future<RenderedTranslation> renderAll({
  required String translationId,
  required PageRenderConfig config,
});
```

Renderer paths and manifest paths should be built only inside
`RendererRepository` using `config.cacheKey`.

### Reader viewmodel contract

Target shape:

```dart
Future<void> loadPages(PageRenderConfig config);
Future<RenderedTranslation?> loadAll(PageRenderConfig config);
```

`ReaderViewModel` owns current book/page state and session persistence. It does
not choose layout, manage palette gestures, or own settings navigation.

### Page display widgets

Use separate widgets for single-page and two-page display.

```text
SinglePageReader
  - used by half-page and one-page modes
  - displays one rendered page per PageView page

TwoPageReader
  - used by two-page mode
  - displays page N and N+1 side by side
  - owns spread-specific navigation/animation logic
```

Keep session state page-based. In two-page mode, store the left/start page of
the visible spread. Navigating to an odd page, such as from search, should show
the spread containing that page.

### Palette action contract

Prefer a small explicit type over `Map<IconData, VoidCallback>`:

```dart
class PaletteAction {
  final IconData icon;
  final String label;
  final VoidCallback onSelected;
}
```

Example reader palette:

```dart
PaletteContextMenu(
  actions: [
    [
      PaletteAction(icon: Icons.search, label: 'Search', onSelected: openSearch),
      PaletteAction(icon: Icons.settings, label: 'Settings', onSelected: openSettings),
    ],
  ],
  child: reader,
)
```

The palette knows only gesture, display, and action selection. It does not know
what search or settings mean.

## Commit plan

Each commit should be made on a new branch from `develop`. Do not merge the
feature branches directly.

### 1. Introduce explicit render contracts

Add `PageRenderConfig`, `ReaderRenderStyle`, `RenderedTranslation`, and
`RenderedBookInfo`. Convert renderer/search/reader calls to use the config and
rendered metadata while preserving current behaviour.

Affected components:

- renderer repository
- reader viewmodel
- search viewmodel/repository

Tests:

- cache key includes dimensions, columns, gutter, header/dropcap values, and
  style key
- changing columns changes the cache key
- changing style key changes the cache key

Verification:

```bash
docker exec flutter-cargokit flutter test
docker exec flutter-cargokit flutter analyze
```

### 2. Extract reader layout engine from `feature/page-layout`

Add pure layout code that outputs `ReaderLayout`, not demo UI.

Affected components:

- new layout domain files only

Tests:

- wide viewport chooses two-page
- portrait viewport chooses one-page
- tall/narrow viewport chooses half-page
- half-page produces columns 1, visible count 1
- one-page produces columns 2, visible count 1
- two-page produces columns 2, visible count 2
- hysteresis holds the current mode near boundaries
- generated sizes are positive

Verification:

```bash
docker exec flutter-cargokit flutter test test/domain/layout/reader_layout_engine_test.dart
docker exec flutter-cargokit flutter analyze
```

### 3. Add single-page and two-page reader display components

Extract display from `ReaderScreen` into focused widgets.

Affected components:

- `SinglePageReader`
- `TwoPageReader`
- shared rendered page slot if useful
- `ReaderScreen`

Tests:

- spread start for page 0 is 0
- spread start for page 1 is 0
- spread start for page 2 is 2
- odd last page does not request an out-of-range page
- spread count is `ceil(pageCount / 2)`

Verification:

```bash
docker exec flutter-cargokit flutter test
docker exec flutter-cargokit flutter analyze
```

### 4. Wire layout engine into the reader render pipeline

`ReaderScreen` creates `ReaderViewport`, chooses `ReaderLayout`, passes
`layout.renderConfig` to the viewmodel, and chooses `SinglePageReader` or
`TwoPageReader`.

Affected components:

- `ReaderScreen`
- `ReaderViewModel`
- possibly `SearchViewModel` call sites

Resulting behaviour:

- half-page uses one-column renders
- one-page uses two-column renders
- two-page shows two one-page renders side by side

Tests:

- existing layout and render config tests
- helper test for choosing the correct reader component if that logic is
  extracted

Verification:

```bash
docker exec flutter-cargokit flutter test
docker exec flutter-cargokit flutter analyze
```

### 5. Add production palette context menu

Bring in the gesture palette with `PaletteAction` and accessibility labels.

Affected components:

- new `PaletteContextMenu` widget

Tests:

- empty actions return the child
- short drag closes without action
- drag/release over an action calls it once
- release over a missing cell/gap does nothing
- cancel closes

Verification:

```bash
docker exec flutter-cargokit flutter test test/presentation/widgets/palette_context_menu_test.dart
docker exec flutter-cargokit flutter analyze
```

### 6. Add reader palette actions: Search and Settings

Wrap reader content in the palette. Add Search and Settings actions. Extract a
small search overlay/sheet from the old top-panel search UI rather than keeping
search tied to `ReaderTopPanel`.

Affected components:

- `ReaderScreen`
- new minimal search overlay/sheet if needed
- existing `SearchViewModel`

Tests:

- palette action labels/actions are wired
- search result tap navigates, if the overlay is testable without heavy setup

Verification:

```bash
docker exec flutter-cargokit flutter test
docker exec flutter-cargokit flutter analyze
```

### 7. Remove superseded reader chrome and scrubber

Delete the old permanent reader UI once palette search/settings work.

Affected components likely deleted:

- `reader_top_panel.dart`
- `scrubber_widget.dart`
- `translation_switcher.dart`

Affected components modified:

- `ReaderScreen`

Resulting behaviour:

- reader page content remains
- palette is the only reader UI surface
- no scrubber
- search/settings are available through the palette

Verification:

```bash
docker exec flutter-cargokit flutter test
docker exec flutter-cargokit flutter analyze
```

### 8. Replace onboarding startup with no-translation reader state

Start at the reader regardless of session. If no translation is selected, show:

```text
WARN: No translations available; ACTION: Go to Settings > Translations.
```

Affected components:

- app bootstrap
- routes
- reader screen
- new no-translation notice widget if useful

Tests:

- exact warning/action text appears
- action callback fires
- app initial route is reader if route logic is isolated

Verification:

```bash
docker exec flutter-cargokit flutter test
docker exec flutter-cargokit flutter analyze
```

### 9. Simplify settings to real settings only

Remove prototype-only settings UI.

Keep:

- current translation status
- manage translations entry
- developer cache actions only if still useful

Remove:

- visual-only typography
- visual-only reading theme
- visual-only help/feedback rows

Affected components:

- settings screen

Tests:

- settings shows translation management entry

Verification:

```bash
docker exec flutter-cargokit flutter test
docker exec flutter-cargokit flutter analyze
```

### 10. Remove or rename onboarding concepts, but keep `translation_screen.dart`

Keep the old `translation_screen.dart` for now. It remains the next thing to be
replaced and can continue serving as the add/download translation UI from
settings.

Remove or rename the pieces that are no longer true:

- remove unused onboarding startup routes
- remove `language_screen.dart` and `complete_screen.dart` if no longer used
- remove `step_indicator.dart` if no longer used
- rename `OnboardingViewModel` only if it can be done without breaking the
  still-kept `translation_screen.dart`; otherwise defer the rename until the
  translation screen replacement work

Tests:

- analyzer catches stale imports/routes
- translation download flow still compiles

Verification:

```bash
docker exec flutter-cargokit flutter test
docker exec flutter-cargokit flutter analyze
```

### 11. Update architecture documentation

Replace the outdated architecture overview with the actual final architecture.

Document:

- startup
- reader layout
- render config/cache identity
- single-page and two-page display components
- palette action flow
- search over rendered translation
- settings/translations ownership
- the kept legacy `translation_screen.dart` as temporary translation-add UI

Affected files:

- `lib/README_ARCHITECTURE.md`
- optionally root `README.md` if misleading

Verification:

```bash
docker exec flutter-cargokit flutter analyze
```

## Verification commands

`./build.sh` supports container run/reset and FFI generation:

```bash
./build.sh reset
./build.sh run
./build.sh gen
```

Use the container directly for checks:

```bash
docker exec flutter-cargokit flutter analyze
docker exec flutter-cargokit flutter test
```

## Known trade-offs and risks

- `RenderedTranslation` carrying `indicesBytes` is simpler than exposing
  renderer paths. If memory becomes a measured problem, replace it with an
  opaque repository handle or path later.
- `PageRenderConfig` names the current hardcoded style but does not create a
  full typography/settings system.
- Search UI extraction is the riskiest UI step because search currently lives
  inside `ReaderTopPanel`. Keep the extracted search overlay small.
- Dynamic render config will cause old rendered caches to be ignored or
  regenerated. That is safer than reusing the wrong layout.
- `translation_screen.dart` intentionally remains as temporary legacy UI until
  the next replacement pass.

