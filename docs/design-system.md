# SchoolSync mobile design system (the "refresh")

Read this before you restyle a screen. Everything lives in `lib/core/design/` and is exported by one import:

```dart
import '../../core/design/design.dart';
```

Binding rules: `/home/bala/SCHOOL-SYNC/design.md` (section 16 "Mobile refresh" lists what differs on mobile). Look at the pictures
before and after you change anything: `DESIGN_GALLERY=1 flutter test test/design_gallery_test.dart` writes `build/design-gallery/*.png`
(foundations, blocks, states; light, dark and 200 % text).

## 1. Principles
One app, five experiences (student, parent, teacher, management, driver). Calm surfaces, one hero per screen, tinted icon tiles, soft
shadows, short purposeful motion. The school's colour drives the brand; vermilion is an accent, never a button.

## 2. Tokens (read them from the context, never raw hex)

```dart
final t = context.tokens;      // SchoolSyncTheme: colours, brand, shadows
final text = context.text;     // TextTheme: text.h1 ... text.caption
```

| Group | Token | Light | Dark | Use |
|---|---|---|---|---|
| Neutral | `t.bg` / `t.surface` / `t.subtle` / `t.sunken` | `#F7F8F8` `#FFFFFF` `#F1F4F4` `#E8EEEF` | `#0F1517` `#171E21` `#141B1E` `#0C1113` | page / cards / wells / tracks |
| Neutral | `t.border` / `t.borderStrong` | `#E8ECED` / `#D2DADD` | `#263034` / `#35424A` | hairlines / inputs |
| Ink | `t.text` / `t.textSecondary` / `t.textTertiary` | `#182B32` `#4C5B62` `#5F6D74` | `#E8EEF0` `#B2BEC3` `#8A979D` | all AA on bg, surface, subtle |
| Brand | `t.brand.solid` (+`onSolid`) | default `#0B7F8C` | lifted | solid fills that carry text (AA) |
| Brand | `t.brand.gradientStart` / `t.brand.gradient` | brighter, still AA with `onSolid` | | hero cards, primary button |
| Brand | `t.brand.bright` | +0.09 lightness | | decorative: rings, tints, shapes. NOT for text |
| Brand | `t.brand.soft` / `t.brand.ink` | 10 % wash / AA text on it | 16 % | tinted tiles, active pill |
| Accent | `t.accent` (+`onAccent`), `accentInk`, `accentSoft`, `accentBright` | `#D1411B` `#A93310` `#FFF0EB` `#F06449` | | badges, "today", highlights |
| Semantic | `t.success/warning/danger` + `...Tint` | `#157A4F` `#8F5A00` `#C4283F` | lighter | text + icon on their tint |
| Semantic | `t.successBright/warningBright/dangerBright/infoBright` | `#19875A` `#E5A00D` `#DC4C4C` `#3985C6` | | dots, bars, progress. NOT for text |
| Info | `t.infoBlue` / `t.infoBlueTint` | `#2467A3` / `#E6F1FA` | | informational pairs |
| Chart | `t.chart[0..5]`, `t.sequential` | validated palette | | charts, hue source for tiles (`t.chart[2]` etc.) |

| Shape | Token | Value |
|---|---|---|
| Radius | `Radii.sm` badge / `md` controls / `lg` cards / `xl` hero, dialog / `tile` icon tile / `pill` | 8 / 12 / 16 / 20 / 14 / 999 |
| Radius | `Radii.card`, `.field`, `.dialog`, `.hero`, `.iconTile`, `.sheet` | `BorderRadius` helpers |
| Spacing | `Gaps.xxs..huge`, `Gaps.page`, `Gaps.navClearance` | 2 4 8 12 16 20 24 32, 16, 96 |
| Shadow | `t.shadowCard`, `t.shadowRaised`, `t.shadowFloating` | soft ink shadows (none in dark) |

| Type | Slot | Style |
|---|---|---|
| H1 | `text.h1` (headlineLarge) | Manrope 28/36 semibold |
| H2 | `text.h2` | Manrope 24/32 semibold |
| H3 | `text.h3` (headlineSmall, titleLarge) | Manrope 20/28 semibold |
| H4 | `text.h4` (titleMedium) | Manrope 17/24 medium |
| Body | `text.body` | Inter 15/22 |
| Small | `text.small` | Inter 13/20, secondary colour |
| Caption | `text.caption` | Inter 12/16 medium |
| Figures | `figureStyle(context, size: 28)` | Manrope, tabular |

## 3. Motion

| | Constant | Value | Use |
|---|---|---|---|
| Duration | `Motion.press` | 90 ms | press scale |
| | `Motion.fast` | 150 ms | chips, icon swaps, focus |
| | `Motion.base` | 240 ms | entrances, switchers, tab fades |
| | `Motion.slow` | 400 ms | counters, rings, hero entrance, sheets |
| | `Motion.page` / `pageReverse` | 250 / 200 ms | page transitions |
| | `Motion.stagger` | 50 ms | delay between siblings |
| Curve | `Motion.emphasized` (= `enter`) | `cubic(.05,.7,.1,1)` | default: everything decelerates into place |
| | `Motion.exit` | `cubic(.3,0,.8,.15)` | leaving |
| | `Motion.standard` | `cubic(.2,0,0,1)` | movement inside a screen |
| | `Motion.pop` | small overshoot | badges, quick tiles only |

Rules:
* **Reduce motion**: always ask `reduceMotion(context)` (honours `MediaQuery.disableAnimations`). When true: no slides, scales, loops, count-ups or shimmer; a `Motion.reduced` (120 ms) fade at most. All design-system widgets already do this.
* Entrances rise 12 dp and fade. Stagger the first 8 children only (`Staggered` caps it). Play first-load reveals once per session (`once: 'student-home'`).
* No animation in `build` loops, no `repeat()` outside `PulseDot` / the shimmer clock. Use implicit animations or one controller per widget, dispose it, wrap painters in `RepaintBoundary`.
* Never delay an action for an animation. Never animate in operational lists (a long list gets nothing, or `Staggered` with the cap).

Widgets (all in `motion.dart` / `motion_widgets.dart` / `press_scale.dart`):

```dart
FadeSlideIn(delay: Staggered.delayFor(2), once: 'home', child: card)   // entrance
Staggered(children: [a, b, c])                                          // column, first 8 animate
ListView(children: Staggered.wrap(rows))                                // inside a list
PressScale(onTap: open, haptic: true, semanticLabel: 'Open fees', child: tile)  // tap feedback (scale .97)
PressFeedback(child: FilledButton(...))                                 // feedback for something that handles its own tap
AnimatedCount(value: 94, suffix: '%', style: figureStyle(context))      // counts up
AnimatedRing(value: .92, size: 84, child: Text('92%'))                  // progress ring (grows with large text)
PulseDot(color: t.success, semanticLabel: 'Live')                       // live indicator
AnimatedBadge(count: unread)  /  BadgeOverlay(count: n, child: icon)    // pops when the count changes
```

Transitions (`lib/router/transitions.dart`, `page_transitions.dart`): the theme already gives every pushed route a horizontal shared-axis
transition and `fullscreenDialog` routes a slide-up. In `GoRoute`s use `fadeThroughPage` for gates and unrelated destinations,
`sharedAxisPage` for steps of a flow, `slideUpPage` for modal full-screen routes. Tabs fade through (`FadeThroughBranches`). Sheets and
dialogs: use `showAppSheet` / `showAppDialog` (themed motion); `SheetFrame` is the standard sheet body.

## 4. Loading pattern: skeleton to content

* Pick the skeleton with the footprint of the real thing: `SkeletonHero` (hero card), `SkeletonCard(lines:, leading:)`, `SkeletonTile` (list tile), `SkeletonList(count:)` (a column of tiles). They share one shimmer clock and go flat with reduce motion.
* Switch with `LoadingSwitcher` (or `AsyncBody` for Riverpod `AsyncValue`s, which does it for you): stable keys (`loading` / `content`), cross-fade, content pinned to the top, height eased between the two, so nothing jumps.
* `Skeletonizer` (the package) still works for "bone out the real widget" cases; the app wraps everything in `AppSkeletonTheme` so it shimmers in the same colours.
* Empty and error: `EmptyState(icon:, title:, message:, actionLabel:)`, `ErrorState(error:, onRetry:, title:, message:)` (soft icon tile, friendly copy; `title`/`message` override the default copy).
* Pull to refresh: `AppRefresh(onRefresh:, child:)` or `RefreshScroll`; bare `RefreshIndicator`s are styled by the theme too.

```dart
LoadingSwitcher(
  loading: state.isLoading,
  skeleton: const Column(children: [SkeletonHero(), SizedBox(height: 12), SkeletonTile()]),
  child: content,
)
```

## 5. Building a screen

```dart
RefreshScroll(
  onRefresh: refresh,
  children: [
    HeroCard(                                   // one per screen
      eyebrow: 'Upcoming event', title: 'Science Exhibition', subtitle: 'Register by 18 Nov',
      ctaLabel: 'Register', onCta: register,
      trailing: IconTile(icon: Icons.science_rounded, size: 88),   // decorative slot, dropped at huge text
      playOnceKey: 'student-home-hero',
    ),                                          // tone: HeroTone.brand (default) | soft | accent
    SectionHeader(title: 'Quick actions', action: 'View all', onAction: openAll),
    QuickActionsGrid(actions: [QuickAction(icon: ..., label: 'Homework', color: t.chart[2], onTap: ..., badge: 2)]),
    SectionHeader(title: "Today's schedule"),
    AppListTile(icon: Icons.calculate_rounded, color: t.chart[2], title: 'Mathematics', subtitle: '08:30 - 09:15', onTap: open),
    StatRow(children: [StatTile(label: 'Attendance', numeric: 94, suffix: '%', icon: ..., color: ...), ...]),
  ],
)
```

Components (each has press feedback, semantics, 48 dp targets, dark mode):

| Widget | Notes |
|---|---|
| `HeroCard` | gradient + soft shapes, eyebrow/title/subtitle, CTA pill, `trailing` slot, `bottom` slot, `tone`, `onTap` |
| `QuickAction` / `QuickActionsGrid` | tinted 56 dp tile, label, animated badge; 4 columns (3 at 125 % text, 2 at 160 %). Moved here from the student home; same constructors |
| `SectionHeader` | H4 title, optional "View all", `subtitle`, `trailing` |
| `StatTile`, `StatRow` | figure card (`value:` text or `numeric:` counting up), optional icon tile and hue; row wraps to two per line at large text |
| `AppListTile` | tinted leading icon (`icon`, `color`) or any `leading`, title, subtitle, `trailing`, `badge`, chevron; `card: false` for use inside a `RowGroup` |
| `ListRow`, `RowGroup`, `FactRow` | the older in-card rows; the leading icon is now a soft brand tile |
| `AppChip`, `FilterChips` | inactive soft white pill, active filled deep teal; `count:` and `icon:` |
| `StatusChip` | 22 dp pill badge in a semantic tone |
| `PrimaryButton` | deep-teal gradient, `loading` keeps its width, `haptic:`; `SecondaryButton`, `GhostButton` |
| `AppSearchField` | rounded, clear button, owns its controller unless given one |
| `AppCard` | `tone:` surface / raised / subtle / outlined / tinted; `onTap` adds press feedback; `radius:`, `color:` |
| `IconTile`, `Tint` | the tinted rounded-square icon; `Tint(color).soft(t)` / `.strong(t)` for custom tints |
| `AppBottomNav` | floating rounded bar, sliding active pill, filled vs outlined icons, animated badge (the shell uses it; do not rebuild it) |
| `ExperienceSwitchSheet`, `ChildSwitchSheet` | chooser sheets (`.show(context, ...)`). Not wired: a user has one experience today. `ChildSelector` (chip strip) is restyled |
| `showAppSheet`, `showAppDialog`, `SheetFrame` | themed overlays |

Page scaffold: the app bar is the theme's (page background, no hairline, Manrope title); page padding `Gaps.page` (16); scroll content that sits
above the floating bar needs no extra padding (the bar sits under the body, not over it).

## 6. Do and don't

Do
* Take colours from `context.tokens`, type from `context.text`, radii/gaps from `Radii`/`Gaps`.
* Use `brand.solid` for fills that carry text, `gradientStart -> solid` for gradients, `bright`/`soft` for tints and accents.
* Give every tappable thing a 48 dp target and a semantic label; wrap taps in `PressScale` (or use a component that does).
* Keep one hero per screen and at most two stat rows; lead with what matters today.
* Check your screen at 130 % text (the cap), at 320 dp wide, in dark, and with reduce motion. Use `AsyncBody` / `LoadingSwitcher` for every load.
* Add new generic widgets here and export them from `design.dart`.

Don't
* No raw hex, no `Colors.grey`, no `TextStyle(fontSize: ...)` for something the scale covers.
* No vermilion/accent buttons; no text on `*Bright` colours; no gradients behind small text unless it is `brand.gradient` with `onSolid`.
* No custom `AnimationController` loops, no animation inside a long list, no delays before an action, no motion without a `reduceMotion` branch.
* Don't hard-code heights for text containers (200 % text): let rows size themselves and use `maxLines` + ellipsis.
* Don't rebuild the bottom bar, skeletons, empty/error states or pull-to-refresh in a feature.

## Fit and safe areas (phones from 320 dp, camera notches)

* **Text size policy** ([viewport_fit.dart](../lib/core/design/viewport_fit.dart), applied once in `app.dart`): the system text size is followed up to `kMaxTextScale` (1.3), and on phones narrower than 375 dp it is eased down a little (360 dp: 96 %, 320 dp: 92 %). Change the constants there, then re-check the screens at that size.
* **Notch / status bar**: the app draws edge to edge, including into the camera cut-out (`MainActivity` sets the cut-out mode). Screens keep content below the top inset (`MediaQuery.paddingOf(context).top`; app bars do it themselves). The signed-in shell wraps its tabs in `StatusBarScrim`: while a tab is scrolled, a strip in the page colour fades in over the status bar so content never prints over the clock and icons; at the top of the page it is invisible.
* **Labels that must not break mid-word** (tab names, quick actions): `FitText` shrinks the label (down to 78 %) instead of splitting a word. Do not use it inside `IntrinsicHeight` (it measures with a `LayoutBuilder`); the stat tiles use a plain scale-down `FittedBox` for that reason.
* **Checking a change**: `GALLERY_FIT=1 GALLERY_WIDTH=360 REDESIGN_GALLERY=1 flutter test test/redesign_learner_gallery_test.dart` (also `_services_`, `_staff_`, `_entry_`) renders each screen at that width with the text policy and a simulated notch; `SHELL_GALLERY=1 flutter test test/shell_fit_gallery_test.dart` renders the whole shell (status bar, tabs, scrolled content). Try 320, 360 and 411.
