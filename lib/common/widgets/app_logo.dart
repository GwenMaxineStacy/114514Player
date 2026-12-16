import 'package:PiliPlus/common/assets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart' show SvgPicture;

class AppLogo extends StatelessWidget {
  const AppLogo({super.key, required this.size});

  final double size;

  @override
  Widget build(BuildContext context) {
    final surface = Theme.of(context).colorScheme.surface;
    final dark = ThemeData.estimateBrightnessForColor(surface) == Brightness.dark;
    return SvgPicture.asset(
      Assets.logo,
      width: size,
      height: size,
      colorFilter: ColorFilter.mode(
        dark ? Colors.white : Colors.black,
        BlendMode.srcIn,
      ),
      excludeFromSemantics: true,
    );
  }
}
