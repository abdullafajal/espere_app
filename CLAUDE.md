# Espere app — rules for every change

Espere is a Flutter expense and split app. The owner reviews every screen closely, and
the app must look and behave the same everywhere. Read this before touching UI.

## Design consistency (must follow)

### Colours
- Only the theme tokens in `lib/theme/app_theme.dart` (`AppColors`, `KitColors` in
  `lib/widgets/ui_kit.dart`). The palette is the user's accent (lime by default; it can
  change in Settings, so never hard-code `#C8E64B`), ink (`AppColors.dark`) and the greys.
- **No orange, red, green or any other status colour.** Over a limit stays in the app
  colours (ink or accent); the words say it's over (`OVER` tag, "₹X over").
- No new hard-coded `Color(0x…)` in screens. If a shade is missing, add it to the theme
  or `KitColors` and reuse it.

### Progress and bars
- **One bar style everywhere: a smooth bar with round ends**, filled to the exact share
  (the owner picked this over blocks and capsules). No block/segmented bars, no
  `LinearProgressIndicator`, no hairline `Container` lines, no hand-made bars.
- Use only:
  - `ProgressBar` (`lib/widgets/progress_bar.dart`) — one value (budgets, limits, a
    week's or today's share).
  - `ShareBar` (`ui_kit.dart`) — several parts in one bar (spent by category, what's left
    in lime) side by side with a hair-thin gap, with an optional month-gone mark.
  - `MiniBar` (`ui_kit.dart`) — the thin bar under a row (Home rows, Budgets list), with the month-gone mark.
  - Anything custom-drawn goes through `BarPainter` (`ui_kit.dart`).
- **Every progress bar carries the time-gone tick** (a grey line): the month bar, every
  budget row, the Budgets overall bar, budget detail, the carousel's budget bar
  (`ProgressBar(mark: ProgressBar.monthGone(month))`), the week bar (end: all 7 days
  shown have gone) and today's bar (how much of the day has gone). On the last day it sits
  at the end. None for past months. This includes the Worth knowing cards (budget card,
  by-the-30th, "Where it's going" share bar; the this-month-vs-last bars sit at the end
  since both cover the same days). On light cards it is a grey tick without a ring
  (`ShareBar.light`, `MiniBar`, `ProgressBar(mark:)`).
- Cards with switchable views (Home Month / Week / Today) keep the height of their
  tallest view, so switching never moves what's below.
- Colour: **lime (accent) while within the limit, ink (`AppColors.dark`) once over it** —
  the same rule on every screen (not dark at 80%).
- Bars show the exact share, never rounded.
- Charts (vertical bars, lines) are fine; they are not progress bars.

### Icons
- **Category icons are always circles**: `AppColors.categoryFill` background,
  `AppColors.categoryInk` icon. Never a rounded square, never dark or coloured when a
  budget is over. A small colour dot on the circle is allowed (category colour in a chart).
- Row icons everywhere else (Settings rows, list rows) are circles too, on `AppColors.surface`.
- Material Rounded icons only.

### Keep more (Home)
- Cards that help people spend less praise what wasn't spent and turn it into something
  they want: the kept jar and days under your share (`lib/widgets/keep_more_cards.dart`),
  plus Small buys and This week's challenge in Worth knowing. Numbers come from
  `KeepMore` (`lib/services/keep_more.dart`): kept = daily share − spent, per finished day.
  Never shame: missed days are grey, never a warning colour.

### Customise Home
- Home is a list of cards the person sets up (`HomeLayout`, `lib/services/home_layout.dart`,
  saved on the phone, no server change): order, hidden/added cards, each card's style, which
  data it shows and how many rows. Ready-made layouts live in `HomeLayout.presets`.
- The top card (Month / Week / Today) and Add expense always stay first. Every part of Home can be
  changed: the top card (`HomeTopConfig`: ink or white (`LensInk`), full or compact, which tabs and
  the one it opens on, Month's big number / picture / tiles / chips, Week's style and lines, Today's
  bar, timeline and Done) through `showTopCardEditor`, and the greeting and Add expense row
  (`HomeBarsConfig`) through `showBarsEditor`. Old saved layouts load with the defaults.
- The bell stays as it is (lime circle, ink dot, no count).
- "Customise Home" sits at the bottom of Home; pressing and holding a card also starts editing.
  While editing, Done replaces the bell. Editor: `showCardEditor` (`home_customise.dart`) with a
  live preview, Style tiles, "How many" pills and on/off rows.
- A new card: add its `HomeCardSpec` (styles, fields, counts), draw it from `HomeCardConfig`
  (`config.style`, `config.on('field')`, `config.count`) and add it to `_cardFor` in the
  dashboard. New card widgets go in `lib/widgets/home_cards.dart` and follow every rule here.

### Money and numbers
- Home measures everything against **the month's income**. Daily share = income ÷ days in
  the month; a week's share = daily share × 7. Don't mix the budget, the spending average
  and the all-time balance in one card.
- No income that month: don't show a share/ring; say "Add …'s income to see …".
- Indian grouping with the currency symbol (`₹1,23,456`), a true minus `−` for spending,
  `+` for money in, tabular figures for numbers that line up.
- Every number needs words saying what it is ("of ₹42,000", "left", "over").

### Building blocks (`lib/widgets/ui_kit.dart`) — reuse, don't re-create
- `SectionHeader` — section title, optional count badge, small "See all ›" pill. No
  underlined text links.
- `Plate` — the soft panel a picture/bar sits on inside a card (dark inside dark cards).
- `InsightCard` — topic, one big number, one line of why, a picture on a plate, one
  `CardAction`. The most urgent card is dark and comes first.
- `CategoryUsageRow` — round icon, name, `MiniBar`, amount and share; tap to expand.
- `DayHeader` — "TODAY · −₹801" above a day's entries. Lists of entries are grouped by
  day with the day's total; rows inside a day show the time only (`TransactionTile(timeOnly: true)`).
- `CardAction` — full-width button at a card's bottom (label left, icon right).

### Buttons and controls
- Save / Add / Update buttons are text only — **no tick icon**.
- Everything pressable is wrapped in `SpringPress` (scales down a little and springs back). No ripple,
  splash or tint on touch (the theme uses `NoSplash`); the website also turns off the browser's blue tap flash.
- Tabs and segmented switches look and move like the nav bar: use `SegmentTabs`
  (`ui_kit.dart`) with an icon for every tab. Dark track; the accent pill rides the spring
  (`AppMotion.move`) to the picked tab, which widens and shows icon + label in a row; the
  others show a muted icon over a small label. One haptic tick when it lands.
- Picking a category uses `CategoryCarousel` everywhere (most-used first, loops), never a
  dropdown or grid.
- Stacks of cards you swipe through use `SwipeDeck` (`lib/widgets/swipe_deck.dart`), the
  same feel as the Budgets deck (Home Worth knowing uses it).
- Swipeable decks/carousels (Budgets deck, category carousel, Home Worth knowing) show a
  swipe icon with "Swipe" next to their dots and nudge once on first show (first time in
  view), so people know they swipe.

### Motion and haptics
- Movement: springs (`AppMotion.move`). Things appearing: `AppMotion.easeOut`
  (cubic 0.23, 1, 0.32, 1). Indicators sliding: `AppMotion.easeInOut`. Never ease-in.
- UI animations stay under ~300 ms (sheets up to ~450 ms). Don't animate things people
  do many times a minute (keypad keys only get the press feedback).
- Never animate from scale 0; start at ~0.95 with a fade.
- The edit ("dust") animation (`MorphText` / `MorphIcon`) plays only for data the user
  just changed (`EditAnimation.armed`) and respects the Settings toggle; never on app open.
- Haptics through `AppHaptics`, in sync with the animation, once (no double buzz from
  hidden tabs — they sit in `TickerMode`).
- Scroll with `EspereScrollPhysics` (no overshoot).

### Text
- UI copy in plain English, short sentences, from the user's side ("You get back ₹1,250").
- Any `TextStyle` used outside the theme (in `AnimatedDefaultTextStyle`, `TextPainter`,
  canvas text) must set `fontFamily: AppTheme.fontFamily`, or it falls back to another font.

## Checks before every push
1. `flutter analyze` — no errors.
2. `flutter test` — all pass (unit tests in `test/`).
3. Screen previews: `flutter test test_preview/screens_preview_test.dart --update-goldens --plain-name <name>`
   (goldens are git-ignored); look at the ones you changed.
4. Grep for the things above before pushing, e.g.
   `grep -rn "LinearProgressIndicator\|BlockBar\|Colors.orange\|Color(0xFF" lib/screens lib/widgets`.

## Releases
- **Bump `version:` in `pubspec.yaml` (both name and build number) for every change that
  reaches `main`.** Never publish two different APKs with the same version code: phones
  refuse to update ("App not installed").
- The website APK (`.github/workflows/publish-apk.yml`) is the arm64 build
  (`--split-per-abi`), the same as the tested CI APK. The universal APK failed to install
  on some 64-bit-only phones.
- Backend lives in the `montra` repo (Django on PythonAnywhere): after merging, deploy
  with `git pull`, `python manage.py migrate`, then Reload.
