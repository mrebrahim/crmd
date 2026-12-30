# زبونك (Zbonak)

`brand/` holds the logo; `node brand/build.js` draws every size of it.

تطبيق أندرويد (Flutter + Supabase) للسيلز في أي مجال: عملاء، مكالمات، رسايل، ومواعيد متابعة بإشعارات.

## Plans

Free covers one WhatsApp number. Unlimited ($29 a month or $300 a year) adds more
numbers, Facebook Pages and everything that uses AI. The database enforces it (`limit_accounts`,
`limit_pages`); `subscriptions` is only written by the server or an admin.

- Stripe: two payment links carry the user's id, and
  `supabase/functions/stripe-webhook` records what Stripe reports. Links and
  the InstaPay number are in `app_settings`, the signing secret in
  `server_secrets`
- InstaPay has no API: the user sends the transfer's reference and somebody in
  `admins` approves it in the app
- AI runs on one key, the owner's, set in the app by an admin and kept in
  `ai_settings`. `ai_start` turns away the free plan and whoever is past the
  monthly limit before `supabase/functions/assistant` asks anything
- `lib/billing.dart`, `lib/ui/plan_page.dart`: the app's side of it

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
- `lib/wa_hub.dart`: one linked WhatsApp Web session per sales account, running in
  a web view that is usually not on screen. Its chats become customers
- `assets/whatsapp/bridge.js`: the page's side of it, on top of
  [wa-js](https://github.com/wppconnect-team/wa-js) (Apache-2.0, bundled as is). If chats
  stop arriving after a WhatsApp update, try a newer wa-js first
- `lib/ui/chat_view.dart`: the chat as the app draws it
- `lib/chats.dart`: what a chat, a message and a linked line are, for every channel
- `lib/meta_hub.dart`: the user's Facebook Pages (Messenger and Instagram), asked
  for news every 45 seconds while the app is in front
- `supabase/functions/meta`: the only holder of the Pages' tokens; talks to the
  Graph API. Test with `node --test supabase/functions/meta/core.test.ts`
- `lib/quotes.dart`, `lib/quote_pdf.dart`, `lib/ui/quote_pages.dart`: quotations, from
  the list of items to the PDF. To look at one, run
  `QUOTES=/some/folder flutter test test/quotes_test.dart`
- `lib/recorder.dart`: voice notes recorded in the app
- `lib/ui/templates.dart`: ready-made messages; their files are in the private
  `templates` storage bucket
- `lib/ui/whatsapp_tab.dart`: linking. `lib/qr_server.dart` shows the QR code on a
  laptop in the same Wi-Fi, since a phone cannot scan itself
- `lib/whatsapp_page.dart`: the script that fits that page on a phone and reads
  the linking code
- `lib/reminders.dart`: notifications, scheduled on the device
- `lib/api.dart`: Supabase access
- `supabase/migrations`: database schema. Row level security limits every user
  to their own rows.

WhatsApp messages leave only when the user presses send. They go through a linked
WhatsApp Web session, which WhatsApp does not officially support.
Messenger and Instagram go through Meta's official API with a token from the
user's own Meta app; replies are limited to 24 hours after the customer wrote.
Outside a linked line, Messenger, Instagram and TikTok cannot receive text through
a link, so the message is copied for pasting.

## Desktop (Windows), in progress

The same app, on the branch `claude/desktop-windows`. What a system has to do for the app is in `lib/platform/`, one file per system.

- WhatsApp Web runs in WebView2 through `webview_win_floating`, which has the interface of `webview_flutter`, so `bridge.js` and `wa_page.dart` are the same on both. Each number has a WebView2 profile of its own, in `%LOCALAPPDATA%\Zabonak\Zabonak\pages`. That window floats above what Flutter draws, so a page out of sight is kept beside the app's window and never under it.
- A computer shows the menu, the list, the chat and the customer side by side (`_window` in `lib/ui/home.dart`); `lib/desk.dart` knows who is open. It copies numbers instead of calling, and leaves an automatic follow-up whose files are on the phone to the phone.
- Nobody is asked to link WhatsApp before knowing what for: `lib/ui/welcome.dart`, then the tour (`lib/ui/tour.dart`), which is the app itself on a business that lives in memory only (`lib/sample.dart`). `lib/guide.dart` remembers what was explained.
- Not there yet: Windows notifications, the icon next to the clock, starting with Windows.
- `.github/workflows/windows.yml` runs the checks, asks the real WhatsApp page for its linking code, builds the installer, and installs, closes, reopens and updates it.
- `Zabonak`, `AppId` in `windows/installer/setup.iss` and the folder above must not change: they are how a new version finds the old one and its data.
