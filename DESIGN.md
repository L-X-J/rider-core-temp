---
version: alpha
name: Celeste Gumwall
description: "A flat, mechanical iOS style for single-purpose tools: the real object becomes the gauge. A cropped giant wheel in black #1D2221, tan #CF965A and off-white #F3F7F5 rolls its printed scale past a fixed red pointer, over an edge-to-edge celeste #A3DCCB field. Readings are huge SF Pro Expanded Heavy numerals in green-black ink #12241F; objects are drawn as thick-line cutaways that visibly deform with their value."
colors:
  primary: "#12241F"
  accent: "#CF965A"
  light:
    canvas-live: "#A3DCCB"
    canvas-calm: "#E7F5EF"
    ink: "#12241F"
    secondary: "#45605A"
    tan: "#CF965A"
    tan-deep: "#A86F38"
    rubber: "#1D2221"
    off-white: "#F3F7F5"
    pointer-red: "#C93A1E"
    on-ink: "#E7F5EF"
    step-button: "#F3F7F5BF"
    rule-live: "#12241F29"
    rule-calm: "#12241F1F"
    grid: "#12241F24"
    spoke: "#12241F8C"
    rim-edge: "#12241F40"
typography:
  reading: { fontFamily: SF Pro Expanded, fontSize: 104px, fontWeight: 800, lineHeight: 1.2, letterSpacing: -4px }
  setting: { fontFamily: SF Pro Expanded, fontSize: 84px, fontWeight: 800, lineHeight: 1.2, letterSpacing: -3px }
  stat: { fontFamily: SF Pro Expanded, fontSize: 46px, fontWeight: 800, lineHeight: 1.2, letterSpacing: -1px }
  row-value: { fontFamily: SF Pro Expanded, fontSize: 34px, fontWeight: 800, lineHeight: 1.2 }
  unit: { fontFamily: SF Pro Expanded, fontSize: 26px, fontWeight: 600, lineHeight: 1.2 }
  dial-number: { fontFamily: SF Pro Expanded, fontSize: 23px, fontWeight: 800, lineHeight: 1.2 }
  headline: { fontFamily: SF Pro, fontSize: 34px, fontWeight: 700, lineHeight: 1.2 }
  object-title: { fontFamily: SF Pro, fontSize: 30px, fontWeight: 700, lineHeight: 1.2 }
  target: { fontFamily: SF Pro, fontSize: 24px, fontWeight: 700, lineHeight: 1.2 }
  section: { fontFamily: SF Pro, fontSize: 22px, fontWeight: 700, lineHeight: 1.25 }
  button: { fontFamily: SF Pro, fontSize: 20px, fontWeight: 600, lineHeight: 1.2 }
  status: { fontFamily: SF Pro, fontSize: 19px, fontWeight: 500, lineHeight: 1.25 }
  body: { fontFamily: SF Pro, fontSize: 17px, fontWeight: 400, lineHeight: 1.3 }
  note: { fontFamily: SF Pro, fontSize: 16px, fontWeight: 400, lineHeight: 1.3 }
  caption: { fontFamily: SF Pro, fontSize: 15px, fontWeight: 400, lineHeight: 1.33 }
  axis: { fontFamily: SF Pro, fontSize: 13px, fontWeight: 400, lineHeight: 1.38 }
rounded:
  pill: 9999px
  step-button: 9999px
  line-cap: 9999px
spacing:
  margin: 24px
  dimension-margin: 20px
  group-gap: 30px
  row-height: 52px
  log-row-height: 48px
  step-button: 60px
  cta-height: 66px
  cta-height-detail: 62px
  dial-radius: 430px
  dial-tread: 24px
  dial-scale-band: 70px
  dial-inner-rim: 16px
  ground-line: 3px
  ground-line-detail: 4px
---

# Design System: Celeste Gumwall (iOS)

All dimensions are iOS points (front matter writes `px`; 1px = 1pt). Reference device: iPhone 17 Pro, 402pt wide. Light mode is the only look. Translucent tokens are written as `#RRGGBBAA`. `lineHeight` values are approximate ratios for the system defaults.

## 1. Visual Theme & Atmosphere

Celeste Gumwall looks like a well-painted machine: a flat field of racing celeste, a tan band, black rubber, one red needle. It suits tools that do one physical thing and show a live number while they do it. Nothing imitates metal or glass; every part is a flat colour with a thick, confident edge, closer to a workshop poster than to a skeuomorphic gauge.

The signature move is that **the object is the instrument**. Instead of placing a generic dial on the screen, take the thing the tool acts on, crop it huge, and print the scale directly on its surface. On the reference screen a wheel 860pt across rises from below the header; its tan side band carries the numbers, and the whole wheel turns under a fixed red pointer as the value climbs. For another subject, use whatever part already rolls, slides or fills: a tape reel, a drum, a bezel, a measuring strip, a cup wall.

The second move is the **honest cutaway**. The same object is sliced and stood on a ground line, and its outline sags, bulges or flattens according to the reading, so a list of items can be judged by shape before a single digit is read.

**Key Characteristics:**
- Edge-to-edge celeste `#A3DCCB` on live screens, pale mint `#E7F5EF` on list and history screens
- A cropped giant dial, 430pt radius, built from three concentric bands: black, tan, off-white
- Scale and numerals printed on the object; the object moves, the red pointer stays
- SF Pro Expanded Heavy numerals from 34 to 104pt; everything else is standard-width SF Pro
- Thick-line cutaways that stand on a full-width ink ground line and deform with the value
- Red `#C93A1E` is the needle and the low warning, nothing else
- No cards, no borders, no gradients on surfaces; ink capsules and pale discs are the only controls

## 2. Color Palette & Roles

### Ink
- **Ink** `#12241F`: all primary text, scale marks, ground lines, the main button, slider and toggle fill, the lead chart line.
- **Slate** `#45605A`: supporting text on the mint canvas, and the clamp or fixture part of a cutaway. On celeste keep supporting text in full ink.
- **Mint on ink** `#E7F5EF`: label and glyph on the ink capsule.

### Fields
- **Celeste** `#A3DCCB`: background whenever the tool is running or being set.
- **Mint** `#E7F5EF`: background for inventory and history.
- **Off-white** `#F3F7F5`: inner rim, cutaway interior, the "still to go" arc and the target mark; at 75% it fills the step buttons.

### Object materials
- **Rubber** `#1D2221`: outer band and contact patch.
- **Tan** `#CF965A`: the band that carries the scale; cutaway walls.
- **Deep tan** `#A86F38`: 2pt edge line at 70% on the tan band; the second series in charts.
- **Pointer red** `#C93A1E`: the needle, and any reading below 85% of its target.

Contrast: Ink on Celeste 10.5:1; Ink on Mint 14.4:1 (same for Mint on Ink); Ink on Tan 6.3:1; Slate on Mint 6.1:1; Red on Mint 4.6:1. Slate on Celeste is 4.4:1, so avoid it for small text. Deep tan on Mint is 3.7:1: fine for a 3pt line, not for text. The red needle is 3.2:1 on Rubber but only 2.0:1 on Tan, and off-white on Tan is 2.4:1; both rely on their 5–8pt thickness, and the value is always repeated in the big reading.

## 3. Typography & Hierarchy

| Role | Font | Size | Weight | Tracking | Use |
|---|---|---|---|---|---|
| Reading | SF Pro Expanded | 104pt | 800 | −4 | The live value, one line, may shrink to 60% |
| Setting | SF Pro Expanded | 84pt | 800 | −3 | The value being adjusted |
| Stat | SF Pro Expanded | 46pt | 800 | −1 | Paired results under a chart |
| Row value | SF Pro Expanded | 34pt | 800 | 0 | Per-item reading in a list |
| Unit | SF Pro Expanded | 24–26pt | 600 | 0 | Unit below or beside a big number |
| Dial number | SF Pro Expanded | 23pt | 800 | 0 | Printed on the object, rotated with it |
| Headline | SF Pro | 34pt | 700 | 0 | A finding, written as a sentence |
| Object title | SF Pro | 30pt | 700 | 0 | What the tool is working on |
| Target | SF Pro | 24pt | 700 | 0 | The value between the step buttons |
| Section | SF Pro | 22pt | 700 | 0 | Item names, section headings |
| Button | SF Pro | 20pt | 600 | 0 | Ink capsule |
| Status | SF Pro | 19pt | 500 | 0 | One live sentence under the reading |
| Dimension | SF Pro | 19pt | 700 | 0 | Measurements beside a cutaway |
| Body | SF Pro | 17pt | 400 / 600 | 0 | Rows and advice, line spacing 2 |
| Note | SF Pro | 16pt | 400 / 500 | 0 | Item status line, "of target" text |
| Caption | SF Pro | 15pt | 400 | 0 | Labels for numbers, range ends |
| Axis | SF Pro | 13pt | 400 | 0 | Chart axis labels in Slate |

Principles: the Expanded width is reserved for measured numbers and their units, so width itself signals "this is a reading". Names, sentences and buttons stay in the standard width. All changing digits are monospaced. Sentence case everywhere; status text is a full plain phrase such as time remaining, never a code or an all-caps tag.

## 4. Component & Surface Craft

- **Object dial**: a circle of 430pt radius centred horizontally, its top edge 16.5% of the content height below the safe area. From the outside in: a 24pt rubber band with slanted 2pt celeste notches every 1.5°; a 70pt tan band with a 2pt deep-tan edge; a 16pt off-white rim with a 1.5pt ink-25% edge; then open celeste. Draw only the upper arc and clip the rest.
- **Printed scale**: ticks rise from the inner edge of the tan band, 7pt long and 1.5pt wide, with every fifth 14pt long and 3pt wide. Numerals sit 35pt inside the band, rotated to follow the curve. The reference scale turns 2.5° per unit and draws only the ±40° around the pointer.
- **Fading struts**: 1.5pt ink lines, alternately leaning ±5°, run 84pt inward from the rim and fade from 55% to nothing, so they clear the reading below. Replace them with whatever inner structure your object has, but always fade it out.
- **Pointer**: a fixed 5pt red round-capped line at 12 o'clock, from 16pt outside the object to just above the scale's base.
- **Target mark and remaining arc**: a 7pt off-white round-capped notch at the goal, joined to the pointer by an 8pt off-white arc. The arc is what is left to do, and it shrinks to nothing on arrival.
- **Cutaway**: an off-white interior, a tan outline (7pt in lists, 20pt on detail), the part touching the ground overdrawn in rubber at 1.5 × that line, and the holding fixture in slate at 0.7 ×. Round joins; no shading.
- **Ground line**: a full-bleed ink bar, 3pt in lists and 4pt on detail, on which every cutaway rests.
- **Main button**: ink capsule, 66pt (62pt when pinned), 20pt semibold mint label with a leading filled glyph. The label names the next physical action and changes with state.
- **Step buttons**: 60pt circles in off-white 75% with 22pt semibold minus and plus, at the two margins, the target value centred between them.
- **Slider and toggle**: stock iOS controls tinted ink, with 15pt range ends below the slider.
- **Navigation**: the stock Liquid Glass tab bar and toolbar buttons, tinted ink; the tab bar hides on detail.

## 5. Layout, Spacing & Rhythm

- 24pt margins for all text and controls. Dials, ground lines and cutaway rows ignore the margin and run edge to edge.
- Live screen, top to bottom: object title with a 17pt context line and a small trailing status; the cropped dial; the centred reading, unit, and status sentence; the step row 26pt below; the capsule 16pt below that and 18pt above the tab bar. Text above the dial is left-aligned; everything below it is centred.
- Inventory screen: groups 30pt apart. Each is a name and note at the margin, a row of equal columns holding cutaways, the ground line, then value and caption centred under each cutaway (8pt below the line).
- History screen: headline sentence, 17pt context, chart 22pt below, two half-width stats, a paragraph of advice, then a log.
- Setting screen: the cutaway fills the top (176pt object width) with a dimension caption at each lower side, 14pt above the ground line; the 84pt value, a sentence of interpretation, slider, and 52pt rows follow.
- Pinned buttons sit on an opaque strip of the current background colour.
- There are no containers. Groups are separated by space, ground lines and 1pt ink rules at 12–16%.

## 6. Data, Media & Interactive States

- **Live motion**: the value ticks at 30 frames per second and the object rotates continuously under the pointer; notches, scale and struts all move together. When the goal is reached it simply stops, and the status sentence and button label change.
- **States**: running (stop glyph), paused (play glyph) and holding (release glyph) share one layout. Changing the target slides the notch and resizes the arc; it never recolours the screen.
- **Deforming cutaway**: map the shortfall to a 0–1 sag. At full sag the height drops 42%, the width grows 17% and the contact patch widens from 12% to 48% of the width. In lists the sag is exaggerated about 2×, so a small deficit is still visible. Draw items at one common real-world scale (the sample uses 1.75pt per millimetre) so that bigger things look bigger.
- **Low state**: only the numeral turns red. The cutaway already shows the problem.
- **Comparison chart**: straight segments with round caps and joins, 238pt high, with no area fill or point markers. The series under discussion is ink at 4pt, the other deep tan at 3pt. Horizontal grid only, ink 14%; axis text 13pt slate.
- **Legend as stat**: a 20 × 5pt capsule in the series colour and a 17pt semibold name, above the 46pt number and its caption. No separate legend.
- **Log rows**: 48pt, label left, monospaced value right in slate, 1pt rule below.
- **Imagery**: flat vector drawings of the actual object, made only from the material colours above. No photographs or decorative icons.

## 7. Do's & Don'ts

**Do**
- Choose a real part of your subject as the gauge and print the scale on it.
- Keep the pointer still and move the object.
- Let the object run off both sides of the screen; the crop gives it size.
- Use Expanded Heavy only for measurements.
- Stand every cutaway on the ground line, drawn to one shared scale.

**Don't**
- Don't use red for buttons, links or decoration.
- Don't add bevels, chrome, needle shadows or gradients to the object.
- Don't put the content in cards or on white panels.
- Don't use tan for text or controls; it is a material, not a UI accent.
- Don't show two giant dials on one screen.
- Don't swap the celeste field for white; on live screens the colour is the interface.
