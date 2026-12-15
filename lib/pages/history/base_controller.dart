import 'package:PiliPlus/http/user.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/app_language.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

class HistoryBaseController extends GetxController {
  RxBool pauseStatus = false.obs;

  RxBool enableMultiSelect = false.obs;
  RxInt checkedCount = 0.obs;

  final account = Accounts.history;

  // 清空观看历史
  void onClearHistory(BuildContext context, VoidCallback onSuccess) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(trUi('提示', 'Confirm')),
        content: Text(trUi('啊叻？你要清空历史记录功能吗？', 'Clear your watch history?')),
        actions: [
          TextButton(
            onPressed: Get.back,
            child: Text(
              trUi('取消', 'Cancel'),
              style: TextStyle(color: Theme.of(context).colorScheme.outline),
            ),
          ),
          TextButton(
            onPressed: () async {
              Get.back();
              SmartDialog.showLoading(msg: trUi('请求中', 'Processing…'));
              final res = await UserHttp.clearHistory(account: account);
              SmartDialog.dismiss();
              if (res.isSuccess) {
                SmartDialog.showToast(trUi('清空观看历史', 'Watch history cleared'));
                onSuccess();
              } else {
                res.toast();
              }
            },
            child: Text(trUi('确认清空', 'Clear history')),
          ),
        ],
      ),
    );
  }

  // 暂停观看历史
  void onPauseHistory(BuildContext context) {
    final pauseStatus = !this.pauseStatus.value;
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(trUi('提示', 'Confirm')),
        content: Text(
          pauseStatus
              ? trUi('啊叻？你要暂停历史记录功能吗？', 'Pause watch history?')
              : trUi('啊叻？要恢复历史记录功能吗？', 'Resume watch history?'),
        ),
        actions: [
          TextButton(
            onPressed: Get.back,
            child: Text(
              trUi('取消', 'Cancel'),
              style: TextStyle(color: Theme.of(context).colorScheme.outline),
            ),
          ),
          TextButton(
            onPressed: () async {
              SmartDialog.showLoading(msg: trUi('请求中', 'Processing…'));
              final res = await UserHttp.pauseHistory(
                pauseStatus,
                account: account,
              );
              SmartDialog.dismiss();
              if (res.isSuccess) {
                SmartDialog.showToast(
                  pauseStatus
                      ? trUi('暂停观看历史', 'Watch history paused')
                      : trUi('恢复观看历史', 'Watch history resumed'),
                );
                this.pauseStatus.value = pauseStatus;
                GStorage.localCache.put(
                  LocalCacheKey.historyPause,
                  pauseStatus,
                );
              } else {
                res.toast();
              }
              Get.back();
            },
            child: Text(
              pauseStatus ? trUi('确认暂停', 'Pause') : trUi('确认恢复', 'Resume'),
            ),
          ),
        ],
      ),
    );
  }
}
