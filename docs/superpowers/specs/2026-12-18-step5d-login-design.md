# Step 5d, part 1: login (E10-US1, E10-US5)

## Decision
Supabase Auth only, email + password. No Firebase. (APP_STATUS listed Firebase Auth as the decision; the report says Supabase. Saad approved creating the Supabase project on 18 Dec, so the report is now right and APP_STATUS is corrected.)

Supabase project: `pulsedrive`, ref `ypjxttthknhztktkuswi`, region ap-south-1 (Mumbai), free tier.

## How it works
- `AuthService` (lib/services/auth) is the only thing screens talk to. `SupabaseAuthService` is the real one, `DisabledAuthService` is used when the build has no keys, `FakeAuthService` (test/support) is used in tests.
- `AuthGate` (features/auth) shows the login screen when accounts are on and nobody is logged in, otherwise `HomeShell`.
- Sign-up and password reset use a **6-digit code from the email**, not a link, so the app needs no deep link.
- Supabase keeps the session on the phone. After the first login the app opens without internet. Logging out uses local scope so it works offline.
- Logging out leaves cars and trips on the phone. They are not linked to the account until sync (part 2).

## Keys
`flutter run --dart-define-from-file=supabase.json` (also for `flutter build apk`). `app/supabase.json` is git-ignored; `app/supabase.example.json` shows the format. The key is the **publishable** key, which is meant to ship inside apps; the secret key must never be in the app or the repo.

Without the file the app runs with accounts switched off and More shows "Account: Not set up in this build".

## Supabase dashboard settings (Saad, one time)
Authentication > Emails > Templates. In **Confirm signup** and **Reset password**, put the code in the body:

```html
<h2>PulseDrive code</h2>
<p>Your code is <strong>{{ .Token }}</strong>. It expires in 1 hour.</p>
```

Built-in Supabase email sends only a few emails per hour. Enough for testing; for a demo with many sign-ups add custom SMTP or switch off "Confirm email".

## Not in this part
- US2 sync (owner_id on cars/trips, upload, restore on a second phone)
- E11-US5 idle timeout
- Roles (mechanic) from E8
- Another account logging in on the same phone currently sees the previous account's trips. Fixed by owner_id in part 2.

## Tests
`test/auth/auth_ui_test.dart` (TC1 sign-up + code, TC2 wrong password, US5-TC1 reset, offline error, unconfirmed account, saved session, no keys) and `test/auth/supabase_errors_test.dart` (error messages, form rules). Not tested: the real Supabase server and a real phone.
