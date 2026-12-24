# DMNC-1888, DMNC-1900: food on the chart

**Date:** 2026-12-21 to 2026-12-24
**Builds:** 165 to 172 on TestFlight

## What changed

- **Food hangs from the top of the chart** (Build 168). The shape shows the carbs still being absorbed, the mirror of the insulin curve at the bottom. Sleep and exercise have a strip below the chart.
- **Correct data first** (Build 167). Entries can be corrected for 48 hours and are then locked, but can still be deleted. Siri asks for the insulin type and a yes. Meals keep all their nutrients.
- **More from Apple Health** (Build 170). Imported meals bring their nutrients, and corrections and deletions in the other app are followed for 48 hours.
- **Logged entries flow in** (Build 171). Insulin rises as a wave from below, food drips in from the full width above.
- **Food has its own speed** (Build 172). Nearly pure sugar takes 1 hour, much fat and protein 5 hours, everything else 3.
- **Alarm limits** (Builds 166 and 167). They use plus and minus instead of sliders, and the alarm volume is silent until PLAY ALARM is tapped.
- **Also in Build 165:** bigger toasts, and a Libre 2 fix ported from GlucoseDirect.

## What we got wrong first

- **Sliders in a scrolling page.** A touch while scrolling could set an alarm limit. The first fix made sliders react to sideways drags only. The limits then moved to plus and minus.
- **The insulin curve.** Its height depended on the low alarm limit, so changing the limit changed the curve.
- **Heart rate in the strip.** It looked tidier below the chart, but it was more useful on the glucose scale (80 bpm at 80 mg/dL). It moved back one build later.
- **Dropped nutrients.** The staging plate had thrown away protein, fat, calories and fibre of new meals. That only came out when the food speeds needed them, so there is no such data from before Build 167.
- **Edits in Apple Health.** Health samples can't be edited: an app deletes one and saves another with a new ID. A missing sample is no proof of a deletion either. Each sample is now linked to its meal, and only a deletion that Health reports removes one.
- **A dose you couldn't see.** The insulin curve stopped at the last reading, so a new dose stayed invisible until the next one. It now runs 20 minutes on.
- **The animation gathered off screen.** The chart is wider than the screen, so the motion has to use the visible width.

## Tests

1,394 pass. The animations and the three speeds were also checked in the simulator with sample data, and the Health import with real Health samples there. A real food app on a phone is not tested yet.

## Still open

- DMNC-1903: compare the food speeds with real glucose curves, once a few weeks of meals have nutrients.
