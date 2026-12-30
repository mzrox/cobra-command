# COBRA Command — Design System (v2 "Signal")

Mood: **a night-flight cockpit** — a dark, quiet cabin of warm graphite; instruments drawn with hairlines and tabular numerals; one vermilion signal light that only glows when something needs you or is live. Linear's calm precision, with a restrained sci-fi instrument edge.

Implementation: QML in `qml-v2/`. Tokens come from Python as the context object **`t`** (app.py `THEME2`). Never hard-code colours, sizes or radii in QML — always `t.*`.

## 1. Colour (OKLCH source → hex in `t`)

Strategy: **Restrained**. Tinted graphite neutrals (chroma 0.004–0.007 toward the accent hue 36°) + one accent used ≤10% of any screen.

| token | OKLCH | hex | use |
|---|---|---|---|
| `t.bg` | 0.155 0.004 36 | #0e0c0b | window background, behind planes |
| `t.rail` | 0.180 0.005 36 | #141110 | sidebar plane (second neutral layer) |
| `t.surface` | 0.200 0.005 36 | #181514 | main content plane |
| `t.raised` | 0.245 0.006 36 | #231f1e | inputs, hovered rows, controls |
| `t.overlay` | 0.235 0.006 36 | #211d1c | command palette, menus, popovers |
| `t.line` | ink @ 7% | — | hairline dividers, input borders |
| `t.lineStrong` | ink @ 12% | — | overlay borders, focused input border (with accent) |
| `t.ink` | 0.965 0.004 36 | #f6f2f1 | primary text (16.4:1 on surface) |
| `t.ink2` | 0.800 0.006 36 | #c1bcbb | secondary text (9.7:1) |
| `t.ink3` | 0.665 0.007 36 | #989291 | meta, placeholders (5.9:1) |
| `t.ink4` | 0.520 0.007 36 | #6d6866 | disabled, decorative only (never text you must read) |
| `t.accent` | 0.690 0.185 38 | #f7693b | signal vermilion: primary action, selection, live state |
| `t.accentHi` / `t.accentLo` | — | #ff8755 / #db4d29 | hover / pressed of filled accent |
| `t.onAccent` | 0.180 0.010 36 | #16100f | text on accent fills (6.3:1) |
| `t.success` | 0.760 0.150 155 | #52cd86 | ok, up, done |
| `t.warning` | 0.820 0.150 85 | #f0bb3b | slow, expiring, attention |
| `t.danger` | 0.665 0.205 20 | #f84e5d | destructive, down, error |
| `t.info` | 0.740 0.120 245 | #65b2f1 | neutral info |

Tints: `t.tint(color, alpha)` is not available in QML — use `Qt.alpha(color, a)` (Qt ≥ 6.5) e.g. selection fill `Qt.alpha(t.accent, 0.12)`, hover fill `Qt.alpha(t.ink, 0.05)`.
Accent is user-selectable in Settings (vermilion default; also cobalt, jade, iris, amber) — always reference `t.accent*`.

## 2. Typography

One family: **Inter** (UI, headings, body) + **JetBrains Mono** only for readouts (numbers, timers, code, keyboard shortcuts). Tabular numerals for all changing numbers (`font.features: { "tnum": 1 }`).

| role | size/weight | token |
|---|---|---|
| display (page title) | 26 / 600, letter-spacing −0.4 | `t.fsDisplay` |
| title (section) | 16 / 600 | `t.fsTitle` |
| heading (card/row title) | 14 / 500 | `t.fsHeading` |
| body | 13 / 400 | `t.fsBody` |
| small (meta) | 12 / 400 | `t.fsSmall` |
| micro (badges, kbd) | 11 / 500 | `t.fsMicro` |
| readout | mono 20–32 / 500 tnum | `t.fsReadout` |

Sentence case everywhere. **No ALL-CAPS tracked labels.** Section headers are plain `title` text, optionally with a muted count.

## 3. Space, radius, elevation

- 4-pt grid: `t.s1`=4 `t.s2`=8 `t.s3`=12 `t.s4`=16 `t.s5`=20 `t.s6`=24 `t.s8`=32 `t.s10`=40.
- Window gutter: planes float on `t.bg` with **10 px gaps** (`t.gap`) — sidebar and content never touch each other or the window edge.
- Radii (sharp, instrument-like): `t.r1`=4 chips/kbd · `t.r2`=6 controls/rows · `t.r3`=8 cards/popovers/inputs · `t.r4`=12 planes.
- Elevation by **tone, not borders**: bg → rail/surface → raised. Only overlays (palette, menus, toasts) get a 1 px `t.lineStrong` border + soft shadow (`RectangularShadow`, blur 32, y 12, black @ 45%).
- Borders on resting content cards are **not used**. Separate content with spacing, tone, or a hairline `t.line` divider.

## 4. Components (qml-v2/)

All interactive components implement: default · hover · pressed · focus (2 px accent ring @ 55%) · disabled · loading where relevant. Hover is detected with `HoverHandler` (never a parent MouseArea's containsMouse), and **never changes layout** — only colour/opacity.

- `Icon` — Lucide glyph by name (`name: "search"`), size 16 default, colour inherits `t.ink2`.
- `Button` — variants `primary` (accent fill), `secondary` (raised fill), `ghost` (transparent), `danger`; sizes sm(28)/md(32)/lg(40); optional icon; optional `confirm` (second click within 3 s, label turns "Confirm?").
- `IconButton` — 28/32 square ghost button with tooltip.
- `TextField` / `SearchField` — raised fill, r3, 36 px, focus ring.
- `Toggle` — 34×20 switch, accent when on.
- `Segmented` — pill group, selected = raised fill + ink; for sub-views.
- `ListRow` — 36–44 px row: leading icon/avatar, title, subtitle, trailing meta/kbd/actions (actions fade in on hover via opacity), selected state = accent tint + 2 px leading **dot** (not a side stripe).
- `Section` — title + optional count + trailing actions; spacing above 24, below 12.
- `Plane` — the floating rounded surface (sidebar, content).
- `Badge` — 18 px pill: neutral / accent / success / warning / danger, icon + text.
- `Kbd` — mono keycap for shortcuts.
- `Readout` — instrument value: mono tnum value + small label + optional delta/sparkline.
- `Meter` — 4 px track with fill; colour by state.
- `EmptyState` — icon in a hairline circle + one sentence that teaches + primary action.
- `Skeleton` — shimmer-free placeholder blocks (static tone, no animation).
- `Toast` — bottom-centre, overlay style, icon + text, 2.8 s.
- `Menu` / `Popover` — overlay style, items are ListRows.
- `Tooltip` — small overlay chip after 600 ms; placed so it never covers the cursor.
- `ScrollBar` — 6 px thumb, appears on hover/scroll only.

## 5. Layout & navigation

- **Shell**: `Sidebar` (232 px, collapsible to 60) + `Content` plane. Sidebar: wordmark, "Search or run a command…" field with `Ctrl K`, nav (Home, Clients, Apps, Convert, Assistant, Work, Planner, Clipboard, System, Me), spacer, Settings, live system pulse (CPU/RAM readouts).
- **Command palette** (Raycast-grade): centred overlay 680 px wide, input on top, grouped results as ListRows, right-hand detail/preview when useful, footer with action hints (`↵ Open  ⇧↵ More  ⌃↵ Alt`). Meta+Space opens COBRA with the palette focused; Esc closes palette, Esc again hides the window.
- Page header: display title + one-line context + page actions (right). Content max width 1080 for reading pages; dashboards use a 12-col flexible grid with 16 px gutters.

## 6. Motion

- State changes 160 ms `Easing.OutQuart`; overlays 200 ms opacity + 6 px rise; hover colour 90 ms.
- No looping animations except while something is genuinely live and visible (assistant thinking, recording) — and those stop when not visible or when Reduce motion is on (`cfg.reduceMotion`).
- No page-load choreography.

## 7. Sci-fi instrument layer (user asked for MORE sci-fi — use these deliberately)

- Live states get a soft accent glow dot (`Qt.alpha(t.accent, .35)` halo), e.g. focus timer running, assistant thinking, recording.
- Readouts use mono tabular numerals with a hairline baseline rule.
- Empty states and the Home header may use a faint hairline grid (`t.line` at 4%) — never behind dense content.
- **Instrument panels**: important live/data blocks (focus, systems, assistant status, gauges, palette) sit in a panel with `Qt.alpha(t.ink, .025)` fill, 1 px `t.line` border, and `UiBrackets` corner ticks (accent-tinted when live).
- **UiGauge**: tick-ring gauge (60 ticks, majors every 5) for timers, quotas, progress; glows when live.
- **UiSegMeter**: segmented cell meters for CPU/memory/disk/battery and any ratio — not smooth bars.
- **UiBackdrop**: the content plane has a faint 32 px hairline grid and a soft accent light from the top-right corner (static).
- **Mono micro-labels** (`t.mono`, `t.fsMicro`, sentence/lower case) for units, sub-readouts and system metadata — never ALL CAPS tracked.
- **Glow** = `RectangularShadow` with `Qt.alpha(t.accent, .6–.8)` behind small live markers (nav marker, live dots, selected chip) — never behind big surfaces.
- **Signal line**: a 1 px accent gradient line that lights under focused primary inputs (see CommandPalette).
- Optional window **glass** material (Settings → Appearance): window becomes 88% opaque with KWin blur; off by default for performance.
