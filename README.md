# Remindify

A reminders app where your day is a sky. Reminders sit along the sun's path, and dragging the sun to a time puts a reminder there. The whole app moves with it, from dawn through noon and dusk to a night with stars.

Built with Flutter. Made for iPhone first; Android has everything except place reminders.

**[Try it in your browser](https://remindify-sky.vercel.app)**, no account needed.

[![Remindify film](docs/preview.webp)](https://dhrruvmistry.github.io/remindify/)

**[Watch the full film with sound](https://dhrruvmistry.github.io/remindify/)** (42 seconds)

<p>
  <img src="docs/day.png" width="19%" alt="The day view in the afternoon">
  <img src="docs/dusk.png" width="19%" alt="The same day at dusk">
  <img src="docs/night.png" width="19%" alt="The same day at night">
  <img src="docs/new.png" width="19%" alt="Typing a new reminder">
  <img src="docs/place.png" width="19%" alt="Choosing a place on the map">
</p>

## What it does

- **Type or say it.** "Call mum tomorrow at 6pm every week #family" sets the day, time, repeat and list. The words it understood are underlined as you type.
- **Drag the sun.** Five-minute steps you can feel, with a firmer tap on each hour.
- **Notifications with buttons.** Done, Snooze and Tomorrow work from the lock screen without opening the app.
- **Repeats.** Every few hours, days, chosen weekdays, months or years. A reminder on the 31st survives February.
- **Places.** Be reminded when you arrive somewhere or leave it.
- **Until it's done.** For things that matter, it rings again every five minutes.
- **Steps, notes, lists, search and a calendar.**
- **A morning summary** of the day ahead.
- **What you've finished**, by hour and over the last 18 weeks.
- **Works offline with no account.** Signing in is optional and keeps phones in step.

## How it works

| Part | Where | Notes |
| --- | --- | --- |
| Reading sentences | `lib/logic/parser.dart` | Plain Dart, no network. Words such as "sun" and "may" are left alone unless they are clearly dates. |
| Repeats | `lib/model/reminder.dart` | Works in clock time, so 7:00 stays 7:00 when the clocks change. |
| Choosing notifications | `lib/logic/plan.dart` | An iPhone holds 64 waiting notifications and silently drops the rest. This picks the nearest ones and gives every reminder one before any gets a second. |
| Saving | `lib/data/store.dart` | On a phone, one file, written beside the old one and swapped, so a crash can't leave half a file. |
| Lock-screen buttons | `lib/data/alerts_phone.dart` | If the app is running it makes the change itself. If not, a background task does. |
| Accounts | `lib/data/cloud.dart` | Firebase. The newest version of each reminder wins, and deletions travel too. |
| Places and maps | `ios/Runner/AppDelegate.swift` | Apple's own search, maps and location notifications. |
| The sky | `lib/ui/sky.dart` | One painter, drawn from the hour of the day. |

## Run it

You need Flutter 3.35 or later and Xcode.

```sh
flutter pub get
cd ios && pod install && cd ..
flutter run
```

For the web version, run `flutter run -d chrome`. `./deploy-web.sh` publishes it to Vercel.

On your own iPhone, open `ios/Runner.xcworkspace`, choose your team under Signing & Capabilities, then run with `flutter run --release`.

## The web version

The same app, with three phone parts swapped out: `lib/data/file_web.dart` saves in the browser's storage, `lib/data/alerts_web.dart` shows the notifications, and `web/index.html` draws the phone around it on a wide screen.

A web page can't leave notifications waiting, so reminders ring only while the page is open. Place reminders and lock-screen buttons are only in the phone app.

## Accounts

Backup uses Firebase. `firestore.rules` lets each person read and write only their own reminders. To use a Firebase project of your own, change `lib/data/firebase_options.dart` and `.firebaserc`, turn on email sign-in, then run `firebase deploy --only firestore`.

## Tests

```sh
flutter test
```

They cover the sentence reader, repeats, choosing notifications, saving, the lock-screen buttons, syncing, and the main screens.

The typeface is Schibsted Grotesk, under the SIL Open Font License (`assets/fonts/OFL.txt`).
