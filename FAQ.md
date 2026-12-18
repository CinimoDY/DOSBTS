# FAQ

DOSBTS is a fork of [GlucoseDirect](https://github.com/creepymonster/GlucoseDirectApp) by Reimar Metzen. Parts of this page come from the [upstream FAQ](https://github.com/creepymonster/GlucoseDirect/blob/main/FAQ.md), updated for the current DOSBTS screens.

## Can I use DOSBTS for treatment decisions?

No. DOSBTS is experimental and not a medical device. Verify treatment decisions with your CGM manufacturer's reader and your healthcare provider. Insulin on board, Ratio Lab and the AI features are for reference only.

## How do I get the app?

Join the open [TestFlight beta](https://testflight.apple.com/join/dADnVfyG). You need an iPhone on iOS 26 or later. To build it yourself, see the [README](README.md).

## Which sensors work?

| Sensor | How it connects |
|:---|:---|
| Libre 2 EU | Directly over Bluetooth after an NFC scan, or through a Bubble transmitter |
| Libre 3 | Through Abbott's Libre 3 app and your LibreView account, see [below](#libre-3-connection-problems-no-data-or-missing-patient-id) |
| Libre 1, Libre US 14 day | Through a Bubble transmitter. Without one, you only get the readings from each NFC scan |

Other Libre sensors, such as Libre 2 US and Libre 2 CA, are recognised but not supported.

Choose between "Without transmitter" and "Bubble transmitter" in Settings > Sensor & Connection > "Transmitter".

## How do I connect a sensor?

Start a new sensor with Abbott's app first. Then, in DOSBTS:

1. Go to Settings > Sensor & Connection > Sensor details.
2. Without a transmitter, tap "Scan sensor" and hold the top edge of your iPhone close to the sensor. With a Bubble, tap "Find transmitter".
3. If it doesn't connect by itself, tap "Connect sensor" or "Connect transmitter".

When a known sensor is disconnected, you can also tap CONNECT on the Overview. "Connect (BLE)" reconnects to the same sensor. "Scan Sensor (NFC)" is for a new sensor.

## DOSBTS keeps losing the connection to the sensor

With a Libre 2, check whether another app, such as LibreLink, is using Bluetooth and taking over the connection. Open the iOS Settings app, find that app and turn off Bluetooth for it. That app's own glucose alarms will stop working, so check that the DOSBTS alarms are set up first.

Don't do this for the Libre 3 app. DOSBTS needs its connection to the sensor.

If the Overview shows CONNECTION ERROR, the details are in Settings > Sensor & Connection > Sensor details. You can scan or reconnect there too.

## Can I turn off the notification for every reading but keep the alarms?

Yes. Go to Settings > Glucose & Display and turn off "Normal glucose notification". Leave "Alarm glucose notification" on. Alarm limits and sounds are under Settings > Alarms & Alerts.

The number on the app icon comes from these notifications, so it goes away while your glucose is in range.

## How do I see glucose on the Apple Watch?

There is no Watch app yet. You can use a calendar instead:

1. Create a new calendar in the Apple Calendar app, for example "DOSBTS".
2. In DOSBTS, go to Settings > Integrations > Apple Health & Calendar.
3. Turn on "Export to Apple Calendar" and pick that calendar under "Selected calendar".
4. On the Apple Watch, add the Calendar complication "Your Schedule" to your watch face.

## Libre 3 connection problems ("No data" or "Missing patient id")

DOSBTS gets Libre 3 readings from LibreLinkUp, Abbott's sharing service. The Libre 3 app has to stay installed and connected to the sensor on the same iPhone, and you need an internet connection.

First, connect the Libre 3 app to LibreLinkUp ([upstream video](https://youtube.com/shorts/Ljj-eQ4Jl30)):

1. In the Libre 3 app, go to "Connected Apps" > "LibreLinkUp" > "Manage" > "Add Connection" and enter your LibreView account.
2. Log in to the LibreLinkUp app with your LibreView account.
3. Accept the notice that data is shared with you. Wait until LibreLinkUp shows readings before you go on.

Then connect the sensor in DOSBTS ([upstream video](https://youtube.com/shorts/Xn5jM2rJcb0), recorded in GlucoseDirect, so the screens look different):

1. Go to Settings > Sensor & Connection > Sensor details and tap "Scan sensor". A Libre 3 scan can take 5 to 8 seconds. Hold the phone still until it finishes.
2. Check that "Sensor type" on the same screen says Libre 3.
3. Go back to Sensor & Connection. Under "Connection settings", enter the email and password you use for LibreLinkUp.
4. Open Sensor details again and tap "Connect sensor". Readings should appear after a short time.
