# Sales CRM

تطبيق أندرويد (Flutter + Supabase) للسيلز: عملاء، مكالمات، رسايل، ومواعيد متابعة بإشعارات.

## Build

Codemagic runs `codemagic.yaml` on every push to `main` and produces
`app-release.apk`. It needs one Android keystore uploaded with the reference
name `crm_keystore`. Keep that keystore safe and out of this repository:
without it, a new APK cannot update the installed app.

## Develop

    flutter pub get
    flutter test
    flutter run -d chrome -t test/demo.dart   # sample data, no login

- `lib/store.dart`: all app state and every change to it
- `lib/channels.dart`: calling and opening WhatsApp, Messenger, Instagram, TikTok
- `lib/reminders.dart`: notifications, scheduled on the device
- `lib/api.dart`: Supabase access
- `supabase/migrations`: database schema. Row level security limits every user
  to their own rows.

The app only opens the customer's chat; pressing send stays with the user.
Messenger, Instagram and TikTok cannot receive text through a link, so the
message is copied for pasting.
