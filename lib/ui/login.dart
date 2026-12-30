import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../platform/device.dart';
import 'brand.dart';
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
      setState(() => _message = 'اكتب إيميل صح وكلمة سر 6 حروف أو أكتر');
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
          message =
              'بعتنالك إيميل تأكيد. دوس على اللينك اللي فيه، وارجع اعمل دخول.';
          _signUp = false;
        }
      } else {
        await auth.signInWithPassword(email: email, password: password);
      }
    } on AuthException catch (e) {
      message = switch (e.code) {
        'invalid_credentials' => 'الإيميل أو كلمة السر غلط',
        'email_not_confirmed' => 'أكد الإيميل الأول من الرسالة اللي وصلتك',
        'user_already_exists' => 'الإيميل ده ليه حساب. اعمل دخول',
        _ => e.message,
      };
    } catch (_) {
      message = 'مفيش اتصال. اتأكد من النت وجرب تاني';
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
                  BrandPanel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Row(
                          children: [
                            BrandMark(),
                            SizedBox(width: 12),
                            Text(
                              Brand.name,
                              style: TextStyle(
                                fontSize: 26,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        Text(
                          'كل عملاءك في مكان واحد',
                          style: Theme.of(context).textTheme.headlineSmall
                              ?.copyWith(
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                              ),
                        ),
                        const SizedBox(height: 8),
                        const Perk('شاتات الواتساب بتتحول لعملاء لوحدها'),
                        const Perk('تذكير بكل مكالمة ومتابعة في معادها'),
                        const Perk('مساعد ذكي يقترح الرد (مع Unlimited)'),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),
                  TextField(
                    controller: _email,
                    keyboardType: TextInputType.emailAddress,
                    textDirection: TextDirection.ltr,
                    autofillHints: const [AutofillHints.email],
                    decoration: const InputDecoration(labelText: 'الإيميل'),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _password,
                    obscureText: !_show,
                    textDirection: TextDirection.ltr,
                    autofillHints: const [AutofillHints.password],
                    onSubmitted: (_) => _submit(),
                    decoration: InputDecoration(
                      labelText: 'كلمة السر',
                      suffixIcon: IconButton(
                        tooltip: _show ? 'اخفي كلمة السر' : 'اظهر كلمة السر',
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
                    child: Text(_signUp ? 'ابدأ مجاناً' : 'دخول'),
                  ),
                  TextButton(
                    onPressed: () => setState(() {
                      _signUp = !_signUp;
                      _message = null;
                    }),
                    child: Text(
                      _signUp ? 'عندي حساب، دخول' : 'أول مرة؟ اعمل حساب',
                    ),
                  ),
                  if (onDesktop)
                    TextButton.icon(
                      onPressed: () => openTour(context),
                      icon: const Icon(Icons.play_circle_outline),
                      label: const Text('شوف البرنامج بيعمل إيه الأول'),
                    ),
                  if (onDesktop)
                    TextButton(
                      onPressed: () => openFilm(context),
                      child: const Text('اتفرج على الفيديو (دقيقة)'),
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
