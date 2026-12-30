# Changelog

All notable changes to DOSBTS since forking from [GlucoseDirect](https://github.com/creepymonster/GlucoseDirectApp) on 2026-02-28.

Format inspired by [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).
Versions below correspond to `CURRENT_PROJECT_VERSION` (TestFlight build numbers), since DOSBTS has not cut a semver release yet.

## [Unreleased]

## [Build 181] — 2026-12-30

### Added
- {test} **What else was going on.** The meal card lists the insulin, food and exercise from 2 hours before to 2 hours after the meal, with times and amounts. — DMNC-1919
- {test} **Big or small, for you.** The meal card says if a rise was small, usual or big, measured by your own meals of the last 30 days. It needs 10 meals with nothing else close by. Tap "How this is measured" for the details. — DMNC-1919

### Changed
- {test} **Late meal insulin counts.** A meal with meal insulin more than 30 minutes after it gives no result any more, because the rise shows the wait and not the food. The Ratio Lab, Meal Sweep and Food Impact leave those meals out too, also earlier ones, so their numbers can change. — DMNC-1919

## [Build 180] — 2026-12-30

### Added
- {test} **Meal card.** Tap a meal in the day's list or on the chart: your photo, the carbs of each food, the glucose curve, and what came of it two hours later, beside the last times you ate the same. When something else moved your glucose, it says "No result for this meal" and why. — DMNC-1919
- {test} **Food photos stay with the meal.** A small copy is kept only on this phone, not in its backup, and goes when you delete the meal. It works for photos taken from now on. — DMNC-1919

### Changed

- {test} **Colours change at your limits.** Green for your whole range, amber above your high limit, red below your low limit and above 250. Before, green faded away from 100 on, so 150 looked like a warning. The widgets and the Live Activity follow the same rule — DMNC-1919
- {test} **Trending low shows the way down.** The prompt says in how many minutes you may be low, and draws it. Before, it said LOW GLUCOSE DETECTED although you weren't low yet — DMNC-1919

## [Build 179] — 2026-12-30

### Added

- {test} **The + button.** Next to INSULIN and MEAL, on every tab: a meal straight from a photo, a blood glucose value, or a note — DMNC-1919
- {test} **Snooze before it rings.** Alarms → SNOOZE 30 MIN. A very low reading, a trending low and loss of signal still alarm — DMNC-1919
- {test} **AI insight on a tap.** Only today's insight is written by itself. For a past day, tap GET INSIGHT, so looking up an old day costs nothing — DMNC-1919

### Changed

- {test} **Four tabs.** Home, Insights, Alarms and Settings. The Log and the Digest are one page now: Insights → DAY, with the summary on top and everything you logged below. It shows the same day as the chart on Home — DMNC-1919
- {test} **All reports in one list.** Insights → REPORTS: time in range, statistics, nights, lows, food impact, food week, ratios, sensor readings and the clinic report. Home shows only the chart. The Chart Lab switch is gone, because nights are a normal report now — DMNC-1919
- {test} **Alarms have their own tab.** The limits for day and night, snooze and what wakes you are on one page. The rest is under "Limits and volume" and "More" — DMNC-1919
- {test} **Days left on the sensor.** Settings starts with one block per day of the sensor's life — DMNC-1919

### Fixed

- {test} **The arrow follows the direction.** It now shows the mean of the last readings, like the dashed line in the chart. Before, one uneven reading could turn it up while glucose was falling. Notifications, widgets, Siri and Nightscout show the same arrow — DMNC-1921
- {test} **No line where readings are missing.** The glucose curve stops when the sensor was silent for more than 35 minutes, instead of drawing a line across hours nobody measured. The same goes for the curve around a meal; the widget's line starts after the break — DMNC-1921

## [Build 178] — 2026-12-30

### Fixed

- {test} **Loss of signal rings on mute.** With "Ignore mute" on, an iPhone alarm now sounds 15 to 20 minutes after the last reading (later for sensors that read less often), even on silent or in a Focus. Before, only a silent notification came. iOS asks once if DOSBTS may set alarms — DMNC-1920, PR #166

## [Build 177] — 2026-12-30

### Added

- {test} **Blood glucose from Apple Health.** A value you type into Apple Health shows up in the chart, the Log and the big display like a finger-prick. If you log the same one in both apps, it is shown once. Alarms don't use these values. Readings from sensors and meters are left out. Open Settings → Integrations → Apple Health & Calendar once, with "Import from Apple Health" on: iOS asks there for access to blood glucose. — PR #165

## [Build 176] — 2026-12-30

### Added

- {test} **Your finger-prick in the big display.** Without a sensor, or once it stops sending, the top of the app shows the last blood glucose value you logged, with the time it was measured and how old it is. A sensor that is sending always comes first. Alarms still only use the sensor. — PR #164

### Fixed

- {test} **No more Health question on every entry.** Logging a meal, insulin or glucose no longer asks for access to Apple Health. Open Settings → Integrations → Apple Health & Calendar once: iOS asks there for anything not answered yet. Until then, those values are not written to Health. — PR #164

## [Build 175] — 2026-12-29

### Changed

- {test} **A big wheel for finger-pricks.** Set a blood glucose value on two large wheels, one for the last digit. Or tap the number to type it, or tap the mic and say it. Saying it only sets the value; you still log it with the button — PR #163

## [Build 174] — 2026-12-29

### Added

- {test} **Finger-prick readings are back.** Tap + in the Log tab to add a blood glucose value, for example while you have no sensor. Turn it off under Settings → Glucose & Display → Show blood glucose input. This also hides the readings in the Log, but does not delete them — PR #162

## [Build 173] — 2026-12-24

### Changed

- {test} **Only the new entry moves.** Food you log drips down at its own place, insulin rises from below at its own place, and a small sparkle shows where it landed. The wave and the film across the whole chart are gone, because they looked as if past values had changed. — DMNC-1900

## [Build 172] — 2026-12-24

### Changed

- {test} **Food has its own speed.** On the chart, food that is nearly all sugar, like juice, is now gone after about 1 hour. Food with much fat and protein, like pizza, lasts about 5 hours. Everything else keeps 3 hours, also when its nutrients are not known. Tap a meal to see why it differs. It stays an estimate. — DMNC-1888

## [Build 171] — 2026-12-24

### Added

- {test} **Insulin rises in a wave.** When you log a dose, a wave runs along the bottom of the chart to the dose and swells into the insulin curve. — DMNC-1900

### Changed

- {test} **Food drips in.** A meal you log now runs along the whole top of the chart and drips together where it belongs. Before, a block fell in. — DMNC-1900
- **The insulin curve reaches the edge.** It now runs 20 minutes on, like the food, so a dose you just logged shows at once and not only with the next reading. — DMNC-1900

## [Build 170] — 2026-12-24

### Added

- {test} **More nutrients from Apple Health.** A meal imported from another app now brings its protein, fat, calories, fibre and sugar along. Open the Apple Health settings once: iOS then asks for fibre and sugar. — DMNC-1888

### Changed

- {test} **Corrections in Health are followed.** If you correct or delete a meal in the other app, it changes here too, for 48 hours. A time or amount you corrected here stays, unless you change that same value in the other app. — DMNC-1888
- **Meals of the last 48 hours are imported.** Before, it was only the last 24 hours. — DMNC-1888

## [Build 169] — 2026-12-22

### Changed

- **Heart rate is back in the chart.** It uses the scale on the right again, so 80 bpm sits at the height of 80 mg/dL. Sleep and exercise stay under the chart. — DMNC-1888

## [Build 168] — 2026-12-22

### Added

- {test} **Food hangs from the top of the chart.** The shape shows how much of your logged carbs is still being absorbed, and shrinks as time passes, a mirror of the insulin curve. It is an estimate: 3 hours for every meal. Touch the curve to see what was left at that moment. — DMNC-1888
- {test} **A meal drops into the chart.** When you log one, a block falls in from the top and settles into its shape. Not with Reduce Motion. — DMNC-1888
- {test} **Sleep is under the chart.** A line with Zs shows when you slept, read from Apple Health when its import is on. No line means no data, not that you were awake. If it never appears, switch the import off and on once. — DMNC-1888

### Changed

- {test} **Carb amounts sit on top of the chart.** The bars under the chart are gone. Tap an amount to open the meal, as before. — DMNC-1888
- {test} **Exercise and heart rate moved down.** Both are in the strip under the chart with your sleep, so they no longer cross the glucose curve. The strip only takes space when there is something to show. — DMNC-1888

## [Build 167] — 2026-12-22

### Added

- {test} **Log a late dose with Siri.** Say "Log a late dose in DOSBTS" and Siri asks how much, which type and when you took it, up to 48 hours back. — DMNC-1888
- {test} **Sugar is recorded.** Scanned products and AI estimates now bring their sugar, favourites have a field for it, and it goes to Apple Health. Health asks for permission once. — DMNC-1888

### Changed

- {test} **Siri asks before it logs insulin.** It asks for the type if you don't say it, where it used to save a snack bolus, then reads the dose back and waits for your yes. — DMNC-1888
- {test} **Entries lock after 48 hours.** A meal or dose can be corrected for 48 hours, counted from its own time, and only to a time within the last 48 hours. After that you can still delete it. — DMNC-1888
- {test} **Alarm limits use plus and minus.** The bars are gone from the day and night limits. Each tap moves a limit by 5 mg/dL, holding the button repeats, and one limit no longer shifts the other's control.

### Fixed

- {test} **Meals keep all their nutrients.** Protein, fat, calories and fibre of a scanned or AI-estimated meal were dropped when you logged it. They are now saved, fit the portion you set, and go to Apple Health. — DMNC-1888
- {test} **Alarm volume is silent until you ask.** Changing the volume no longer sounds the alarm. PLAY ALARM plays it, STOP ends it, and leaving the screen stops it too.

## [Build 166] — 2026-12-22

### Fixed

- {test} **Scrolling can't change alarm limits.** A touch on a slider in Settings used to move it at once, so scrolling past could set a night low limit of 180. Sliders now move only when you drag sideways, starting from their current value. Please check your day and night limits once.
- {test} **Steady insulin curve height.** The insulin on board curve in the chart no longer grows with the low alarm limit.

## [Build 165] — 2026-12-21

### Changed

- {test} **Bigger confirmation toasts.** The pop-up after you log or delete something now has a large check or trash icon, bigger text that can wrap to two lines, a bolder UNDO button and a brighter border, so it is easier to read at a glance.

### Fixed

- {test} **More Libre 2 sensors connect.** The app now also recognises Libre 2 sensors that announce themselves with the newer Bluetooth ID ending, so they no longer fail to connect. Ported from upstream GlucoseDirect.

## [Build 164] — 2026-12-21

### Changed

- {test} **Settings say what they do.** Alarm options, insulin type, treatment recheck, retrieval interval and the display options each have one line under the name explaining what they do. — DMNC-1855, PR #161
- {test} **Empty pages offer the next step.** A day without data in the Digest has LOG A MEAL or BACK TO TODAY, and Food Impact has LOG A MEAL. — DMNC-1855, PR #161
- {test} **A quieter AI note.** Under a food estimate, one short line now says AI estimates can be wrong, instead of a box of its own. — DMNC-1855, PR #161

## [Build 163] — 2026-12-21

### Changed
- {test} **An insulin pen, drawn in the app.** Bolus and correction show a filled pen, basal an outlined one: in the lane, the Log, the entry sheets and the INSULIN button. It stays sharp at any size. Meals use our own apple everywhere, and the Siri meal shortcut a knife and fork instead of Apple's logo — DMNC-1855, PR #160
- {test} **A little motion.** A new reading rolls the glucose digits, report types slide in, and a newly logged entry slides into the Log. All of it is off with Reduce Motion — DMNC-1855, PR #159
- {test} **Text follows your phone's text size.** Words, captions and buttons grow with Settings → Display → Text Size, up to the first larger accessibility size. The glucose number, chart and stat figures keep their size so the layout holds — DMNC-1855, PR #158
- {test} **Choices and steppers look DOS too.** Settings menus (unit, sounds, insulin type) show their value in our type, and the − + steppers for basal duration and snooze are square boxes — DMNC-1855, PR #157

## [Build 162] — 2026-12-21

### Changed
- {test} **Switches, sliders and times look DOS.** Square amber switches, alarm volume as a bar of blocks, and times in a box that opens a wheel in place. No more white knobs or grey chips — DMNC-1855, PR #156
- {test} **Waiting reads LOADING_.** One blinking DOS cursor wherever the app is still reading, instead of dots in some places and LOADING... in others — DMNC-1855, PR #155
- {test} **Empty pages show what would be there.** An icon, a short title and one line on what fills them — DMNC-1855, PR #155
- **Integrations is black.** Its pages had grey panels; now they match the rest of Settings — DMNC-1855, PR #155

## [Build 161] — 2026-12-21

### Changed
- {test} **Every sheet closes and saves the same way.** CANCEL at the top left, and one wide button at the bottom that says what it saves, such as LOG 100 MG/DL or ADD NOTE. While it can't save yet, it says what is missing — DMNC-1855, PR #154
- {test} **The empty insulin amount reads 0 U.** It no longer shows a bar, and the hint under it is easier to read — DMNC-1855, PR #154
- {test} **The Log list starts higher.** The filters are text now, not boxes, and the header icons lost their grey circles — DMNC-1855, PR #154

## [Build 160] — 2026-12-20

### Changed
- **No info icons on the statistics cards.** Tapping a card still explains it — DMNC-1855, PR #153

## [Build 159] — 2026-12-20

### Changed
- {test} **Settings fits the screen.** The six categories share the height there is, on any iPhone, with bigger icons and titles. Only where that is too little does the list scroll — DMNC-1855, PR #152

## [Build 158] — 2026-12-20

### Changed
- {test} **The glucose value glides between tabs.** Leave the Overview and it shrinks into the top left corner; come back and it grows again. On the other tabs it is larger now and no longer centred. With Reduce Motion on it doesn't move — DMNC-1855, PR #151

## [Build 157] — 2026-12-20

### Added
- {test} **Tap a card to see what it means.** GMI, TIR, SD and CV now explain themselves under STATISTICS on the Overview and in Log → Reports → Statistics. This replaces the double-tap there — DMNC-1855, PR #150

## [Build 156] — 2026-12-20

### Changed
- {test} **Insulin is back above the chart.** Each dose is a box with its units: bolus green, basal blue. All boxes have the same height and stand on one line, with a tick at the time of the injection. Tap one to see, change or delete it — DMNC-1855, PR #149
- **Bars are only for meals again.** The curve inside the chart still shows how much insulin is left in your body — DMNC-1855, PR #149

### Added
- **Insulin above or below the chart.** The setting is back: Settings → Glucose & Display → Insulin markers — DMNC-1855, PR #149

## [Build 155] — 2026-12-20

### Changed
- {test} **Insulin is back, next to the meals.** Carbs, bolus and basal now share one box under the chart, each with its own colour and row — DMNC-1855, PR #148
- {test} **Amounts only under the chart.** All in one text size. Tap a bar to see what it was, change it or delete it — DMNC-1855, PR #148

### Removed
- **Basal block inside the chart.** Basal now has its own bar under it. The star for scored meals is gone too: the meal's impact is in its sheet — DMNC-1855, PR #148

## [Build 154] — 2026-12-20

### Changed
- {test} **Touching the curve shows your last bolus.** Next to the last meal, with its time and units — DMNC-1855, PR #147

### Removed
- {test} **No more insulin bars.** The insulin on board curve already shows insulin, so the chart uses the space instead. The separate exercise bars and the setting for their position are gone too. Change or delete a dose in the Log — DMNC-1855, PR #147

## [Build 153] — 2026-12-20

### Changed
- {test} **One colour for each kind of entry.** Meals are amber, bolus and correction green, basal blue and exercise cyan. The Log, the Digest and the entry sheets now match the chart, where meals and bolus used to have each other's colours — DMNC-1855, PR #146
- **Titles in What's New.** Each entry starts with a short title, so you can see at a glance what changed — DMNC-1849, PR #146

## [Build 152] — 2026-12-20

### Changed
- {test} Chart: insulin and exercise are drawn like meals, as bars on one line with the label under them. Insulin has the colours of the insulin on board curve — DMNC-1855, PR #145

### Fixed
- Chart: an amount and its unit, such as "5U", no longer break onto two lines — DMNC-1855, PR #145
- Chart: the top number of the scale is no longer cut off — DMNC-1855, PR #145

## [Build 151] — 2026-12-20

### Added
- {test} Touch the curve: while you drag, the chart also shows the last meal before that moment and the insulin on board then — DMNC-1851, PR #144
- {test} Log Meal: "Often around 08:00" lists up to three foods you often log around this time of day, worked out on your phone — DMNC-1851, PR #144
- {test} Meal sheet: tap one meal on the chart to see its glucose curve, with the value before, the highest in two hours and the change — DMNC-1851, PR #144
- Log Meal: a line says what tapping and holding a food does — DMNC-1851, PR #144

### Changed
- {test} Log: one list per day, newest first, so a meal and its insulin stand together. It shows the day's totals, and buttons show only meals, insulin or notes. Statistics and single sensor readings moved to Reports at the end of the list — DMNC-1851, PR #144
- {test} Insulin: the units are the biggest thing on the screen, and one wide button at the bottom says what gets logged, such as "LOG 5U MEAL · 14:05" — DMNC-1851, PR #144
- Insulin: "Already on board" now shows for every kind of insulin, not only for corrections — DMNC-1851, PR #144
- {test} Digest: opens with a sentence the app writes itself, without AI, and a time in range bar. Lows and highs are counted as episodes, not as single readings — DMNC-1851, PR #144
- {test} Overview: the chart's scale goes up to 230 on calm days and to 300 or more when you go higher. The day arrows moved next to 3h, 6h, 12h and 24h — DMNC-1851, PR #144
- Tabs are called Glucose, Log, Digest and Settings, with Settings last — DMNC-1851, PR #144

### Fixed
- Log and Log Meal no longer have grey bands between their sections — DMNC-1851, PR #144
- Insulin: an amount such as 0.25 U is shown in full, not rounded to one decimal — DMNC-1851, PR #144

## [Build 150] — 2026-12-19

### Added

- {test} Siri can do more. Ask "What's my glucose in DOSBTS?" or "How much insulin is active in DOSBTS?" without opening the app. — DMNC-1805, PR #142
- {test} Siri logs a meal and its insulin together, and your favourites and most logged foods by name: "Log porridge in DOSBTS". — DMNC-1805, PR #142
- {test} Siri opens the camera, the barcode scanner or an estimate: "Take a photo of my meal in DOSBTS", "Scan food in DOSBTS", "Estimate a meal in DOSBTS". — DMNC-1805, PR #142

### Fixed

- {test} Dictation keeps what you said before a pause. — PR #142
- {test} An alarm that starts while you dictate is no longer cut off when you stop. — PR #142
- A failed Bubble read no longer deletes your calibrations. They are only removed when the sensor is a different one. — PR #142

## [Build 149] — 2026-12-19

### Changed

- The split IOB setting now says what it splits: bolus vs basal. — PR #141

### Fixed

- {test} Ratio Lab no longer counts the last part of a meal logged in several entries as a meal of its own. That could suggest far too much insulin per gram. Other food or a correction up to 2 hours before a meal now rules it out, and a correction only counts once its 4 hours are over. If you saved a reference ratio there, check it again. Food Impact and Meal Sweep use the same rule; averages already stored in Food Impact stay as they were. — PR #141
- {test} Vibrations and system sounds are no longer held back while you dictate, so an alarm can still vibrate. — PR #141
- Cancelling a barcode scan for one item no longer changes your plate later. — PR #141
- {test} Scanning a barcode without camera access now explains why there is no picture and opens the iPhone's Settings. It was just black. — PR #141
- The Clinic Report prints the unit next to glucose values, counts the same whole days everywhere, and no longer shows 0% in range when there are no readings. — PR #141
- Time in range no longer shows 100% when there are no readings to count. — PR #141
- {test} Older readings filled in by a sensor scan or Bubble are now placed at the time they were measured. They were 3 to 17 minutes too late. — PR #141
- {test} Tight control streaks that happen while the phone is locked are now counted. — PR #141
- Bubble reads the new sensor correctly after you change to another sensor type. — PR #141
- The Tidepool and Glooko exports run to midnight in your time zone, and their times no longer depend on the iPhone's 12-hour setting. — PR #141
- Carbs are rounded instead of cut off: 24.8 g shows as 25g. — PR #141

## [Build 148] — 2026-12-19

### Added

- {test} If a low alert opens while you're entering insulin, a meal, blood glucose or a note, or changing an entry, what you typed now comes back after the alert. Nothing is logged until you save it. A photo that is still being analysed is not kept, and neither is anything if the app closes. — PR #140
- Entries marked TEST in What's New are the ones to try out on your phone. — DMNC-1804, PR #140

## [Build 147] — 2026-12-19

### Added

- {test} A low now opens the treatment prompt by itself, together with the alarm. If the app is in the background, the prompt is there when you open it, unless the low is over. It comes once per low, never while a treatment countdown is running, and not on top of the hypo food list. — PR #139
- {test} Meals and insulin logged with Siri now also go to Apple Health, and the insulin to Nightscout, if you have those switched on. — PR #139

### Changed

- {test} A very low reading (more than 15 mg/dL below your low threshold) now breaks through a snooze and alarms every 5 minutes. After you snooze, it stays quiet for up to 5 minutes. Your snooze still holds for milder lows. The Bellman alarm does the same. — PR #139

### Fixed

- {test} The TREAT NOW, EAT NOW and More... buttons on low notifications now work. They opened the app but did nothing else. Tapping the daily Digest reminder now opens the Digest. — PR #139

## [Build 146] — 2026-12-19

### Fixed

- {test} iOS can now start DOSBTS again by itself for the next sensor reading after it closed the app to free memory or the app crashed. Before, readings and glucose alarms stopped until you opened the app. Closing the app yourself in the app switcher still stops them. — PR #138
- {test} The loss of signal alarm is now set again with every reading, so it also sounds when the app was closed or the readings stop without a disconnect. With a 15-minute transmitter it waits 35 minutes. A connected sensor that has expired or is warming up doesn't set it off. — PR #138

## [Build 145] — 2026-12-19

### Changed

- The "Trending Low" notification opens Overview when you tap it. It no longer snoozes your alarms. — PR #137
- The small round Lock Screen widget shows OLD instead of a trend arrow once its reading is 5 minutes old, and the other widgets that kept an old number bright now dim it. — PR #137
- Today's Digest counts the day again each time you open it. Its AI insight is written again after 4 hours instead of after every app start. — PR #137
- The daily Digest reminder no longer says it shows yesterday. — PR #137

### Fixed

- {test} The early low warning now works while the phone is locked or you're looking at a past day. It judged the trend from the readings on screen, which stop updating then. — PR #137
- A break in the readings no longer feeds an old trend into the early low warning. — PR #137
- {test} Cancelling a sensor scan, or a failed last step of Libre 2 pairing, no longer leaves the app on "PAIRING…" until you restart it. — PR #137
- A new calibration and a snooze use your latest reading, not the last one on the chart of a past day. A calibration no longer uses a reading you deleted. — PR #137
- STILL LOW shows your latest reading and closes once you're back in range. The treatment countdown updates its insulin on board and no longer sticks at 0:00 when the sensor goes quiet. — PR #137
- The missed-bolus reminder sees insulin logged with Siri, and insulin logged while you're looking at a past day. — PR #137
- A low number on Overview pulses again. It had turned permanently dim, which made it harder to read. — PR #137
- "MIN AGO" appears on Overview when readings stop while the screen stays open. — PR #137

- Numbers count as soon as you type them. Tapping Add, Save or Log Meal straight after typing could use the old carbs. — PR #137
- Repeating an AI meal keeps all of its carbs. If you had corrected only some items, the rest were left out. — PR #137
- An AI answer you cancelled no longer turns up on your next meal. — PR #137
- Serving sizes like "37,5 g" and "1 glass (250 ml)" are read correctly. They could multiply the carbs when you changed the amount. — PR #137
- A custom portion accepts a decimal comma. — PR #137
- A clarified AI estimate always replaces the old one, even when its name stays the same. — PR #137
- Meals without logged carbs stay that way when you repeat them, and show ?g instead of 0g in the marker details. — PR #137
- You can change only the end time of a basal dose, and moving its start keeps its length. — PR #137
- Moving a meal to another time scores its glucose rise again. — PR #137

- A past day in the Digest covers the whole day. If you had opened it only in the morning, it stopped there. Meals and insulin you add later count too. — PR #137
- The Digest moves on to the new day after midnight, its > button works again, and one day's insight or numbers no longer appear under another. — PR #137
- A past day without readings keeps the chart's day buttons, so you can get back. — PR #137
- LAB: NIGHT reloads when you come back to the app. — PR #137
- The sensor uptime is right when you choose ALL, and statistics count whole days in your time zone. — PR #137
- The heart rate shows up wherever you drag along the chart, also on another day. It only appeared near the full hour. — PR #137

- Workouts from Apple Health are no longer added again at every app start, and a meal or workout you deleted no longer comes back. Copies already in your log stay until you delete them. — PR #137
- Source Apps lists apps that only write workouts. — PR #137
- Undoing the deletion of a glucose value also restores it in Nightscout. — PR #137
- The widget's glucose line keeps moving while the phone is locked, and the widget switches units straight away. — PR #137
- The app no longer starts two Live Activities at once. — PR #137
- AI settings tell you when a key is rejected or can't be checked. — PR #137
- VoiceOver names the chart's day buttons and can go back to today. — PR #137

## [Build 144] — 2026-12-19

### Changed

- New app icon: the eiDotter yolk with a sensor's small hole in it, including the dark and tinted home-screen versions. — PR #136

## [Build 143] — 2026-12-18

### Added

- **Usual range band** behind the main chart: where your glucose usually sits at that time of day, from your last 30 days. Off by default, in Settings → Glucose & Display. — PR #135
- {test} **Food day in the Digest.** Every meal with its carbs in 5 g blocks, how far glucose rose within 2 hours, and the day's carbs next to your usual. Sensor gaps show NO READINGS, and meals within 2 hours of each other are marked with *. — PR #135
- {test} **Week grid in the Digest** of when and how much you eat. Tap a square for its meals. A ? means some carbs weren't logged. — PR #135
- {test} **Hypo Recap** in the Log: how many lows you treated in the last 30 or 90 days, how long recovery took, how often you treated again, and what you used. — PR #135
- {test} **Carb bars under the glucose curve.** Every meal is now a bar on the same time axis as your glucose: the taller the bar, the more carbs, with the amount and the meal's name below it. Tap a bar for the meal. Meals logged close together share one label until you zoom in. — DMNC-1783, PR #135
- Type a food and its carbs, like "popcorn 40", to log it with one tap. — DMNC-1784, PR #135

### Changed

- The Chart Lab keeps only the NIGHT tab. The meal sweep moved to Food Impact, the patterns became the usual range band, and the carb bars replace the MEALS tab. — PR #135
- {test} Smaller app: seven alarm sounds take up less space, with the same length and loudness. — PR #135
- {test} The recheck countdown after a low now starts when you ate, not when you logged it. If that was longer ago than your recheck time, the app rechecks once you close the food list, or reminds you after a minute, and does not mute the low alarm. If you eat again during the countdown, it counts from the food you ate last. — PR #135
- The icons above the chart now show insulin and exercise only. Meals moved to the bars. — DMNC-1783, PR #135
- **Tidier top of the Overview.** Everything lines up on the same two edges: glucose, warnings and sensor status on the left, insulin on board and buttons on the right. The unit sits next to the reading instead of floating above the chart, and the snooze line has clear +30 MIN and END buttons. — PR #135
- {test} **One food input.** Log Meal has a single field at the top with MIC, SCAN and PHOTO inside it. Below it come favourites, food you've eaten before, adding it yourself, and the paid AI estimate last. The plate's REPLACE uses the same field. — DMNC-1784, PR #135

### Fixed

- {test} Insulin on board now appears in the widgets and the Live Activity, counts down between readings, and follows every dose you log, edit or give to Siri. It was never filled in before. It stays hidden if it can't be known or you never logged insulin. — PR #135
- Live Activity and Dynamic Island: a reading older than 5 minutes is dimmed and shows its age, instead of looking current. — PR #135
- {test} Meals imported from Apple Health are no longer written back to it, so their carbs don't count twice there. Changes you make to an imported meal stay in DOSBTS. Copies already in Apple Health are not removed. — PR #135
- Imported meals no longer appear twice after you edit them or restart the app, or when two apps report the same meal. — PR #135
- {test} Nightscout: correcting an insulin dose now updates it there. Deleting an older dose removes it there too, and undoing the delete puts it back. Without a connection at that moment, the change is not sent later. — PR #135
- The shareable log no longer contains your meals, insulin doses or error replies from Nightscout. — PR #135
- The STILL LOW screen closes once your glucose is back above your low limit. — PR #135
- The recheck reminder moves forward when you choose a shorter recheck time during a countdown. — PR #135
- VoiceOver on LAB: NIGHT no longer says there are no readings. — PR #135
- Insulin on board on the chart is now complete for today and for past days, including insulin given before the chart starts. Before, it was missing or too low. The current IOB figure was not affected. — PR #135
- Today's insulin curve now keeps growing as new readings arrive. — PR #135
- The FAQ links in Settings now open the DOSBTS FAQ, which is rewritten for the current screens. — PR #135
- The CARBS and INSULIN cards and the timeline in the Digest now update after you log something. — PR #135
- Editing only the name or time of a meal without carbs no longer saves it as 0 g, and changing the time of a meal without a name no longer deletes it. — PR #135
- Number cards in the Digest and statistics line up. — PR #135
- The AI insight in the Digest now uses your glucose unit. With mmol/L selected it was written in mg/dL. Older insights change when you tap REFRESH. — PR #135
- Low treatments logged from a notification are now always kept for the Hypo Recap. — PR #135
- A delayed glucose reading from before the countdown ended no longer decides the recheck. — PR #135
- The early warning for a coming low works again after a recovery while the phone is locked. Before, it stayed off until you opened the Overview. — PR #135
- The label above the chart now follows the 3h, 6h, 12h and 24h buttons. It always said 24 hours. — PR #135

## [Build 142] — 2026-12-18

### Added
- Digest: tap the date to jump back to today, as in the Log — PR #133

### Changed
- Readings older than two hours now say how many hours or days old they are, instead of a long count of minutes — PR #133

### Fixed
- Low-glucose prompt: the time you pick under "When did you take this?" is now kept when you tap Confirm, shown as "Taken at", and used as the time of the logged food, also when you go on to CHOOSE FOOD. It was dropped and the food was logged as eaten just now — PR #133
- Missed-bolus reminder: holding a favourite again to log several servings now counts the full carbs. A 3g biscuit logged as 15× was still treated as 3g, so no reminder came. Undoing the count, or correcting a meal down to a small snack, cancels the reminder — DMNC-1566, PR #133
- VoiceOver now names the alarm limit buttons and sliders, the day arrows in the Digest and the Log, and the button that ends a treatment countdown — PR #133
- Declining Apple Health access no longer reports that calendar access was declined — PR #133
- With mmol/L selected, the low-glucose prompt, the recheck screen, the "stabilised" banner, the Digest average and the average, SD and target range in both statistics views now show converted values. They printed the mg/dL number with a mmol/L label, so a low of 3.4 read as "62 mmol/L". Food averages in Food Impact and in the entry details are converted too — PR #133
- Hypo treatment picker: UNDO now removes the food you just logged and stops the countdown it started, so a mis-tap no longer leaves the carbs in your log or the low alarm muted for 15 minutes. If an earlier treatment was still counting down, that countdown carries on unchanged — DMNC-1565, PR #133
- Apple Health export: deleting a meal now removes its nutrition from Apple Health, and correcting an insulin dose updates it there. Both used to leave the old numbers behind. Undoing a deleted dose or glucose reading puts it back in Apple Health too — DMNC-1566, PR #133
- Correcting an insulin dose, or undoing a deleted one, now updates your insulin on board straight away. Before, changing a mistyped 10U to 1U could leave the old IOB on the Overview, in the stacking warning and on the treatment banner until a later refresh. Edited meals and doses also refresh on the chart markers and in the Log — PR #133

## [Build 141] — 2026-11-27

### Changed
- No more greys: panels are now a dark amber-black instead of warm grey, their borders and the bottom bar's divider are dim amber, disabled buttons and chart axis ticks are dim amber, and small chart unit labels are easier to read — DMNC-1663, PR #132

## [Build 140] — 2026-11-27

### Changed
- A reading 5–14 minutes old now shows its "X MIN AGO" warning in yellow instead of amber, on the Overview, the glucose strip and the home-screen widget, so it no longer looks like ordinary text (15+ minutes stays red) — DMNC-1662, PR #131
- The CRT monitor effect (Settings → Glucose & Display, now called "CRT monitor effect") has smoother scanlines, a faint edge vignette, and a tighter, calmer glow on the big glucose number. It switches itself off when Increase Contrast is on — DMNC-1664, PR #130
- Dim text throughout the app — section headers, labels, units, captions and Live Activity times — is a little brighter so it is easier to read, using the readable dim amber from the eiDotter DOS-86 theme — DMNC-1662, PR #129

### Fixed
- The chart's drag tooltip is now solid instead of see-through, so its time and value text is easy to read on every chip — the raw-reading and blood-glucose chips were too faint — DMNC-1662, PR #131

## [Build 139] — 2026-10-12

### Added
- AI staging plate: open a food item and tap the magnifier to replace it from your own history — type or say a food ("popcorn") and pick from your favourites, foods you have corrected before, and past single-food meals, shown with their carbs. The item is rewritten in place. With AI analysis set up, an ASK AI row estimates just that one item without touching the rest of the plate. This also covers photo results, which still have no CLARIFY field — DMNC-1561, PR #127
- AI staging plate: SCAN ITEM beside Add Item scans a barcode and adds the product as a new item, instead of only replacing an existing one — DMNC-1561, PR #127
- Hold a favourite or a recent meal a second time within 15 seconds to set a count: a stepper appears (each further hold adds one), and ADD turns the meal you just logged into a single "N× name" entry with its carbs and other values multiplied. UNDO restores the single entry — DMNC-1562, PR #125
- In the hypo-treatment picker, any favourite, recent or searched food can now be logged as the treatment with one tap, not only foods flagged as hypo treatments; the treatment prompt's second button is now CHOOSE FOOD… — DMNC-1564, PR #128

### Fixed
- AI staging plate: corrections you make are now remembered against the right food. Deleting an item from the middle of the list used to shift every later edit onto the wrong food, teaching the AI wrong names and carbs — DMNC-1561, PR #127
- The "LOW GLUCOSE DETECTED" treatment prompt no longer pops up after your glucose has already recovered — including when you come back to the app hours later with the prompt still open. A notification's More... button no longer opens the prompt for an alarm that is over, and TREAT NOW / EAT NOW only open Overview, without logging anything, when there is no recent reading (none, or 15+ minutes old); with a recent reading they still log your treatment even if glucose has already come back up. An open prompt closes itself once a new reading shows glucose back in range, and the "Trending Low" notification is cleared once the episode resolves or a treatment is logged — DMNC-1560, PR #126

## [Build 138] — 2026-09-28

### Changed
- Refreshed app icon: a smaller sensor disc with a Libre-style oval cutout and filament hole, plus dark and tinted home-screen variants — PR #123

## [Build 137] — 2026-09-13

### Added
- Settings → Glucose & Display → "Chart Lab" toggle (off by default): four experimental LAB tabs beside GLUCOSE on a natively scrolling chart you can scrub, measure between two points, and scroll back through without new readings pulling the view away. MEALS: carb-sized dots, two-hour response ribbons, prompts for unexplained rises, cited facts and a hypo Black Box card. NIGHT: 20:00 to 10:00 with sleep from Apple Health, the insulin tail across midnight and a coverage strip. SWEEP: every meal of the period aligned at t=0, with twins and laps. PATTERNS: your own 30-day band under today with a same-hour drill. Nothing in the lab is dosing advice — DMNC-1500

## [Build 136] — 2026-09-02

### Fixed
- Log Meal sheet: tapping a QUICK item no longer scrolls the list down to the newly logged entry, so the chips stay under your thumb and you can log several items in a row without scrolling back up

## [Build 135] — 2026-08-09

### Added
- Voice input: tap SPEAK in the Log Meal sheet and say what you ate — "200 ml oat milk and a banana" — and watch the words appear as you talk, so you can catch a misheard food name while you are still talking. Recognition is biased toward the foods you have actually logged, so your own food names, German ones included, come back spelled right. Speaking never sends anything on its own: the words land in the search field and you still tap ASK AI, so a bad transcription costs a keystroke instead of an AI call. The same mic sits on the AI staging plate's CLARIFY field and on journal notes. Transcription happens entirely on your device and works in airplane mode; speech is never recorded or uploaded — DMNC-1486, PR #115

## [Build 134] — 2026-08-09

### Added
- Journal notes: log free text with an optional SICK / STRESSED / SLUGGISH / OTHER tag, from the Log tab or the Daily Digest screen. Notes appear in the Log tab's NOTES section (swipe to delete) and on the Digest timeline, and — with AI Daily Insights consent on — are sent as context so the insight can explain a day in your own words — DMNC-1485, PR #114

### Changed
- Food search in the Log Meal sheet now searches your whole meal history, not just the recents already on screen — type 3+ characters and foods logged months ago come back, ready to tap (stage) or hold (log). The RECENT list itself also grows from 20 to 50 foods — DMNC-1484, PR #113
- AI Daily Insights consent copy now states that the text of your journal notes is sent along with glucose, meals, insulin, and exercise — DMNC-1485, PR #114
- AI Daily Insights consent has to be granted once more, because journal-note text is more personal than the data the old consent described. The toggle is in Settings → Integrations → AI, and nothing is sent until you turn it back on — DMNC-1485, PR #114

### Fixed
- Sensor status line: the DISCONNECT/CONNECT/SET UP button no longer overlaps the connection status text, including on longer labels like a fresh sensor's multi-day remaining time — DMNC-1481, PR #112
- Daily Digest timeline entries (meals, insulin, exercise) now show the same colours as the Overview chart instead of a different, mismatched set — DMNC-1481, PR #112

## [Build 133] — 2026-07-19

### Fixed
- Log tab category labels no longer collapse into vertical/cut-off letters ("CG") when the header row runs out of width — the label always keeps its full width; the date pager scales down slightly instead of wrapping — DMNC-1437, PR #111

## [Build 132] — 2026-07-18

### Added
- Add Insulin sheet can stage multiple entries (e.g. correction + snack bolus) and log them with one CONFIRM; the IOB stacking warning accounts for staged entries — DMNC-1413, PR #108

### Changed
- Log tab categories now use a single taller header row with the entry count inline and one chevron — the duplicate collapsed-state summary line is gone — DMNC-1416, PR #109
- Chart marker detail sheet: every entry shows its logged time, swipe-left deletes a single entry, tap edits a single entry — the group-level edit with its "Delete Both" is gone — DMNC-1414, PR #107

### Fixed
- Chart event markers now split into individual chips as you zoom in and merge only when they'd visually collide — zoomed-in views no longer collapse the whole day into one summed chip — DMNC-1415, PR #110

## [Build 131] — 2026-07-14

### Changed
- Chart event markers that group multiple entries now show the clean accumulated total (e.g. `60g`, `8U`) instead of a `×N` count — carbs summed for meals, insulin summed per type (bolus / correction / basal kept separate)

## [Build 130] — 2026-07-14

### Added
- Add Insulin sheet shows your saved Ratio Lab reference (`REF RATIO 1:X — SET IN RATIO LAB`) as a passive info line for meal/snack boluses — DMNC-1302
- Ratio Lab now shows a YOUR CORRECTIONS card estimating your correction factor (ISF) from your own clean correction boluses — with a CORRECTIONS evidence table whose dimmed rows teach what a clean correction is (no food, exercise, or stacked insulin nearby). Reference only — no dose advice. — DMNC-1303
- Clinic Report (Settings → Glucose & Display → Clinic Report): generate a clinician-ready PDF or CSV summary over 14 / 30 / 90 days — core stats (avg, SD, CV, GMI), consensus time-in-range (70–180 mg/dL), a 24-hour daily glucose pattern, and event counts (meals, boluses by type, basal, hypo episodes) — shared via the system share sheet. Pseudonymous and reference-only. — DMNC-1304

### Changed
- Settings, statistics, and entry-sheet section headers now use the canonical DOS header style — DMNC-1406

## [Build 129] — 2026-07-04

### Changed
- Statistics card tight-control subtitle now states the band (80–120 mg/dL / 4.4–6.7 mmol/L); settings celebrations toggle footer clarifies what earns a streak — DMNC-1317, PR #97
- Ratio Lab evidence table now surfaces confounded meals (correction bolus nearby / overlapping exercise / stacked meal) as dimmed "CONFOUNDED" teaching rows, explaining why they didn't qualify — DMNC-1307, PR #96

## [Build 128] — 2026-07-04

### Changed
- Insulin entry sheet matches the standard entry chrome (system nav bar with Cancel / title / Add) — DMNC-1312, PR #95
- Decorative "> " prefixes removed from meal section labels (QUICK, RECENT, OTHER) and recent meal rows — DMNC-1312, PR #95

## [Build 127] — 2026-07-04

### Added
- All four log paths (meal favorites/recents, manual meal, insulin, blood glucose) now show a confirmation toast with UNDO and fire a success haptic — DMNC-1294, PR #93

### Changed
- Swipe-delete in the Log tab (blood glucose, insulin, CGM readings) now shows an undo-capable toast matching the log-feedback pattern — DMNC-1295
- Tapping an insulin row in the Log tab opens the combined entry editor — DMNC-1295
- Insulin, blood glucose, and calibration entry sheets now block swipe-dismiss to prevent accidental data loss — DMNC-1295

## [Build 126] — 2026-07-04

### Added
- Ratio Lab (Settings → Insulin → Ratios): estimates your insulin-to-carb ratio and correction factor from your own logged meals and insulin, teaches the "clean experiment" method with a guidance checklist, and shows an evidence table where excluded meals explain why. Reference only — no dosing advice. — DMNC-1299, PR #92

## [Build 125] — 2026-07-04

### Added
- Food Impact screen in the Log tab ranks all scored foods by average post-meal glucose delta (color-coded green/amber/red), with low-confidence dimming for n<3 observations and an empty state for fresh installs — DMNC-1301, PR #90
- Missed-bolus nudge: a single notification fires ~20 min after logging a carb-containing meal (≥15 g) if no meal or snack bolus has been recorded within ±15 min. Log-completeness framing — never dose advice. Suppressed during hypo treatment cycles and for meals from hypo-treatment favourites. Toggle in Settings → Alarms & Alerts — DMNC-1300, PR #91

## [Build 124] — 2026-07-04

### Changed
- Chart view and list sections now remember their last state across tab switches and relaunches — DMNC-1293, PR #87

### Fixed
- Content no longer scrolls beneath the INSULIN/MEAL bar on the Log and Settings tabs, and on pushed detail screens (Settings categories, Calibrations) — DMNC-1292, PR #88

## [Build 123] — 2026-07-03

### Fixed
- Insulin units in the Insulin list now display as "U" instead of "IE" for consistent phrasing across the app — DMNC-1296, PR #86
- Blood glucose and calibration entry screens no longer show a redundant back button alongside Cancel, and Cancel buttons across entry forms now carry the system cancel role for better accessibility — DMNC-1296, PR #86

## [Build 122] — 2026-07-02

_No user-visible changes — build bump only (internal test tooling + build-warning cleanup)._

## [Build 121] — 2026-07-02

_No user-visible changes — build bump only (internal color refactor)._

## [Build 120] — 2026-07-02

### Changed
- Loading spinners across the app (barcode scanner, AI analysis follow-up, treatment recheck, health import, ASK AI) now use the DOS pulsing amber dots instead of the system spinner — DMNC-1217
- "Set Up AI Analysis" and "Allow Food Photo Analysis" buttons now use the DOS primary button style (amber fill, black ink) instead of system blue — DMNC-1217
- Unified animation timing and grid spacing across entry views — DMNC-1220

## [Build 119] — 2026-07-02

### Fixed
- Live Activity and Dynamic Island text now uses the DOS mono face (was incorrectly rendering SF Pro) — DMNC-1221
- Lock-screen widget metadata (TIR, IOB, timestamp) now uses the amber palette instead of system secondary colour — DMNC-1221

### Changed
- Section headers and card panels now share one canonical DOS style. Daily Digest section headers (AI INSIGHT, TIMELINE) adopt the canonical section-header treatment (12pt semibold mono, wider letter-spacing). The hypo-treatment banner gains a state-colored border — green while counting down or recovered, amber while rechecking or when data is stale — and What's New patch-notes cards pick up a unified warm-panel background — DMNC-1216

## [Build 118] — 2026-07-02

### Changed
- All panels, toasts, and stat cards now use sharp DOS corners (cornerRadius 0, no exceptions) — PR #74

## [Build 117] — 2026-06-28

### Fixed
- Overview sensor line no longer truncates the remaining sensor lifetime to minutes-only (e.g. it now shows "3d 2h LEFT" instead of a misleading "…18min LEFT"). The label uses a compact days+hours format and reserves space for the action chip only when one is shown

## [Build 116] — 2026-06-26

### Fixed
- Photo / AI / barcode meal screens now show their title and a **Cancel** button (the top bar was previously missing), and the in-flight "replace item" barcode scanner gets a Cancel too — completing the navigation-chrome fix across the remaining food-entry screens — DMNC-1185

## [Build 115] — 2026-06-26

### Added

- Hypo-filtered meal sheet now always offers a "LOG OTHER FOOD" manual-entry row, so logging carbs mid-treatment is never a dead-end even with no hypo favourites or recents — DMNC-1028, PR #71

## [Build 114] — 2026-06-26

### Fixed
- Manual meal entry: the **Add** and **Cancel** buttons (and the "Meal" title) were missing, leaving no way to confirm a typed-in meal. They're back — the screen's top bar no longer disappears when opened from Log Meal → MANUAL
- Barcode scanner: the **Cancel** button and title were missing, and closing the scanner — or swiping down — dismissed the entire Log Meal sheet. The Cancel/title are restored, and closing the scanner now returns you to the food list so you can pick MANUAL/SCAN again

## [Build 113] — 2026-06-26

### Fixed

- Barcode scanner and other push-navigation flows inside Add/modal sheets now work correctly on iOS 26 (remaining NavigationView roots converted to NavigationStack) — DMNC-1027

## [Build 112] — 2026-06-26

_No user-visible changes — build bump only (iOS 26 tab-bar tint investigation landed as a platform-constrained won't-fix: factory + tests + learning doc, no observable behavior change — DMNC-1167, PR #70)._

## [Build 111] — 2026-06-21

_No user-visible changes — build bump only (deploy tooling + planning docs since Build 110)._

## [Build 110] — 2026-06-21

_No user-visible changes — rebuild of Build 109 contents. The build counter was realigned to TestFlight after Build 109 was uploaded twice (an earlier deploy plus a re-run), which left App Store Connect one ahead of the repo._

## [Build 109] — 2026-06-21

### Added
- "What's New" in the app: after an update, a one-time DOS patch-notes sheet shows what changed in the builds since you last opened the app — newest first, capped with a "SHOW ALL" for longer gaps, and color-coded Added/Changed/Fixed/Removed. It stays out of the way while a low or treatment alarm is active. Some entries are tappable and jump you straight to the feature they introduced. The full history is always available under Settings → System & About → What's New {tour:settings/about} — DMNC-1147
- TestFlight builds now carry release notes automatically, derived from this changelog at deploy time (with a review step for per-build "what to test" directions) — so the "What to Test" field is never empty — DMNC-1147

## [Build 108] — 2026-06-21

_No user-visible changes — build bump only (internal marker-helper refactor, DMNC-1146, PR #64)._

## [Build 107] — 2026-06-20

_No user-visible changes — build bump only (rebuild of Build 106 contents)._

## [Build 106] — 2026-06-20

### Added
- Pulsing amber dots ("figures") loading indicator replaces the spinner on Claude AI food analysis, daily digest, and sensor connecting surfaces — consistent DOS micro-interaction with reduce-motion support (static dots) and haptic feedback on resolution — DMNC-797

### Changed
- Event marker lane now distinguishes correction boluses from meal/snack boluses: correction shows a bright-amber "c" suffix (e.g. `3.0Uc`) so you can tell at a glance whether you injected for a meal or to correct a high — DMNC-715
- Scored meals in the event marker lane show a `★` prefix (e.g. `★45g`) making it immediately obvious which entries have a glycemic impact score vs those still pending — DMNC-715
- Event marker chips keep all insulin types (meal/snack bolus, correction, basal) on a single insulin row so a busy 15-minute window stays within the marker lane instead of overflowing — DMNC-715

## [Build 105] — 2026-06-18

### Added
- DOSBTS now celebrates tight control: hold 80–120 mg/dL for 2+ hours and a "TIGHT CONTROL" toast lights up with a phosphor chime and a haptic tap — the app's first bit of positive feedback instead of only alarms. A lifetime streak count sits on the STATISTICS view, the celebration stays visual-only during your night hours (no 3 a.m. beep), and a streak earned while the app was closed greets you on next open (consolidated as "×N" if you racked up more than one). Turn it off in Settings → Alarms & Alerts; honors Reduce Motion and announces to VoiceOver — DMNC-772, PR #59.

## [Build 104] — 2026-06-13

### Fixed
- Chart y-axis values now sit flush with the right screen edge, directly under the mg/dL label — a 40pt dead strip from the old padded chart layout remained after the full-bleed redesign — DMNC-1045 follow-up

## [Build 103] — 2026-06-13

### Fixed
- Daily digest stat boxes now all have the same height even when some lack a subline (e.g. LOWS, HIGHS, CARBS, INSULIN vs AVG which shows "mg/dL") — DMNC-1044, PR #57
- Chart no longer has a large blank space on the right; the end margin is now 15 minutes (matching the original padding intent) instead of 1 hour — DMNC-1045, PR #58
- The mg/dL axis label now sits above the y-axis values (trailing side); the HR legend moves to its left with a dashed line indicator matching the chart's HR series style — DMNC-1045, PR #58

## [Build 102] — 2026-06-12

### Fixed
- INSULIN/MEAL buttons now appear above the tab bar on the Log and Settings tabs (they were hidden behind the tab bar on iOS 26 when the bar was mounted via `safeAreaInset` on the outer VStack containing a `NavigationStack`) — DMNC-1038, PR #56
- Snooze/screen-lock status row under the hero now uses the same font size as the treatment banner — DMNC-1039, PR #55

## [Build 101] — 2026-06-11

### Added
- The Daily digest AI report is now a DOS infographic instead of a wall of text: a grade-tinted headline, color-coded fact chips (the day's narrative-worthy numbers), "> " prompt tips, and an earned cheer line with a phosphor pulse — revealed as a staged CRT cascade (static under Reduce Motion). Older saved insights keep their plain-text rendering — PR #54.

### Changed
- The glucose strip on the Log and Settings tabs now sits above the page title (matching Daily digest) — PR #54.
- The INSULIN/MEAL bar no longer rides the Liquid Glass capsule — it's a plain sharp-edged black bar above the tab bar on every tab, so no rounded glass edges peek out on lighter content — PR #54.
- Chart day-pager arrows are DOS prompt glyphs ("<" / ">") with breathing room from the screen edge — PR #54.
- The sensor-connection line ("CONNECTED · 13d 21h LEFT") is centered under the hero; the snooze/screen-lock status line is left-aligned — PR #54.
- Collapsed Log sections expand by tapping the "N Entries" teaser row, not just the small chevron in the header — PR #54.

## [Build 100] — 2026-06-11

### Added
- Logging feedback: the just-logged entry briefly lights up with a phosphor glow in whichever list it lands on — recents in the meal sheet (which also scrolls the row into view), and the Log tab's meal, insulin, and blood glucose sections — so it's clear what just happened instead of the item silently appearing — PR #53.

## [Build 99] — 2026-06-11

### Added
- Persistent log actions on every tab: the INSULIN/MEAL buttons now live in a bar above the tab bar (same DOS ghost styling, icon beside label) and work from Overview, Log, Settings, and Daily digest. During a hypo treatment cycle, MEAL opens the hypo-filtered entry directly (R7, R8, AE2) — PR #52.
- Slim glucose strip at the top of the Log, Settings, and Daily digest tabs: current value with trend in the hero's colors, a timer indicator during treatment cycles, and the same 5–14 min amber / 15+ min red stale warnings as the hero — one shared staleness source, no separate refresh path (R7b) — PR #52.

### Changed
- Overview's own INSULIN/MEAL button row is gone — the persistent bar replaces it (no double buttons), and the chart expands into the reclaimed space (R9 Phase 2, taken early by user decision) — PR #52.
- All sheets (entry, treatment, chart-marker) now present from a single app-level root, so treatment prompts can never collide with or hide behind a user-opened sheet, and they now land you on the Overview tab where the treatment banner lives — even if they fire while you're in Settings or Digest (R8a, AE2a) — PR #52.
- Small informational text (settings descriptions, empty states, timestamps, field labels, digest statuses) brightened from dim amber to full amber across the app and widgets — dim amber measured 3.7:1 on black, below the WCAG AA floor. Dimming for disabled controls, unselected tabs, and decorative strokes is unchanged (R5/AE3) — PR #52.
- Meal rows in the food-entry recents and the Lists tab now share one component. The Lists tab gains an explicit Delete swipe action and Delete in the long-press menu (deleting previously required edit mode) — R3, R4, AE4 — PR #52.
- True CGA monitor feel: no real white anywhere the app controls. All unstyled text falls back to phosphor amber + monospace, navigation titles render amber-light monospace, toolbar buttons tint amber, and the manual Meal, Blood glucose, and Calibration forms plus the AI analysis screen drop their system-gray surfaces for black/amber (R1, R1a, AE1). CGA accents (green/cyan/red) and system chrome (keyboard, picker internals, back buttons) are unchanged — PR #52.

### Fixed
- Overview no longer overflows the screen when the hypo-treatment countdown banner is active — the chart compresses to absorb the banner, so the INSULIN/MEAL buttons stay fully above the tab bar instead of being pushed behind it — PR #52.
- ASK AI in food search now navigates and starts the analysis on the first tap (it previously took several taps and often did nothing): the row's navigation cancelled itself because starting the analysis removed the link mid-push. The keyboard now drops on tap and the search text is kept for when you navigate back — DMNC-1023 wave (R6) — PR #52.
- "Log again" on a recent meal navigates again — its navigation destination was silently ignored inside the legacy navigation container — PR #52.

## [Build 98] — 2026-06-10

### Fixed
- QUICK favourites row scrolls horizontally again — the hold-to-log mechanic blocked scrolling on amber chips; the hold control now cooperates with scrolling (a drag cancels the hold), on both the favourites row and the recents list — DMNC-796.

### Added
- "> QUICK" header is now tappable with a chevron: expands the favourites row into a wrapped grid showing all favourites (the row previously capped at 8 with no way to see the rest) — DMNC-796.

## [Build 97] — 2026-06-10

### Added
- Press-and-hold insta-log on QUICK favourites and recent meals: holding fills a countdown bar and logs immediately with an UNDO toast; releasing early cancels. The fill animation respects Reduce Motion, and VoiceOver users get a "Log immediately" action — DMNC-796, PR #50.

### Changed
- Tapping a QUICK favourite now opens it on the staging plate for review (portion, time, details) instead of logging instantly. Hypo-treatment favourites still log on a single tap. The "Log Now" swipe and long-press menu on recent meals are replaced by the hold gesture; "Add to Favorites" moved to a trailing swipe — DMNC-796, PR #50.
- Blood glucose entry uses the stepper field with tap-to-type (same control as insulin units), entered in your display unit (mg/dL or mmol/L) — DMNC-796, PR #50.
- Settings reorganized into a drill-down hub of six categories (Alarms & Alerts, Glucose & Display, Insulin, Sensor & Connection, Integrations, System & About). The old "Additional settings" grab-bag is dissolved — its controls moved to their natural categories — DMNC-794.
- Dependent settings controls (Nightscout URL/secret, Apple calendar picker, Health import options, digest reminder time) now dim when their parent toggle is off instead of disappearing, so the layout stays stable and options stay discoverable — DMNC-794.

### Fixed
- Typing a glucose or insulin value and immediately tapping Add now stores the typed value — the stepper field previously committed typed text only when the field lost focus, so Add could store the previous value — PR #50.
- Alarm limit +/− buttons now step by 5 mg/dL and respect the low/high bounds, matching the slider. Previously the buttons moved by 1 regardless of the configured step and could push a threshold past its safety bound — DMNC-794.

## [Build 96] — 2026-05-14

### Added
- Explicit Delete button in the meal/insulin edit sheet (the sheet that opens when you tap "edit" on a chart marker). Shows as **Delete Meal**, **Delete Insulin**, or **Delete Both** depending on what's in the entry, with a confirm dialog. Previously the only way to delete from this sheet was the non-obvious "clear description + zero carbs and Save" path.

## [Build 95] — 2026-05-13

### Added
- Daily digest reminder. Optional local notification fires once a day at a user-configured time and opens the Daily Digest tab when tapped. Toggle + time picker live in Settings → Additional settings; default time when first enabled is 20:00. Disabling the toggle clears the scheduled notification. Notification permission is requested on first enable — DMNC-691.

### Removed
- Internal Gen1/Gen2 freshInstall migration scaffolding. The middleware no longer dispatches once-only first-launch reset code that hasn't applied to a real user install in over a year. No user-visible behavior change; clears four deprecation warnings — DMNC-927.

## [Build 94] — 2026-05-13

### Added
- Siri voice logging for insulin and meals. Trigger via "Hey Siri, log insulin in DOSBTS" or "Hey Siri, log a meal in DOSBTS" — Siri prompts for the missing values (units / type / carbs / description) and writes the entry directly to the log without opening the app. Discoverable in the Shortcuts app and on Siri search results once the app has been opened once after upgrade. Defaults: insulin type = snack bolus, meal description = "meal", basal entries get a 24h ENDS automatically — DMNC-633, DMNC-634.

## [Build 93] — 2026-05-13

### Fixed
- Meal and insulin markers appear on the chart in the same frame the entry is added or edited (previously took 100-500 ms — sometimes longer — to show up). Root cause: the data store ran synchronous GRDB writes on the main thread, which blocked SwiftUI's runloop and stalled the chart's `.onChange` observers until the write+read round-trip completed. Writes are now async via `dbQueue.asyncWrite`, and edits/deletes hit an optimistic in-memory path in the reducer so the chart re-renders without waiting on the database — DMNC-905.

## [Build 92] — 2026-05-10

### Changed
- Insulin units field no longer forces a `.0` suffix while typing. Type `20` and the field shows `20`; the decimal separator is now yours to enter when you actually need a fractional value (e.g., `2.5`). Whole-number values display without a trailing `.0` even when the field isn't focused.
- Add Insulin → Basal now auto-sets the ENDS date/time to 24 hours after STARTS. The duration updates whenever you change the type to basal or adjust the starts time, so the once-daily injection flow (the dominant case) doesn't require touching the date picker.

## [Build 91] — 2026-05-08

### Fixed
- Home Screen widget glucose value now scales down to fit when the reading is three digits. The small + medium widget layouts both use `.minimumScaleFactor(0.6)` so a value like `123` shrinks to fit alongside the trend column instead of truncating to `1...`. Two-digit values keep the full hero size.

## [Build 90] — 2026-05-04

### Changed
- Heart-rate overlay now uses the same Y axis as the glucose line. An HR of 80 lands at the same height as a glucose of 80 mg/dL (or the equivalent mmol/L), so the line shows where the heart rate actually is rather than being squeezed into the top of the chart.
- Basal insulin IOB now decays from the entry's start time over the basal model's DIA. A 24-hour basal is fully gone by hour 24 (previously the segmented-infusion model extended observable IOB to ~48 hours past injection because each delivery segment decayed independently from its midpoint).
- Correction-bolus stacking warning in Add Insulin now shows only rapid-acting (meal/snack/correction) IOB. Long-acting basal is the steady-state baseline and isn't part of the correction-stacking decision.

### Added
- Basal insulin entries now appear in the chart event-marker badges and the entry-detail overlay alongside boluses, with a distinguishing outline-syringe icon and a `b` suffix on the chip label (e.g., `12Ub`). Tapping a badge that contains basal entries opens the same detail flow as for bolus entries.

## [Build 89] — 2026-05-04

### Changed
- Hero-row chrome is hidden when both the screen-lock prevention and an alarm snooze are inactive. Active states now carry text labels — `Screen lock off` (with a strike-through lock icon) and `Snoozed until <time>` — so the icons no longer require interpretation. Tapping the snooze label still extends the snooze by 30 minutes; the ✕ button still clears it. Screen-lock prevention has moved to Settings → Additional settings (`Keep screen awake`) since the hero-row entry path is no longer visible when the feature is off.

## [Build 88] — 2026-05-03

### Added
- Day/night alarm profiles. Two separate threshold + volume profiles switched on a fixed user-configured time window (default 22:00–07:00). Solves nighttime alarm fatigue without changing day-time behavior for users who don't opt in. Settings → Alarms now has Day profile, Night profile, and Sleep schedule sections; the existing single threshold/volume controls migrate transparently into both profiles. A small moon glyph appears in the Overview tab, the Home Screen + Lock Screen widgets, and the Live Activity when night profile is active (VoiceOver-readable). Boundary transitions use a 5-min responsiveness floor in the in-app alarm path; the home-screen widget timeline schedules a refresh entry exactly at the next boundary, and the Live Activity resolves the active profile at render time, so lock-screen surfaces stay correct without push churn. Treatment-cycle behavior, snooze, predictive low, and critical-low breakthrough all read the active profile transparently — no cycle pinning. Settings shows symmetric warning rows when night thresholds are more permissive than day, plus a red warning when the night high is unusually close to the low threshold. Sensor end-of-life warnings always play at the louder of the two configured volumes so a silenced night profile cannot suppress an overnight sensor failure. **Rollback note:** day-side threshold and volume changes dual-write to legacy keys for safe rollback to the prior build; night-side changes are not mirrored, so a rollback after night customization recovers to the day configuration — DMNC-692.

## [Build 87] — 2026-05-01

### Fixed
- INSULIN and MEAL quick-action buttons no longer get clipped by the tab bar at the bottom of the Overview tab. The sticky action row is now anchored above the tab bar via `.safeAreaInset(edge: .bottom)` instead of riding the bottom of a VStack whose final element extended into the tab bar's footprint, so the button labels render in full on every device size.

## [Build 86] — 2026-04-30

### Changed
- IOB readouts now react to settings changes mid-flight. The treatment-cycle banner picks up basal-DIA and bolus-preset changes immediately (previously only refreshed on new deliveries / appear). The "Add Insulin" sheet's stacking warning recomputes IOB on every body evaluation, so adjusting basal DIA while the sheet is open updates the warning live (previously it captured IOB once at sheet construction). Pre-existing reactivity gaps; no new functionality, just consistency — DMNC-879, PR #48.

### Removed
- Three deprecated-API warnings cleaned up at build time: SwiftUI Charts `plotAreaFrame` → `plotFrame` (with the new optional handled via `guard`, no force unwrap), ActivityKit `Activity.update(using:)` / `.end(using:)` / `.request(...:contentState:...)` → the `ActivityContent`-based variants, and `BarcodeScannerView`'s `NavigationLink(isActive:)` → `.navigationDestination(isPresented:)`. No behavior change; build log is quieter.

## [Build 85] — 2026-04-30

### Fixed
- Basal IOB no longer decays at the rapid-acting rate when a long basal DIA is configured. Previously the basal model was constructed with the bolus's 75-minute peak even at 24h DIA, so a 24h-DIA basal dose dumped most of its activity in the first ~5 hours and read near-zero by hour 6 — visually indistinguishable from a bolus on the chart. The basal model now scales its peak with DIA (≈ DIA × 0.4, floored at the bolus 75-minute peak so short DIAs degrade gracefully, and capped at 0.49 × DIA so the Maksimovic model's constants remain well-defined for every DIA in the UI's range). At 24h DIA you'll now see basal IOB stay around ~80% at hour 6 and ~42% at hour 12, which matches a long-acting profile (Lantus / Levemir / Tresiba). Affects every IOB display: chart area, hero header, treatment banner, AddInsulinView's stacking warning, and the entry-group overlay — PR #47.

### Changed
- Tapping a recent meal in the Log Meal sheet now reopens it on the staging plate so you can adjust the portion (or items) before saving as a new entry — instead of immediately re-logging the meal verbatim. Quick "log now" is preserved as a leading swipe-action and as a context-menu item on each row. Meals that were originally logged via AI analysis carry their `analysisSessionId` through the relog so the new entry still links to the same PersonalFood cluster (no spurious "correction" written) — DMNC-761, PR #46.

## [Build 84] — 2026-04-26

### Fixed
- Correction boluses are no longer counted as basal IOB. Previously the IOB calculator put `.correctionBolus` in the same bucket as `.basal`, so a 3U correction bolus showed up as "BASAL" in the chart legend and stack. The bucketing now follows insulin pharmacology: meal / snack / correction boluses are all rapid-acting and go into the bolus bucket; only `.basal` is in the basal bucket. The IOB header label, the chart's split-IOB stack, and the `mealSnackIOB` / `correctionBasalIOB` returned values all reflect this correctly now.

### Changed
- Marker flag poles dropped. The lane sits beneath the chart so the poles weren't anchored to anything semantically meaningful — just the bottom of the lane. Lane height shrinks 90 → 60pt.
- `IOBCalculatorTests/splitIOB()` updated to assert the new bucketing (`mealSnackIOB == 4.0` for meal + correction together, not split).

## [Build 83] — 2026-04-26

### Changed
- Chart event markers redesigned to match the locked Q2-final-lock brainstorm spec (`.superpowers/brainstorm/35252-1777068283/content/q2-marker-overlap-v15-final-lock.html`). Each event renders as a small black chip with an amber-dim border, containing one row per event type — `<icon> <value>` — stacked top-to-bottom in the order `insulin → meal → exercise`. A 22pt amber-dim "pole" drops from the chip's bottom centre to the lane baseline so the marker visually anchors at the event time. Single events with one type show a one-row chip (e.g. `🍎 30g`); multi-event groups stack rows (e.g. `💉 5U / 🍎 45g`). Multi-entries-within-a-type collapse to a sum with a count suffix (`5U×2`, `45g×3`).
- Marker consolidation rewritten from a fixed time-window (e.g. 30 min at 24h zoom) to overlap-driven: walk left-to-right, merge if the next chip would land within 4pt of the previous one's right edge. Chip widths therefore drive consolidation, not arbitrary minute counts — and you no longer get "all 7am entries collapsed into one icon" at 24h zoom even when their absolute distance would have rendered them separately.
- Touch target stays 88pt × 48pt centred on each chip; iOS resolves overlapping touch targets by centroid distance.
- Marker lane height bumped 48pt → 90pt to fit chip + pole. Chips with up to three stacked rows fit comfortably; the chart pane shrinks slightly to accommodate.
- Replaces the previous bare-icon-with-circle-border design which hid event values, conflated counts of different types, and overlapped messily in dense windows.

## [Build 82] — 2026-04-25

### Changed
- Split-IOB stacking order flipped: basal+correction now sits at the floor (sky blue baseline) and bolus stacks on top (warm green peaks). Matches the semantic — basal is the constant background insulin, bolus is the variable on-top dose. Visually you can see the basal "floor" stay roughly steady while bolus spikes ride above it.

## [Build 81] — 2026-04-25

### Fixed
- Split-IOB basal layer is now actually visible on the chart. Both AreaMark layers (bolus + basal) now declare an explicit `series:` argument so SwiftUI Charts treats them as two independent stacked series. Without it, the two `ForEach` loops were silently auto-grouped into a single series and the second layer never rendered — that's why the previous "make basal more visible" passes didn't help even at 0.85 opacity. Sky blue retained from Build 80.

## [Build 80] — 2026-04-25

### Changed
- Split-IOB basal layer color swapped from cool green (#40B38C) to bright sky blue (#5DD0F3). The previous green was too close to the warm-green bolus layer in saturation and value, so on a 24h chart with substantial bolus IOB the basal contribution was visually swallowed. Sky blue at 0.85 opacity reads cleanly above the warm-green bolus area.
- IOB area chart sampling resolution: 5-min → 1-min. The chart was showing visible step "cuts" when a new bolus delivery happened between two adjacent samples; finer sampling smooths the curve so deliveries integrate as a smooth ramp instead of a vertical step. Also makes DIA expirations fade gracefully.

## [Build 79] — 2026-04-25

### Changed
- Insulin entry stepper now uses 1-unit steps (was 0.5U). Pen users with whole-unit-only doses no longer have to tap twice per click. Help caption updated accordingly. Tap-to-type still works for fractional doses if needed.

### Fixed
- New meal and insulin entries now show on the chart immediately. Previously the reducer only updated the `latest*` reference and waited for the GRDB-write-then-load middleware round-trip before the marker appeared. Reducer now appends to `mealEntryValues` / `insulinDeliveryValues` optimistically; the load round-trip subsequently replaces with the canonical DB state, and the marker stays in place.

## [Build 78] — 2026-04-25

### Changed
- Daily Digest AI insight is now structured: a short opening paragraph (1–2 sentences naming the day's pattern) followed by 2–4 bullet points referencing specific times and values. Bullets render with a cgaCyan glyph so they pop visually against the amber prose. The Claude prompt was updated accordingly; old cached insights without bullets still render gracefully as a single paragraph. Inline markdown (italics, bold) is now interpreted via SwiftUI's LocalizedStringKey path. No headlines, no asterisks, no markdown headers — keeps the wall-of-text feeling at bay without adding heavy structure.

## [Build 77] — 2026-04-25

### Fixed
- Tapping a combined food + insulin marker on the chart now reliably shows BOTH the meal AND the insulin row in the read overlay. When the entity lookup transiently failed for one of them, the row was rendering with empty Texts (looking like blank space) — primary text and value text now fall back to a generic type label + the marker's pre-computed `label` so the row always has visible content. Subline falls back to a "paired w/ meal" / "paired w/ insulin" hint when the entity lookup fails.
- Bolus / insulin markers and row icons swap from the dim brown `amberDark` to the brighter primary `amber`. The previous brown was readable against the chart's amber-tinted background but nearly invisible on the read overlay's pure-black sheet.

## [Build 76] — 2026-04-25

### Changed
- Lists tab → Statistics section redesigned to match the Overview chart's STATISTICS tab vocabulary: hero AVG number with unit, 2×2 stat grid (GMI · TIR / SD · CV) with interpretive helpers ("Stable" / "Variable", "On target" / "Close" / "Off target"), stacked TBR/TIR/TAR distribution bar with three-up numeric breakdown, target range + readings/days footer, period chips (3d/7d/30d/90d) styled to match other AmberChip selections. Annotations toggle (double-tap) keeps the long-form GMI/TIR/SD/CV definitions for first-time readers.
- Lists tab → Usage section: views/day, total views, sensor uptime now render as 3-up `StatCard` row matching the rest of the stats vocabulary. Sensor uptime is colour-coded by clinical thresholds (≥90% green, ≥70% amber, otherwise red).
- Settings main list dropped iOS `.grouped` chrome: `.listStyle(.plain)`, hidden scroll background, dosBlack background, amber-dim row separators. Per-section sub-views still render their own iOS `Section` content; main-list visual is closer to a flat CGA list.
- Daily Digest 3-column stat grid uses the same `StatCard` primitive (TIR/LOWS/HIGHS/AVG/CARBS/INSULIN). TIR card now shows on-target/close/off-target hint; HIGHS amber colour matches the chart palette instead of the previous one-off RGB literal.
- Overview hero IOB label is bigger and easier to read: 14pt monospaced numeric values vs the old 12pt at 50% opacity, "BOLUS" / "BASAL" subscript labels (in the matching warm/cool green from the chart's split-IOB layers) replace the cryptic `M`/`B` suffixes. Color disambiguation matches the chart so the eye carries one mapping across both surfaces.

### Added
- `Library/DesignSystem/Components/StatsComponents.swift` extracts the shared stats primitives (`HeroStatView`, `StatCard`, `StackedTIRBar`, `TIRBreakdownRow`, `tirColor`, `tirHelp`) so the Overview chart, Lists tab, and Daily Digest all use the same vocabulary. Reduces drift if any one of these surfaces changes.

## [Build 75] — 2026-04-25

### Changed
- TIME IN RANGE tab on the Overview chart redesigned. Hero `TIR%` number large + colour-coded by clinical thresholds (≥70% green, ≥50% amber, otherwise red). Single horizontal stacked TBR/TIR/TAR distribution bar replaces the three separate bars. Three-up numeric breakdown below ("BELOW · IN RANGE · ABOVE"). Target range and days-covered footer.
- STATISTICS tab on the Overview chart redesigned. Hero AVG glucose with unit. 2×2 grid of stat cards: GMI (with "≈ A1C" hint), TIR (with on-target / close / off-target hint, colour-coded), SD (with unit), CV (with "Stable" / "Variable" hint, colour-coded against the 33% clinical threshold). Footer shows readings count + days covered.

## [Build 74] — 2026-04-25

### Changed
- Custom `AppleIcon` now used everywhere previously rendered Apple Inc.'s `apple.logo` SF Symbol: sticky [MEAL] action button, Lists tab → Meals header, Food photo analysis section header, Meal-from-photo result-edit section header, and the home-screen widget's last-meal row. `QuickActionButton` was generalised to accept a `@ViewBuilder icon` closure so callers can pass any icon view (SF Symbol, custom shape, composite). No more Apple Inc. logo anywhere user-facing.

## [Build 73] — 2026-04-25

### Added
- Custom `AppleIcon` (Path-based fruit silhouette with leaf) replaces Apple Inc.'s `apple.logo` SF Symbol for chart markers, the read-overlay row icon, and the combined-edit modal's FOOD section header. Distinct visual, no App Store identity-guidelines risk. Sticky [MEAL] action button + iOS Form `Label`s still use `apple.logo` for now (less prominent surfaces; harder to swap without a Label refactor).
- `CombinedFoodInsulinIcon` — a single statically-composed visual (apple bottom-left + syringe top-right) used for chart-marker batches that mix food + insulin entries.

### Changed
- Chart marker batches now show **one icon per batch type** with a circular border indicating multi-entry, instead of stacked icons + count badge:
  - 1 meal → bare apple icon
  - 2+ meals → apple icon + green circle border
  - 1 insulin → bare syringe icon
  - 2+ insulin → syringe icon + amber circle border
  - Mixed food + insulin (any count) → CombinedFoodInsulinIcon + amber border (or bare if both counts are 1)
  88×48pt touch target preserved.
- Bolus IOB area mark opacity bumped from 0.45 → 0.7. The warm-green bottom layer is now clearly readable underneath the cool-green basal+correction layer.
- Read overlay opens as a half-screen sheet (`.presentationDetents([.medium, .large])` with a visible drag indicator) instead of a full-screen modal. Combined edit modal is also half-screen by default, can be dragged up to full.
- Read overlay's "Edit" affordance is now lowercase text-only ("edit") — drops the pencil glyph.

## [Build 72] — 2026-04-25

### Changed
- Split-IOB colors changed: bolus (meal/snack) is now warm green (#8CBF40, yellow-leaning), basal+correction is cool green (#40B38C, blue-leaning). Both clearly green so they read as "two flavours of IOB" but distinguishable at a glance. Replaces the previous brown amber-dark for basal which was nearly invisible against the dark chart background.
- Removed the IOB legend chips from the chart header — the warm/cool green split is self-explanatory and the labels added clutter for nothing. HR legend chip kept since magenta-on-amber-chart isn't obvious without it.

## [Build 71] — 2026-04-25

### Changed
- Split IOB area marks now stack instead of overlapping. Meal/snack IOB (cyan) sits at the bottom, basal/correction IOB (amber-dark) stacks above it, so total area at any point equals the running total IOB and you can read both components at a glance.
- Chart legend chips for IOB and HR overlay components — small swatch + label pairs in the chart header row (e.g. `MEAL/SNACK` cyan + `BASAL/CORR` amber when split IOB is on). Color-to-component mapping is now visible without remembering which is which.
- Chart toolbar split into two consistent strips with matching font + underline treatment: report-type tabs (GLUCOSE / TIME IN RANGE / STATISTICS) above the chart, time-range / day-window tabs (3h…24h or 7d…ALL) **below** the chart. Both rows are now the same visual size — previously the zoom row was a notch smaller than the report-type row.
- Marker-lane position picker in Settings → Additional gets a label and a one-line description ("Where the meal/insulin/exercise icons sit relative to the glucose chart") so it's clear what the segmented control does.

## [Build 70] — 2026-04-25

### Changed
- `AddInsulinView` rebuilt to match the original brainstorm mockup. Drops iOS `Form`/`Section` (which was rendering gray rounded card backgrounds that broke the CGA aesthetic). New layout: flat black background, custom nav bar (Cancel · ADD INSULIN · Add), all-caps amber-dim form labels, full-width chips, big 56pt-tall stepper with separated value/unit display, IOB warning gets its own bordered amber-tint card.
- `AmberChip` selected state is now solid amber background + black semibold text (was: barely-visible 8%-opacity tint that disappeared against the dark background). Type chips are 44pt tall, preset chips 40pt; both fill available width.
- `StepperField` redesigned: 56pt tall body, 60pt-wide tinted +/- buttons, 24pt amber value with separate dimmed unit suffix (e.g. `4.5` + `U`). Optional caption underneath ("tap value to type · ±0.5U steps"). Tap-to-type still works.
- Meal/carbs icon swapped from `fork.knife` to `apple.logo` everywhere: chart markers, sticky [MEAL] action button, food-photo / meal-entry section headers, meals list tab, home-screen widget last-meal row.

## [Build 69] — 2026-04-25

### Added
- Unified marker → read overlay → edit flow (DMNC-848). Tapping any chart marker opens a Libre-style list overlay with chronological rows showing IN PROGRESS state, post-meal delta (mg/dL or mmol/L per user setting), confounder icons, PersonalFood glycemic average + observation count, and IOB-at-dose-time. Edit opens a single combined modal with shared time and edit-only semantics; both meal and insulin updates use id-preserving constructors and route through GRDB load-after-write so the chart re-renders cleanly.
- `AmberChip`, `StepperField`, `QuickTimeChips` design-system primitives for chip rows, numeric steppers, and quick-time selectors used in the redesigned insulin entry surface and combined edit modal.
- `StagingPlateRowView` extraction shared between `FoodPhotoAnalysisView` and the new `CombinedEntryEditView` — single ratio-link auto-scale + manual override implementation.
- End-of-line numeric BPM readout on the heart-rate chart overlay (when enabled and HR data is fresh within the last 10 minutes). DMNC-848 D6.
- Chart customisation: marker lane position toggle in Settings → Additional settings (above or below the glucose chart). Default is "above" — no change for existing users unless they opt into below. DMNC-848 D7.

### Changed
- `AddInsulinView` replaces the type `Picker` with an `AmberChip` row, the units `TextField` with a `StepperField`, and the time `DatePicker` with `QuickTimeChips` (NOW / −15m / −30m / −1h plus a `⋯` chip opening a custom DatePicker popover). Basal entries still show an `Ends` `DatePicker`. The IOB stacking warning for correction boluses is preserved.
- Chart marker visual: bare type-coloured icons (22pt) replace the bordered chips with text labels. Cross-type clusters consolidate with stacked icons (max 3) and a count badge in the dominant type's colour. Marker lane height bumped from 32pt to 48pt to honour the larger touch target.
- Insulin marker tap no longer shows a bare `confirmationDialog` with a Delete option. Delete now requires opening Edit; the read-overlay surface keeps the action gesture light.
- Heart-rate overlay on the glucose chart is now toggleable (Settings → Apple Health import → "HR overlay on chart"). Default is **off** to give users explicit control. Builds ≤ 62 rendered the magenta HR line whenever HealthKit import was active; users who want that back must enable the toggle. DMNC-848 D6.

## [Build 68] — 2026-04-24

### Changed
- App icon is now a CGM-sensor take on the eiDotter yolk: concentric amber disc / active-scan ring / central filament dome mirroring the brand's three-stop amber palette, with cardinal tick marks and symmetric transmission arcs reading as wireless emissions. Replaces the insulin-pen-and-drop placeholder. Source in `scripts/app-icon.svg` and `scripts/render-app-icon.py`; derived sizes via `scripts/resize-icon.sh`.

## [Build 67] — 2026-04-24

### Fixed
- Home-screen glucose widget stayed stale when the app was backgrounded. `WidgetCenter.reloadAllTimelines()` was only wired into `.setAppState(.active)` (scene-becomes-foreground) and `ContentView.onChange(of: latestSensorGlucose)` (which doesn't fire while the scene is backgrounded). New sensor readings arriving via the background BLE path never refreshed the widget until the widget's own 15-minute scheduled tick or the user reopened the app. Widget now reloads on every `.addSensorGlucose` from the middleware so it refreshes regardless of scene state.

## [Build 66] — 2026-04-24

### Added
- Thin 4px horizontal progress bar under the M:SS countdown text on the hypo-treatment banner, filling left-to-right over the configured wait duration. Gives a continuous visual cue of remaining recheck time without making you read the timer — DMNC-771, PR #39.

### Changed
- Settings → About gains a **Disclaimer** section clarifying DOSBTS is a community reader app, not a medical device, and that treatment decisions must be verified with the CGM manufacturer's reader and a clinician. Adds a **Build date** row (read from the binary's modification time) and a **Forked from** row linking to upstream GlucoseDirect — PR #38.

## [Build 65] — 2026-04-24

### Added
- Settings → **Connections** screen consolidates Nightscout, Apple Health & Calendar export, AI Features, and Health Import Sources into one indexed view with per-integration status dots (green = active / grey = inactive / red = needs configuration). Each row drills into the existing settings surface for that integration. Individual rows remain available in the main Settings list — DMNC-810, PR #35.
- **Usage** section on the Statistics screen (Lists tab) — views-per-day average, total views since tracking began, and sensor uptime % over the currently-selected window. Lets you spot over/undercheck patterns and data-quality gaps at a glance — DMNC-811, PR #36.

## [Build 64] — 2026-04-24

### Changed
- Red "Disconnected" warning chip under the hero glucose value and the sensor-line CONNECT chip now open a confirmation dialog with two reconnect options — Connect (BLE) for a fast reconnect to the paired session, or Scan Sensor (NFC) for a full re-scan (new sensor, expired session, transmitter reset) — DMNC-808, PR #27.
- Overview chart zoom picker is now tab-aware. GLUCOSE tab keeps `3h / 6h / 12h / 24h`; TIME IN RANGE and STATISTICS tabs show `7d / 30d / 90d / ALL`. The stats aggregation window updates on selection so TIR / AVG / SD / GMI reflect the picked range. Persisted per-tab via the existing state — DMNC-806, PR #28.
- Favourite chips in the `> QUICK` row now have a bounded width (~120pt) so a long barcode-scanned name can't dominate the row and short labels no longer get clipped by horizontal scroll. Long text truncates with `…`. Favourites gain an optional **Short label** field (editable from the favourite edit sheet) that renders on the chip in place of the full description when set. Existing favourites without a short label keep rendering as today — DMNC-804, PR #29.

## [Build 63] — 2026-04-24

### Changed
- Overview screen is now a fixed no-scroll layout. Chart toolbar (GLUCOSE / TIME IN RANGE / STATISTICS and 3h / 6h / 12h / 24h) pinned above the chart with an underline-on-selected treatment; sensor connection status moved inline under the hero with tap-to-reveal disconnect; sticky actions trimmed to INSULIN + MEAL (BG entry moved to the Log tab with a one-shot relocation alert on first launch). Full sensor / transmitter detail surface moved into Settings → Sensor details — DMNC-793, PR #26.

## [Build 62] — 2026-04-22

### Fixed
- Chart rendered blank on scene-restoration cold launches. `UIScreen` extension now walks `UIApplication.connectedScenes` (iOS 26 replacement for deprecated `UIScreen.main`), and `ChartView.screenWidth` clamps to `max(0, …)` so a pre-scene 0 width can't cache a negative value into the chart's `@State` — DMNC-780, PR #25.

## [Build 61] — 2026-04-22

### Added
- Changelog, README rewrite, and LICENSE fork attribution — PR #22
- GitHub Sponsors link for DOSBTS-specific support, alongside the upstream donate link — PR #22

### Changed
- Xcode project migrated to `fileSystemSynchronized` groups — new Swift files under `App/`, `Library/`, `Widgets/` are auto-picked up (`pbxproj` went from 2,055 → 750 lines) — DMNC-768, PR #21
- iOS deployment target bumped from 15.0/16.0 → 26.0 across all targets — DMNC-769, PR #19
- SettingsView: inter-group breathing room between setting groups — DMNC-770, PR #20

### Removed
- Facebook group and Crowdin rows from Settings → About — PR #22

## [Build 60] — 2026-04-20

### Added
- Widget phosphor display rework (expanded data: sparkline, IOB, TIR, last meal) — PR #18

## [Build 59] — 2026-04-20

### Added
- **Daily Digest tab** (4th tab) with per-day stats grid, AI-generated insight (Claude Haiku), and chronological event timeline. Requires separate `aiConsentDailyDigest` toggle. — DMNC-579, PR #17

### Fixed
- GRDB deadlock: moved write outside `asyncRead` to prevent queue starvation
- Double-resume crash in Combine Future → async bridge

## [Build 55] — 2026-04-21

### Added
- **Meal impact overlay** — tap a meal marker to see 2-hour post-meal glucose delta, confounder detection (correction bolus / exercise / stacked meal), and PersonalFood rolling glycemic score. Dual-trigger computation (retroactive on app activation + real-time on new readings). — DMNC-688, PR #14
- **Libre-style event marker lane** above the glucose chart with SF Symbol icons (fork.knife, syringe.fill, figure.run) and zoom-dependent consolidation. — DMNC-635, PR #16
- Refactoring UI polish: warm greys, marker lane depth, stats hierarchy

### Fixed
- Backport cleanup from DOOMBTS: Y-axis trailing, HR legend header, haptic feedback — DMNC-714

## [Build 54] — 2026-04-18 ("IOB release")

### Added
- **Insulin-on-Board (IOB)** — OpenAPS oref0 Maksimovic exponential decay model with `InsulinPreset` enum (rapid-acting peak 75m / DIA 6h, ultra-rapid peak 55m / DIA 6h). Hero display with 60s refresh, split display toggle, chart AreaMark overlay (iOS 16+), stacking warning in AddInsulinView, InsulinSettingsView. — PR #13

## [Build 53] — 2026-04-17

### Added
- **Stale data indicator** on hero glucose — "X MIN AGO" warning (amber 5–14 min, red 15+) to prevent dosing decisions on silently stale data

## [Build 52] — 2026-04-17

### Added
- **XCTest target** with initial reducer snapshot tests (later expanded to 137 tests)

## [Build 51] — 2026-04-17

### Added
- **Predictive low alarm** — 20-min forward extrapolation of glucose trajectory using smoothed minuteChange. Fires "Trending Low" notification with "EAT NOW" UNNotificationAction. Chart shows dashed projection line (iOS 16+) with red cross marker at predicted threshold crossing. Toggle: `showPredictiveLowAlarm`.

## [Build 50] — 2026-04-17

### Added
- Chart markers: bigger markers, delete buttons on meal/insulin markers, grouped entries (15-min timegroup → circle with count + total carbs)

## [Build 49] — 2026-04-17

### Added
- **Guided hypo treatment workflow** ("Rule of 15") — alarm → `.showTreatmentPrompt` → user logs 15g carbs → 15-min countdown → recheck → stabilised or treat again. Background-safe via UNNotificationAction buttons + foreground TreatmentModalView. Alarm suppression during countdown with critical-low safety floor (`alarmLow - 15 mg/dL` breaks through). Configurable wait time (`hypoTreatmentWaitMinutes`, default 15). TreatmentEvent persisted to GRDB.

## [Build 35–48] — 2026-04-08 → 2026-04-15

### Changed
- **Libre-inspired layout overhaul** — hero glucose → treatment banner (if active) → chart → action buttons → connection → sensor. Matches standard CGM app flow.
- **Sticky action buttons** + compact hero/chart layout
- **Sensor disc app icon**
- **Gradient glucose color** — green in range, amber high, red danger
- **ActiveSheet enum** — all sheets consolidated into a single `.sheet(item:)` with discriminator (fixes iOS sibling sheet collisions)

## [Build 29–34] — 2026-04-03 → 2026-04-08

### Added
- **Staging plate UX** — amount editing + inline barcode — DMNC-567
- **Portion presets & smart quantities** — DMNC-562
- **Conversational follow-up** for food clarification — DMNC-560
- **Barcode scanning** via Open Food Facts (free, no AI consent required) — DMNC-561
- **Natural-language food parsing** via Claude — DMNC-558

## [Build 24–28] — 2026-03-22 → 2026-04-03

### Added
- **Editable AI results** with staging plate + learning from corrections (PersonalFood glycemic database)
- **Log again swipe** + add to favorites context menu
- **Favorites management** — reorder, edit, delete

## [Build 21–23] — 2026-03-15 → 2026-03-22

### Added
- **Unified food entry view** with favorites, recents, and search — PR #1
- **FavoriteFood model**, middleware, Redux wiring
- Quick re-logging workflow

## [Build 16–20] — 2026-03-10 → 2026-03-15

### Added
- **Thumb calibration** for portion sizing, sensor button layout — DMNC-527, DMNC-456
- Combined MANUAL/PHOTO buttons aligned with INSULIN
- Grouped meal buttons under LOG FOOD label

### Fixed
- Middleware race condition, automatic signing (build 15)

## [Build 2–15] — 2026-02-28 → 2026-03-09

### Added
- **DOSBTS rebrand** — bundle identity, signing, app name
- **eiDotter CGA amber design system** — Phase 1 (tokens moved to Library, components added), Phase 2 (all views migrated to AmberTheme + DOSTypography), Phase 3 (legacy Color.swift removed)
- **Phosphor glow** matched to glucose alarm state
- **CRT scanline overlay** (optional)
- **UI overhaul** — restructured navigation, quick actions, CRT effects
- **AI food analysis** — photo analysis via Claude with full nutrition breakdown, HealthKit export
- **Insulin** — initial insulin stores, HealthKit export, Nightscout upload
- **Food logging MVP** — meal entries, chart markers, manual logging
- **HealthKit import** — nutrition, exercise, heart rate

---

## Pre-fork

Everything before 2026-02-28 is upstream [GlucoseDirect](https://github.com/creepymonster/GlucoseDirectApp) by Reimar Metzen — the foundational work on Libre 1/2/3 sensor connections, LibreLinkUp integration, Bubble transmitter support, calibration math, Nightscout upload, Apple Watch calendar export, HealthKit export, and the Redux-like architecture. DOSBTS inherits all of it under MIT.

See the [upstream repository](https://github.com/creepymonster/GlucoseDirectApp) for the pre-fork history.
