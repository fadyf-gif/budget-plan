# Visual identity

The application should look like something a household trusts with its money:
deliberate, quiet and precise. The working rule throughout is that restraint
reads as confidence, and that nothing decorative may come between a household
and a figure they opened the app to read.

## Palette — Meridian

Deep navy against warm cream, forest green for what is going well, and a
champagne hairline in the few places that earn one. It is the default for a
new household; the three earlier palettes are untouched and still selectable.

### Light

| Role | Hex |
|---|---|
| Primary background | `#F6F3EE` |
| Surface and elevated cards | `#FFFFFF` |
| Feature surface (the one deep card) | `#16293B` |
| Text on the feature surface | `#F2EFE9` |
| Primary text | `#16222E` |
| Secondary text (eyebrows, notes) | `#16222E` at 62% over the surface |
| Hairline | `#16222E` at 9% |
| Primary accent | `#2F6B55` |
| Secondary accent (champagne) | `#B08D57` |
| Positive figures | `#2F6B55` |
| Warnings and negative figures | `#A4443A` |

### Dark

| Role | Hex |
|---|---|
| Primary background | `#0D1821` |
| Surface and elevated cards | `#142230` |
| Feature surface | surface lifted 10% toward the accent |
| Primary text | `#E8EDF2` |
| Primary accent | `#7FB39F` |
| Secondary accent (champagne) | `#C9A574` |
| Positive figures | `#8FD0A0` |
| Warnings and negative figures | `#E8A197` |

### Chart series, in order

Light: `#1E3A56` navy · `#2F6B55` forest · `#B08D57` champagne · `#955D73`
plum · `#6A5F96` · `#A4762A` · `#3E7C70` · `#77776A`

Dark: `#9FC2E0` · `#7FB39F` · `#C9A574` · `#D59BB0` · `#B4A9DD` · `#E0C07A` ·
`#9FCFC4` · `#BFBFB0`

Colour never carries meaning alone: every series prints its own figure as
text, and bars and lines are labelled. The first four series are at least 25
ΔE apart in CIELAB — plainly different to the eye rather than merely different
in lightness — and each one holds at least 3:1 against the card it sits on.
Body text holds at least 4.5:1 on both the page and a card, in both modes and
in all four palettes. All of this is asserted in `test/premium_test.dart`.

## Typography

Roboto is the only family available on both Android and Windows without
shipping a font file, so the character comes from weight, size and spacing
rather than from a typeface. Money is set with tabular figures, so columns of
amounts line up the way they do on a statement.

| Role | Size / weight / tracking |
|---|---|
| Headline figure | 40 / 600 / −1.1 |
| Page title | 28 / 600 / −0.6 |
| Section title | 23 / 600 / −0.4 |
| Card title | 16 / 600 / −0.1 |
| Body | 14 / 400, line height 1.45 |
| Note | 12.5 / 400, muted |
| Eyebrow | 11 / 600 / +1.1, uppercase, muted |

## Components

All in `lib/ui/`, used everywhere rather than restyled screen by screen.

| Component | What it is for |
|---|---|
| `PageBody` | Every screen's frame: title, subtitle, actions, sections that arrive in order |
| `Panel` | The standard card: hairline, 14px radius, one soft shadow |
| `FeatureCard` | The single deep card on a screen, for the thing most worth reading |
| `DashboardIntro` | Where the household stands, in one figure, with an honest line under it |
| `HeadlineFigure` / `MetricStrip` | Headline numbers with eyebrow labels and hairline separators |
| `CountingMoney` | A figure that counts up once, to exactly its value |
| `ProgressTrack` | A thin track that fills to its value and stops |
| `Eyebrow`, `StandingDot`, `MoneyText` | Labels, status lines, and money in tabular figures |
| `Reveal` / `revealed()` | Staggered entrances |
| `Hoverable` | A card that lifts slightly under a mouse, on desktop only |
| `Motion` | Every duration and curve in the app |

## Motion

Two rules decide all of it.

**Nothing stands between a household and a figure.** Entrances are 420ms,
content is laid out and readable from the first frame, and the stagger between
sections is capped at 440ms however long the page is.

**Nothing repeats forever.** Every animation in the app runs once and stops.
There is no shimmer, no pulse and no loop, so a dashboard left open on a desk
is not spending battery.

| Animation | Purpose |
|---|---|
| Section entrance (fade + 14px lift, staggered) | Gives a screen an order to be read in |
| Counting figures | Draws the eye to the figure that matters, and only on first appearance |
| Chart draw-on (left to right) | Shows the shape of a trajectory as it is read; axes are drawn in full first, so the scale never moves |
| Progress fill | Makes a proportion legible at a glance |
| Page transitions (fade forwards) | One consistent movement between screens |
| Card lift on hover | Desktop affordance; never on touch |

Timings: 160ms for feedback, 280ms for a change of state, 420ms for an
entrance, 620ms for a count or a fill. One curve, `easeOutCubic`, decelerating
with no overshoot or bounce.

### Honesty in motion

A figure that is counting can only be read as **smaller** than it really is,
never larger: the count runs from zero upward and stops exactly on the value.
When a balance changes because a record changed, the new figure appears at
once rather than drifting, because a number moving under the eye is a number
misread. Both are tested.

### Reduced motion

`MediaQuery.disableAnimations` is honoured everywhere, and by showing the
finished state immediately rather than by playing a faster animation. Counting
figures appear at their value, entrances are already complete on the first
frame, progress tracks are already filled, charts are drawn whole, and hover
lifts are switched off.

## What was not done

* No new dependency was added. No font file, no animation package, no chart
  library.
* No illustration, photograph or decorative image. The only drawn ornament is
  three thin arcs in the dashboard introduction, painted in code.
* Glassmorphism, blur, neon and heavy gradients were all avoided deliberately.
  The only gradients are the barely-visible wash behind the introduction and
  the fill under the first chart series.
* No calculation, database, encryption or backup file was touched. The
  redesign changed eight files, all of them screens, shared widgets or theme.
