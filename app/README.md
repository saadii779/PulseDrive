# PulseDrive app

Flutter Android app, rebuilt from an empty project in December 2026.

**Built:** login (Supabase Auth), adapter connection, live readings, trip recording,
graphs, CSV export, and learning each car's normal (Health tab). Tested against a fake
adapter and generated drives only, not on a phone or a car.
**Not built:** code meanings and cloud backup. Fault detection and alerts are FYP-II. Until a car is
added, the screens show `lib/data/sample_data.dart` and say so.

No adapter? Connect, then choose **Simulated car**. To see learning without a week of
driving: Profile, My cars, **Try a demo car**, then Health, **Drive one more day**. Phone test steps:
`docs/PHONE_TEST_CONNECTION.md`.

```powershell
flutter pub get
flutter analyze
flutter test
flutter run --dart-define-from-file=supabase.json
```

## Next to the old app

The application ID is `com.pulsedrive.app` and the launcher name is "PulseDrive New".
The previous app is `com.pulsedrive.pulsedrive`, so both can be installed and the
trips recorded in the old one stay on the phone.

## Login keys

Copy `supabase.example.json` to `supabase.json` and fill in the project URL and the
publishable key. Git ignores `supabase.json`; never commit it. Without the file the
app still runs, but it skips login.

Login needs these settings in the Supabase dashboard:

- **Confirm email off** (Authentication, Sign In / Providers, Email): register logs
  in at once. Nothing proves that the person owns the email address.
- **Confirm email on:** needs custom SMTP and the `{{ .Token }}` templates in
  `docs/superpowers/specs/2026-12-18-step5d-login-design.md`. Supabase's own mail
  service writes only to the project's team and its templates send a link, not a code.
- **Password reset** always needs the custom SMTP and the templates.

## Screenshots

To redraw the review screenshots:
`flutter test test/screens/screenshots_test.dart --update-goldens --dart-define=SCREENSHOTS=true`

## Credit

The look and flow follow AutoPulseAI (github.com/Arslan30000/autoPulse-mobile).
Files adapted from it say so in their header, and `docs/REUSE_FROM_AUTOPULSEAI.md`
lists them.
