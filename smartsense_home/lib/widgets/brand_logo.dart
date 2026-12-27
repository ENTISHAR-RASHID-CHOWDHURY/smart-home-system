import 'package:material_ui/material_ui.dart';

import '../core/constants/app_constants.dart';
import '../core/theme/app_colors.dart';

class BrandLogo extends StatelessWidget {
  const BrandLogo({this.size = 88, super.key});

  final double size;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(size * 0.22),
      child: Image.asset(
        'assets/brand/my_home_logo.png',
        width: size,
        height: size,
        fit: BoxFit.cover,
      ),
    );
  }
}

class BrandHeader extends StatelessWidget {
  const BrandHeader({this.subtitle, this.logoSize = 84, super.key});

  final String? subtitle;
  final double logoSize;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        BrandLogo(size: logoSize),
        const SizedBox(height: 16),
        Text(
          AppConstants.appName,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.headlineMedium,
        ),
        if (subtitle != null) ...[
          const SizedBox(height: 6),
          Text(
            subtitle!,
            textAlign: TextAlign.center,
            style: const TextStyle(color: AppColors.textMuted, height: 1.35),
          ),
        ],
      ],
    );
  }
}
