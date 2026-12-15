import 'package:PiliPlus/utils/app_language.dart';

String notificationContentType(String? type) => trUi(
  type ?? '内容',
  switch (type) {
    '视频' => 'video',
    '专栏' => 'article',
    '动态' => 'post',
    '评论' => 'comment',
    '回复' => 'reply',
    '弹幕' => 'danmaku',
    '相簿' => 'album',
    '笔记' => 'note',
    null || '' => 'content',
    _ => type,
  },
);
