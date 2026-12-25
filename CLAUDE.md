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
- Home is the top card (the main number), Add expense, then a **board** the person sets up
  (`HomeLayout.items`, `lib/services/home_layout.dart`, saved on the phone, no server change):
  number tiles (`HomeTileSpec`: Small, Wide or Large, `HomeItem.size` 0 / 1 / 2) and cards
  (`HomeCardConfig`, Short or Full via `HomeLayout.blockConfig`). `HomeBoard`
  (`lib/widgets/home_tiles.dart`) puts two small tiles that sit next to each other in one row; a
  small tile next to anything else sits alone. Things stay where the person drags them (no
  auto-filling of gaps). Layouts saved before (`v` < 3) load with `HomeBoardRows.packed`, so they
  look the same. Old saved layouts (cards only) load as full cards.
- Tiles are one number each, with words saying what it is and the question it answers; their
  numbers come from `HomeStats` (`lib/services/home_stats.dart`: phone entries with the server's six
  months laid over them). Wide tiles add a small bar chart beside the number, Large a bigger one under
  it (`TileSparkPainter`, `fill`). Saving tiles that
  are good news are lime. No income: the tile says "Add …'s income to see this.", never a share.
- First time: a "Make Home yours" invite opens `showHomeSetup` (what it's for → `HomeLayout.packs`,
  the main number with Simple / Detailed, then the tiles). "Keep this" hides the invite.
- Editing (like a phone's quick-panel edit screen): press and hold any tile or card and it lifts (a
  little bigger, a shadow, one haptic) and follows the finger; the others slide out of its way (`_Slot`,
  spring) and a dashed spot shows where it lands; near the top or bottom the page scrolls (on the
  frame clock, speed per second), but only once the finger has moved toward that edge, so picking up an
  item that already sits near the bottom never runs the page away. Let go and it flies from the finger to its place above everything
  (an overlay, `_flyHome`; inside the board it would pass under later items) and settles from its
  lifted size; its place stays empty until it lands. No `Opacity` on edit frames (a light wash on
  top instead), so sliding stays cheap. Home enters
  editing on that same hold, and scrolls by the frames it adds so the spot stays under the finger. "Edit
  Home" at the bottom also starts it. While editing, the top of Home is a round gear button (Home
  settings: Lock Home layout, Greeting and Add expense, Start again with the setup; no words on it),
  an Undo / Redo pill in the middle (steps back and forward through this editing session's changes; cleared on
  Done) and Done, then "Touch and hold
  to change order.". Every item sits in a `HomeSelectFrame`: a soft ring, a **minus badge** top-left
  (hides it; "… hidden · Undo" via `HomeUndoBar` for 5 s), an **Edit** pill in the middle of cards
  and the top card (cards: `showCardEditor`; top card: `showHomeChoices` → Change the main number /
  Card options; tiles have none) and a **resize handle on the ring where the item grows
  (`HomeHandle`), shaped like the outline there**: Small tiles (grow wider) a straight line on the
  middle of the right side; Wide and Large tiles (narrower or taller) an arc that bends with the
  bottom-right corner; cards and the top card (taller) a straight line in the middle of the bottom.
  Cards count only down; a tile's handle counts right and down both (a tile at the right edge has no
  room to the right). While a tile is pulled to a new size the outline jumps to where it will be:
  Wide or Large take the whole row (a small tile on the right moves down to the next line). The item is a little faded while editing; the minus is ink
  (no red). Anything starting on the handle is a resize (`EagerGestureRecognizer`: no scroll, no
  pick-up). Down or right is bigger, up or left smaller, one size per `HomeSelectFrame.step`; while
  pulling, an outline in the overlay stretches with the finger and says the size it will take ("Wide ·
  Whole row, with a chart"), a haptic tick per step. The size changes only when the finger lifts, then
  the item grows into it (`_RenderSlide`). A tap on the handle gives the next size. Sliding is done
  while painting (`_RenderSlide`, board on its own layer), so it starts in the same frame as the change.
  The card inside a frame is `IgnorePointer` (its own buttons are off), wrapped in an opaque
  `Listener` so a hold still lands on the item and picks it up (without it, holding while editing
  did nothing). Move up / Move down are screen-reader actions on each frame. "⊕ Add a tile or card" at the bottom
  opens `showTileGallery` (tabs by question, real previews, tap to add or take off). Never call the
  accent "lime" in copy (it can change).
- Lock and sync: `HomeLayout.locked` (Settings → Look → Lock Home layout, or Home settings while
  editing). Locked: no hold-to-edit, no Edit Home, no setup invite; Home shows "Home is locked · Unlock
  in Settings". The layout is saved on the phone with a time `t` and on the server
  (`/api/home-layout/`, `HomeLayoutSync`: queued as `home_layout` / `save`, the newer copy wins on
  pull), so it comes back after a reinstall. Logout clears the phone copy.
- The top card (Month / Week / Today) and Add expense always stay first. The bell stays as it is
  (lime circle, ink dot, no count).
- A new tile: add a `HomeTileSpec` and its case in `HomeStats.value`. A new card: add its
  `HomeCardSpec`, its short / full looks in `blockConfig`, draw it from `HomeCardConfig` and add it to
  `_cardFor` in the dashboard and the gallery's card list.

### Spend map (places)
- Optional, off by default: Settings → "Save where I spend" (`Places`, `lib/services/places.dart`,
  prefs `places_on`) shows `showPlacesIntro`, then asks for location **while in use only**. Never
  in the background.
- Payments added by themselves (`AutoExpenseService.addPlaces`, on start, on resume and after adding;
  tried again up to 4 times while Espere is open): whenever Espere opens, those of the last 24 hours
  without a place get the place it is opened at (the owner's choice). More than 10 minutes after paying,
  the receipt says "Opened here" (`latePlaces`), because the phone may have moved. Quick Add
  looks too when such an entry is opened. Taken off by hand (`placeSettled`, on the phone only), it is not
  looked for again.
- **Save place** on the "₹60 added" notification (`SavePlaceActivity.kt`, only with places on and
  allowed): a small ink sheet reads the spot in a few seconds and closes; Espere doesn't open. It only
  leaves the spot in `SavedPlaces`; the app puts it on the entry (`_takeSavedPlaces`), and it wins over
  where Espere is opened. It is on screen, so no background location permission is needed: never add one.
- **On Quick Add** (`_whereLine`; new entries and edited ones alike, the owner's choice): the place is a line of its own under When. None: "Add current location";
  one: the area with its city small under it, then **Use current** (location icon) and ✕ on the same line.
  **Use current** shows only when the phone is somewhere else (`_atCurrent`, a quiet look on opening), never when the place
  already is the current one. Both buttons go straight to where the phone is now, no list
  (the owner's choice); nothing found keeps the old place. A tap on the name opens `showPlacePicker`
  (`lib/widgets/place_picker.dart`): rename, places spent at before, or a typed name (`Places.search`).
- The place is read once when adding (`Places.here()`: GPS for up to 8 s,
  stops at the first fix within 25 m, keeps the closest; 5 decimals) and named with the phone's
  geocoder (`bestName` / `areaName`: Google lists up to 5 answers from the smallest area up; the
  smallest named area wins (an area answer's feature name, then `neighbourhood` from an address line,
  then the sub-locality), e.g. North Ghonda before Shahdara; never a part of a building (`Places.building`:
  Block 16, Tower B, Plot 4, Gate 2, 3rd Floor), so Sector 49 rather than Block 16; "Area, City"). Tapping
  the name lets people rename it (`showPlacePicker`; remembered on the phone, `Places.remember`: used for any fix within
  250 m) or Find again; it says how close the fix was. With only approximate location allowed the line says
  "Near …" and Settings asks for Precise. Works offline: `Places.locate()` gets the spot from
  GPS without the internet and the line shows at once ("Finding the name…"); the name follows
  (`nameOf`, 8 s limit, empty on failure). Entries saved without a name get one later
  (`Places.fillNames` on start and on reconnect → `TransactionStore.setPlaceName`, place only). Expenses only; income never carries a place.
- Places live on the transaction (`latitude`, `longitude`, `place`; backend `_place_from`).
  An edit that doesn't touch the place keeps it; `PlaceFix.none` clears it.
- Activity doesn't show the map itself: a round dark map button (`SpendMapButton`,
  `lib/widgets/spend_map.dart`, same height as the tabs) sits beside All / Spent / Received and opens
  `SpendMapScreen` for what the list shows (fitted to all places, pins that overlap merge into one
  with a count; a pin or row opens `showPlaceSheet`). Every entry row (`TransactionTile`, `showPlace`
  on by default) shows the place as a third line: Home's Recent, Activity, a budget's entries; off
  only in a place's own sheet.
- `SpendMap` is keyed by its places: its camera fits only when it is made, so new places make a new
  map that fits them all.
- Map: OpenStreetMap tiles (`tile.openstreetmap.org`, no key; CARTO now needs one) through flutter_map,
  calmed with `SpendMap.calm` (mostly grey, lifted). Keep "© OpenStreetMap contributors" and the
  app user agent; flutter_map caches tiles on the phone. Places are
  grouped by name within 1.5 km (150 m with no name), most spent first (`PlaceGroup.of`).
- On Home (Customise Home → the gallery's own **Places** tab, `HomeLayout.groups` + `groupCards`):
  the **Where you spent** card (`PlacesHomeCard`, spec `places`): **Map** is how it comes (Full: map
  plus the top places with a `MiniBar` each and "Open the map"; Short: map plus "Gurugram, Delhi and
  Noida · 7 places"), or List, or One place (dark card, "You spend most at"). Options: how many (3/5/7:
  the map and the list both show that many top places),
  Places under the map, How many times, Share. Setting off: it offers "Turn on Save where I spend"
  (`turnOnPlaces`, the same flow as Settings). Tiles `topplace` (Most spent at) and `placecount`
  (Places this month) from `HomeStats.places`; tile ids must not equal a card id.
- Split friends never see places.

### Profile photos
- Photos come from `GET /api/avatar/<user_id>/` (montra `AvatarFileAPIView`, signed in): `/media/` is
  only served with DEBUG on, so its links gave 404s. `?v=` changes with each new photo.
- Every photo goes through `AvatarCache` / `CachedAvatarImage` (`lib/utils/avatar_cache.dart`), never
  `Image.network`: kept in the app's own storage (works offline and after a restart), fetched with the
  token, and the person's last photo shows while a new one can't be fetched. A photo the user picks
  is put in the cache at once (`AvatarCache.put`).

### Quick Add (live receipt)
- `lib/screens/quick_add_screen.dart`, picked by the owner from the "Live receipt" prototype. Light
  screen (the app's background, white keys and category circles); the amount prints on a dark (ink) paper slip (scalloped bottom edge, `_EdgePainter`; dotted
  line, `_DotsPainter`) with "ESPERE · NEW ENTRY / FROM A BILL / EDITING / CHECK AND SAVE" and the
  day on top, then the category line (budget "₹… left after this"; over: an ink pill), the **When**
  line ("Now · 1:42 pm · Change ›", opens `showWhenSheet`) and the **place** on a line of its own under
  When, then chips: payment (tap for the next, hold for the list) and note. The note is typed on the slip itself (tap "+ Note": a line with Done takes the chips'
  place; Done, the keyboard's Done, back or closing the keyboard keeps it). The phone's own keyboard
  just covers the keypad; nothing moves or hides (`resizeToAvoidBottomInset: false`).
- While the place is looked for (`Places.canLocate()`: setting on and location allowed), its line
  shows "Finding location…" (then "Finding the name…") on a chip that a light in the accent sweeps
  across while a compass turns (`_findingChip`, `_locC`; the owner picked "C · Scan sweep"). The name
  lands with a fade and a small rise. No place came back: "Not found · Try again" (tap to look again).
- When sheet (`lib/widgets/when_sheet.dart`): a strip of the last 60 days you swipe (Today,
  Yesterday, Fri 18…, then "Earlier" for the calendar), one-tap Morning / Lunch / Evening / Night,
  and three scroll wheels (hour, minutes, am/pm; hour and minutes loop). A time later today is used
  as now. "Just now" goes back to now.
- Under the slip: categories in a row of circles that scrolls sideways (most used first, "New" at
  the end; the picked one is bigger, accent, and scrolls to the middle), "Category · 3 of 11 ·
  Swipe", then the keypad and the Save button (accent once there is an amount, "Type the amount"
  before). No quick amounts (Usual / +₹50…): the owner took them out so the whole slip shows.
- Keys stay big: at least 56 tall (50 on a short phone). When the whole screen doesn't fit, the slip
  and the category circles get tighter first (`_compact`); after that only the slip scrolls, never the
  categories or the keys. The chips sit in one line that scrolls sideways.
- Save (new entry): stamp "SAVED" on the slip, then Quick Add fades out (`_QuickAddRoute.fadeOut`)
  and the slip flies to its new row on Home (`AddedFlight`, `lib/widgets/added_flight.dart`): a
  picture of the slip shows above everything where it was, Home reloads, scrolls Recent into view if
  needed (`landNew`), the new row opens from nothing so the rows below glide down, and the slip glides
  there slowly on one soft curve (`AddedFlight.glide` = `Cubic(0.35, 0.05, 0.1, 1)`,
  `AddedFlight.flightTime` 1050 ms; the scroll 650 ms), going ink to white while its picture gives way
  to the real row; then an accent light passes over the row twice (`LandedSweep`, 2 × 1.25 s). No "Just added"
  words: the motion says it. Works on Home's Recent and on Activity (both use the `LandsNewEntry`
  mixin: `enterRow` around each row, `landFlight` after reload). Elsewhere (another tab, an older
  month, a filter that hides it): the picture just fades. Receipt check: stamp, then close.
- Edit (from a row on Home or Activity): the same flight back onto the row. The row is frozen with
  its old words while Quick Add is open and during the flight (`freezeRow`, so a sync can't change it
  out of sight; background refreshes wait while `flightBusy`); when the slip lands, `landEdit` arms
  the edit animation and unfreezes the row, so the changed words dust from old to new right there.
  Rows keep one shape (`KeyedSubtree` → `Visibility`) so their `MorphText` state survives.
- Scan (top right): Take a photo / Pick a picture → `ReceiptService.recognize` → fills the slip in
  place ("FROM A BILL", an accent line sweeps the slip while reading); asks "Already added?" first
  when the same amount is already there.

### Added for you (payments added from notifications)
- `AutoExpenseService.entries()` gives what was added by itself: to check, not added yet (`unsure`)
  and checked (60 days). "Checked" lives only on the phone (`auto_entries` in `AutoCaptureStore`,
  `espere_auto.db`): never send it to the server (the owner's decision).
- `AutoTag` ("Auto", `lib/widgets/auto_entries.dart`) sits beside the name in `TransactionTile` until
  the entry is checked or edited (`AutoExpenseService.tagged`).
- Home: `AutoReviewPill` under Add expense (overlapping category icons, "3 added for you", "₹1,208 ·
  Are these right?", round arrow). It stays with "All checked" while auto-track is on. The owner
  picked this one ("B").
- `AutoTrackReviewScreen` ("Added for you"): one ink receipt at a time, two behind. Swipe right or
  "Looks right" stamps CHECKED and the next comes; swipe left is for later; Edit opens Quick Add
  ("ADDED FOR YOU" on the slip, `flight: false`), Save comes back and stamps it, closing changes
  nothing. "All N are right" covers only entries already added. Checked tab: one long white receipt by
  day. Slips share `SlipEdge`, `SlipDots` and `SlipStamp` (`lib/widgets/slip_paint.dart`) with Quick Add.
- The same payment twice: before adding by hand, `askIfDouble` asks when an automatic entry of the
  same amount and kind is within two hours ("Same payment, keep one" / "Different payment, add it
  too"). Doubles made elsewhere (widget, another phone) show on the receipt as ADDED TWICE? with Keep
  one (the person's own stays) / Keep both. Any new way to add an expense by hand calls `askIfDouble`.
- App closed: `AutoCaptureBackground.kt` runs `autoCaptureBackground` (main.dart) without a screen and
  without network. The app waits for it at start (`waitForBackground`), so two never write at once.
  Payments wait in the queue for up to 7 days.
- The "₹60 added" notification opens that entry for editing: `/transactions/edit/<id>` →
  `AppNavigation.openEntry` → Home. The id may be the temporary one: `AutoExpenseService.currentId`.
  Links wait for the splash screen (`DeepLinkService.appStarted`).

### Home-screen widget (one widget, every size)
- One widget for data and adding (the owner removed the old Quick Add and balance widgets: don't bring
  them or a second widget back). Android only: `QuickAddWidgetProvider.kt` (keeps its old class name, or
  widgets already placed would vanish) and the `widget/` package.
- Sizes are rows × columns (`WidgetShape`): **1×2** spent today and +; **2×2** also what's left today with
  its bar, and the last 7 days in the middle (the owner's pick, "A"; no letters on a low one); **2×3** also the last entry; **2×4** also this month and the last 7 days. `WidgetPainter` draws
  the numbers as one picture at the exact size the launcher gives (app font, time-gone tick).
- **The card takes the wallpaper's colour** (the owner's choice, "A"): light, like the Samsung and Google
  folders, made of `system_accent1_200` and `system_accent2_200` in `drawable-v31/espere_widget_card.xml`, so
  the home screen changes it with the wallpaper by itself (`Look.card` is the same mix: change both). What is
  drawn on it is ink (`CardInk`), the bar too: the accent is too pale there. Only the **+** has the **app
  colour picked in Settings** (`Look.accent`: same order as `AppAccent.options`; a new accent goes in both);
  when the card is nearly that colour the + is ink. Android 11 and older: the ink card, white numbers, bar in
  the accent (white over the limit). `WidgetService.refresh`
  after anything that changes entries, currency or colour; it uses the full class name, because the Play
  app id differs from the code's package.
- Over the limit the bar is full and the words say "₹435 over". No income:
  "Add December's income to see what's left". Signed out: "Sign in to start", no +.
- **+** opens `QuickSlipActivity` over the home screen (its own task, Espere doesn't open). It looks and
  works like Quick Add without the app's top row (the owner's choice): the same slip (category with its
  budget, When with Change, place, payment, note), the categories in a row, keys and Save. A small bar on
  top pulls down or taps to close. **Any change to Quick Add's slip, keys or When sheet is made here
  too** (`SlipUi.kt` parts, `WhenPanel.kt`, `PlaceLine.kt`). Icons come from the app's own icon font
  (`AppIcons.kt`, the same list as `IconMapper`: change both). On a low screen only the slip scrolls
  (`SheetLayout`). Not here: New category, renaming a place. Then the "SAVED" stamp and the slip
  lands on the widget's **amount**, where the old numbers turn to dust and the new ones gather, as after an
  edit in the app (`WidgetDust`: the times, drift and ticks of `MorphText`, change both; the same Settings
  toggle). A widget can't move by itself: it gets a new picture about 30 times a second
  (`QuickAddWidgetProvider.frames`; whole updates, Android drops partial ones when a widget has several sizes), then `showSaved`. **Never draw over the widget from the slip's screen**:
  Samsung's home screen shows widgets smaller (84%) than it tells them, so it came out bigger than the card.
  The + is a view as big as the card, under the areas that open Espere: `sourceBounds` then gives the card's
  corner, for the slip to fly to. The + is **Undo** until 7 seconds after Save. While the numbers change, the slip's empty screen is still on top and
  Android lets no touch through it, so it takes a tap on Undo itself (`undoAt`).
- On Samsung phones (`Look.SAMSUNG`) the card stays 5 dp inside its place (`Look.INSET`) and has rounder corners
  (`espere_widget_card_samsung.xml`), both measured beside Samsung's own widgets and folders.
- **Never put `clipToOutline` on the widget's card** (`@android:id/background` in the three layouts): on Android 12
  and newer it tells the home screen to leave the corners to us, and then they differ from every other app's
  widget. Without it the home screen rounds the card like the others; our own corners are only the least they get.
- The slip saves the place too (only with Save where I spend on and location allowed; else no place line):
  `PlaceFinder` looks while the slip is on screen (never after: no background location), `PlaceLine` shows
  it (finding, area and city with ✕, "Not found · Try again", "Add current location"). Save never waits for
  it: the closest fix so far goes on the entry as the slip leaves, a late name up to when the entry is
  sent, else the app names it (`Places.fillNames`). `PlaceNames.kt` has the same naming rules as
  `Places.bestName`: change both.
- `WidgetEntries` writes the entry to the saved lists and the sync queue; `WidgetSendJob` sends it after
  Undo is over (never before), also with the app closed. Anywhere else on the widget opens Espere.

### Saving and sending entries (never two for one)
- Every new transaction carries `local_id`; the server (montra `Transaction.local_id`) keeps one entry
  per id, so a repeat after a lost answer gives back the same entry. Automatic entries make it from the
  payment itself (kind, amount, time); the home-screen widget sends the same one in its own request and
  in the queue. Any new way to create an entry goes through `TransactionStore.create`.
- Change saved lists, totals or the sync queue only inside `CacheService.locked` (nested is fine), and
  never wait there for the network or for `AutoCaptureStore.lock`.
- An operation is taken from the queue as it is saved now (`SyncService._claim`) and marked `sent`. An
  edit or delete joins or cancels a waiting create only if it was never sent; else it follows it.
- Pulled lists are saved only when nothing waits to be sent. A temporary id stays in the list only
  while its create is in the queue or set aside. Never hide "duplicates" by amount and time: two real
  payments can look the same.
- The same amount from another app 3 to 10 minutes later waits in "Added for you", never added alone.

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
  dropdown or grid. The one exception is Quick Add (below), which the owner chose as a row of circles.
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
- Smooth scrolling: each Home board item and the top card sit in a `RepaintBoundary`, so one card
  animating never repaints the whole board. On screens that scroll, nothing may draw into a layer of
  its own every frame: no `Opacity` below 1, `ColorFiltered`, `ShaderMask` or `saveLayer` on cards
  (fade with a wash of the page colour on top, like `SwipeDeck`'s back cards; one `ColorFiltered`
  over all map tiles, never one per tile). The refresh rate is the phone's own choice (forcing the
  fastest one made frames that miss it judder).

### Text
- UI copy in plain English, short sentences, from the user's side ("You get back ₹1,250").
- Any `TextStyle` used outside the theme (in `AnimatedDefaultTextStyle`, `TextPainter`,
  canvas text) must set `fontFamily: AppTheme.fontFamily`, or it falls back to another font.

### Account and Google Play
- Settings → Security → **Delete account** (`showDeleteAccountSheet`): says what goes, type DELETE,
  `POST /api/account/delete/`. The server signs out every phone and deletes everything 30 days later
  (montra `accounts/deletion.py`); signing in before then cancels it (the login answer has
  `deletion_cancelled`, the app says "Welcome back. Your account will not be deleted."). The web page
  for Play is espere.in/delete-account.html.
- No storage permissions (exports are shared from the app's folder; photos via the picker) and no
  `USE_EXACT_ALARM` (Play allows it only for alarm and calendar apps): reminders are exact only after
  "Allow on-time reminders" (`SCHEDULE_EXACT_ALARM`).
- Play builds: the "Build Play bundle" workflow (`.github/workflows/build-aab.yml`) makes the .aab,
  signed with the private upload key from repository secrets (`-P espere.play=true`). Never commit
  that key; `ci-test.keystore` is only for test and website APKs.
- Play installs (`in.espere.app`) never show the update dialog or an APK link (`UpdateChecker` stops at
  the package name, even for a required update); only website installs do.
- Privacy Policy and Terms (`lib/widgets/legal_links.dart`) are in Settings → About and under the login
  and register forms. Keep them there: Play checks.
- App id: Play builds are `in.espere.app` (Play doesn't take `com.example`); website and test APKs
  stay `com.example.espere_app` so website installs keep updating. The code's package (namespace,
  Kotlin, channel names, icon aliases) stays `com.example.espere_app`: never build a component name
  from `context.packageName` + class (use the namespace). Firebase needs an Android app for each id
  (`google-services_copy.json` holds both).

### Block and report
- ⋮ menus on Friends rows, friend requests, group invitations and group settings' members use
  `safetyMenuItems` / `handleSafetyMenu` (`lib/widgets/safety_sheets.dart`: block sheet, report sheet with
  the server's reasons, optional note, "Also block"). Settings → Security → **Blocked people** unblocks.
- Rules are on the server (montra `split_expense/safety.py`): a block works both ways for friend requests,
  group invites, reminders and search. It never changes a shared group, its expenses or its balances, and
  the blocked person is never told. Any new way to contact someone must check `contact_error` there.

### Login token
- `AuthService` keeps the token in flutter_secure_storage (Android Keystore), never in plain
  SharedPreferences. Older installs' `auth_token` pref is moved on start (`AuthService.migrate()` in
  `main`, and again from `getToken`); the old copy is deleted only after the new one reads back.
  Read/write failures never crash: they read as signed out (or fall back to the old copy).
- Native code can't read flutter_secure_storage: the reminders read the plain `logged_in` flag, and
  the home-screen widget reads its own encrypted copy (`auth/SecureToken.kt`, AES-GCM with a Keystore
  key, written through the `secure_token` channel). All of these files are left out of backups.

### Private data on the phone
- Logging out (or deleting the account) removes everything personal: `CacheService.clearAll` (every
  `cache_` key except waiting invites, the sync queue, failed items, place names, Keep more) and
  `WidgetService.clear`. A new personal key must start with `cache_` or be added to `_isPersonal`.
- The offline copy (`FlutterSharedPreferences.xml`) and the widgets' numbers stay out of Google
  backups (`backup_rules.xml`, `data_extraction_rules.xml`).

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
