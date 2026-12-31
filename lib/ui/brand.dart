import 'package:material_ui/material_ui.dart';

import '../words.dart';

/// Cobalt for the app itself; coral only for what is worth money.
abstract final class Brand {
  static String get name => tr('زبونك', 'Zabonak');
  static const cobalt = Color(0xFF2447D8);
  static const night = Color(0xFF131E5C);
  static const coral = Color(0xFFFF6A3D);
  static const gradient = LinearGradient(
    begin: AlignmentDirectional.topStart,
    end: AlignmentDirectional.bottomEnd,
    colors: [cobalt, night],
  );

  static final privacy = Uri.parse(
    'https://github.com/mrebrahim/crmd/blob/claude/laughing-babbage-49y3kn/PRIVACY.md',
  );
}

/// White content on the brand's colours.
class BrandPanel extends StatelessWidget {
  const BrandPanel({super.key, required this.child, this.onTap});
  final Widget child;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Material(
    borderRadius: BorderRadius.circular(20),
    clipBehavior: Clip.antiAlias,
    child: Ink(
      decoration: const BoxDecoration(gradient: Brand.gradient),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: DefaultTextStyle.merge(
            style: const TextStyle(color: Colors.white),
            child: IconTheme.merge(
              data: const IconThemeData(color: Colors.white),
              child: child,
            ),
          ),
        ),
      ),
    ),
  );
}

class BrandMark extends StatelessWidget {
  const BrandMark({super.key});

  @override
  Widget build(BuildContext context) => Container(
    width: 52,
    height: 52,
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: .16),
      borderRadius: BorderRadius.circular(16),
    ),
    padding: const EdgeInsets.all(9),
    child: Image.asset('assets/brand/mark.png', excludeFromSemantics: true),
  );
}

/// One thing the user gets.
class Perk extends StatelessWidget {
  const Perk(this.text, {super.key, this.icon = Icons.check_circle_rounded});
  final String text;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: [
        Icon(icon, size: 20),
        const SizedBox(width: 10),
        Expanded(child: Text(text)),
      ],
    ),
  );
}
