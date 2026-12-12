import 'package:PiliPlus/models/search/search_esports.dart';
import 'package:PiliPlus/pages/match_info/widgets/match_info_item.dart';
import 'package:PiliPlus/utils/tv.dart' show isTelevision;
import 'package:get/get_core/src/get_main.dart';
import 'package:get/get_navigation/src/extension_navigation.dart';
import 'package:material_ui/material_ui.dart';

class SearchEsportsItem extends StatelessWidget {
  const SearchEsportsItem({
    super.key,
    required this.item,
  });

  final SearchEsports item;

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    final contest = item.contest.first;
    void openMatch() =>
        Get.toNamed('/matchInfo', parameters: {'cid': contest.id.toString()});
    final child = buildContestItem(colorScheme, contest);
    return Padding(
      padding: const .symmetric(vertical: 5),
      child: Center(
        child: isTelevision
            ? InkWell(onTap: openMatch, child: child)
            : GestureDetector(
                behavior: .opaque,
                onTap: openMatch,
                child: child,
              ),
      ),
    );
  }
}
