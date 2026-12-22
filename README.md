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
- `lib/ui/whatsapp_tab.dart`: WhatsApp Web inside the app, one linked session
  per sales account, with the open chat's customer below it
- `lib/whatsapp_page.dart`: the script that fits that page on a phone and reports
  the open chat's title and number. Look here first if WhatsApp changes its page
- `lib/reminders.dart`: notifications, scheduled on the device
- `lib/api.dart`: Supabase access
- `supabase/migrations`: database schema. Row level security limits every user
  to their own rows.

Outside the WhatsApp tab, the app only opens the customer's chat; pressing send stays with the user.
Messenger, Instagram and TikTok cannot receive text through a link, so the
message is copied for pasting.
