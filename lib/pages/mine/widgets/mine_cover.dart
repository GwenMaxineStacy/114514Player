import 'package:PiliPlus/common/widgets/image/network_img_layer.dart';
import 'package:PiliPlus/utils/tv.dart';
import 'package:material_ui/material_ui.dart';

class MineCover extends StatelessWidget {
  const MineCover({super.key, required this.src});

  final String? src;

  @override
  Widget build(BuildContext context) {
    if (!isTelevision) {
      return NetworkImgLayer(src: src, width: 180, height: 110);
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        return NetworkImgLayer(src: src, width: width, height: width * 9 / 16);
      },
    );
  }
}
