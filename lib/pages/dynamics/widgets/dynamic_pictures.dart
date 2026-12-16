import 'package:PiliPlus/common/widgets/image_grid/image_grid_view.dart';
import 'package:PiliPlus/models/dynamics/result.dart' show OpusPicModel;

List<ImageModel> dynamicPictures(List<OpusPicModel>? pictures) {
  final images = <ImageModel>[];
  if (pictures == null) return images;
  for (final picture in pictures) {
    final url = picture.url?.trim();
    final source = url == null || url.isEmpty ? picture.src?.trim() : url;
    if (source == null || source.isEmpty) continue;
    images.add(
      ImageModel(
        width: picture.width,
        height: picture.height,
        url: source,
        liveUrl: picture.liveUrl,
      ),
    );
  }
  return images;
}
