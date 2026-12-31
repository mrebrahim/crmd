import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../platform/device.dart';
import '../words.dart';
import 'brand.dart';
import 'common.dart';
import 'tour.dart';
import 'video_page.dart';

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _signUp = false;
  bool _busy = false;
  bool _show = false;
  String? _message;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final email = _email.text.trim();
    final password = _password.text;
    if (!email.contains('@') || password.length < 6) {
      setState(
        () => _message = tr(
          'اكتب إيميل صح وكلمة سر 6 حروف أو أكتر',
          'Enter a valid email and a password of 6 characters or more',
        ),
      );
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    final auth = Supabase.instance.client.auth;
    String? message;
    try {
      if (_signUp) {
        final r = await auth.signUp(email: email, password: password);
        if (r.session == null) {
          message = tr(
            'بعتنالك إيميل تأكيد. دوس على اللينك اللي فيه، وارجع اعمل دخول.',
            "We've sent you a confirmation email. Open the link in it, "
                "then come back and sign in.",
          );
          _signUp = false;
        }
      } else {
        await auth.signInWithPassword(email: email, password: password);
      }
    } on AuthException catch (e) {
      message = switch (e.code) {
        'invalid_credentials' => tr(
          'الإيميل أو كلمة السر غلط',
          'Wrong email or password',
        ),
        'email_not_confirmed' => tr(
          'أكد الإيميل الأول من الرسالة اللي وصلتك',
          'Confirm your email first from the message we sent you',
        ),
        'user_already_exists' => tr(
          'الإيميل ده ليه حساب. اعمل دخول',
          'This email already has an account. Sign in',
        ),
        _ => e.message,
      };
    } catch (_) {
      message = tr(
        'مفيش اتصال. اتأكد من النت وجرب تاني',
        'No connection. Check your internet and try again',
      );
    }
    if (mounted) {
      setState(() {
        _busy = false;
        _message = message;
      });
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: AutofillGroup(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (!languageFixed)
                    const Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: LanguageButton(),
                    ),
                  BrandPanel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const BrandMark(),
                            const SizedBox(width: 12),
                            Text(
                              Brand.name,
                              style: const TextStyle(
                                fontSize: 26,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        Text(
                          tr(
                            'كل عملاءك في مكان واحد',
                            'All your customers in one place',
                          ),
                          style: Theme.of(context).textTheme.headlineSmall
                              ?.copyWith(
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                              ),
                        ),
                        const SizedBox(height: 8),
                        Perk(
                          tr(
                            'شاتات الواتساب بتتحول لعملاء لوحدها',
                            'WhatsApp chats turn into customers automatically',
                          ),
                        ),
                        Perk(
                          tr(
                            'تذكير بكل مكالمة ومتابعة في معادها',
                            'Reminders for every call and follow-up, on time',
                          ),
                        ),
                        Perk(
                          tr(
                            'مساعد ذكي يقترح الرد (مع Unlimited)',
                            'An AI assistant that suggests replies (with Unlimited)',
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),
                  TextField(
                    controller: _email,
                    keyboardType: TextInputType.emailAddress,
                    textDirection: TextDirection.ltr,
                    autofillHints: const [AutofillHints.email],
                    decoration: InputDecoration(
                      labelText: tr('الإيميل', 'Email'),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _password,
                    obscureText: !_show,
                    textDirection: TextDirection.ltr,
                    autofillHints: const [AutofillHints.password],
                    onSubmitted: (_) => _submit(),
                    decoration: InputDecoration(
                      labelText: tr('كلمة السر', 'Password'),
                      suffixIcon: IconButton(
                        tooltip: _show
                            ? tr('اخفي كلمة السر', 'Hide password')
                            : tr('اظهر كلمة السر', 'Show password'),
                        icon: Icon(
                          _show ? Icons.visibility_off : Icons.visibility,
                        ),
                        onPressed: () => setState(() => _show = !_show),
                      ),
                    ),
                  ),
                  if (_message != null) ...[
                    const SizedBox(height: 12),
                    Text(_message!),
                  ],
                  const SizedBox(height: 20),
                  FilledButton(
                    onPressed: _busy ? null : _submit,
                    child: Text(
                      _signUp
                          ? tr('ابدأ مجاناً', 'Start for free')
                          : tr('دخول', 'Sign in'),
                    ),
                  ),
                  TextButton(
                    onPressed: () => setState(() {
                      _signUp = !_signUp;
                      _message = null;
                    }),
                    child: Text(
                      _signUp
                          ? tr('عندي حساب، دخول', 'I have an account, sign in')
                          : tr(
                              'أول مرة؟ اعمل حساب',
                              'First time? Create an account',
                            ),
                    ),
                  ),
                  if (onDesktop)
                    TextButton.icon(
                      onPressed: () => openTour(context),
                      icon: const Icon(Icons.play_circle_outline),
                      label: Text(
                        tr(
                          'شوف البرنامج بيعمل إيه الأول',
                          'See what the app does first',
                        ),
                      ),
                    ),
                  if (onDesktop)
                    TextButton(
                      onPressed: () => openFilm(context),
                      child: Text(
                        tr(
                          'اتفرج على الفيديو (دقيقة)',
                          'Watch the video (1 minute)',
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
