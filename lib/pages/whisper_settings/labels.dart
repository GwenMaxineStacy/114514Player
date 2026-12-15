import 'package:PiliPlus/utils/app_language.dart';

// Keep the original server strings for routing and option comparisons.
String messageSettingLabel(String label) => trUi(label, switch (label) {
  '一键已读' => 'Mark all as read',
  '清空列表' => 'Clear list',
  '通讯录' => 'Contacts',
  '设置' => 'Settings',
  '消息设置' => 'Message settings',
  '私信设置' => 'Direct message settings',
  '消息屏蔽词' => 'Blocked words',
  '黑名单' => 'Blocked users',
  '回复我的' => 'Replies',
  '@我' || '@我的' => 'Mentions',
  '收到的赞' => 'Likes',
  '系统通知' => 'System notifications',
  '开启' => 'On',
  '关闭' => 'Off',
  '所有人' => 'Everyone',
  '我关注的人' => 'People I follow',
  _ => label,
});
