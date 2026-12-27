// dart format width=200

// ignore_for_file: constant_identifier_names

import 'package:flutter/material.dart' show IconData, Icons;

abstract final class CustomIcons {
  // Original glyphs are defined in tool/generate_custom_icon.py.
  static const _kFontFam = 'custom_icon';

  static const IconData ai_circle = Icons.auto_awesome_rounded;
  static const IconData dm_off = IconData(0xe801, fontFamily: _kFontFam);
  static const IconData dm_on = IconData(0xe802, fontFamily: _kFontFam);
  static const IconData dm_settings = IconData(0xe803, fontFamily: _kFontFam);
  static const IconData download = Icons.download_rounded;
  static const IconData flip_rotate_90 = IconData(
    0xe805,
    fontFamily: _kFontFam,
  );
  static const IconData folderDownloadOutline = IconData(
    0xe806,
    fontFamily: _kFontFam,
  );
  static const IconData history = Icons.history;
  static const IconData identifier_circle = IconData(
    0xe808,
    fontFamily: _kFontFam,
  );
  static const IconData live_reserve = Icons.event_available_outlined;
  static const IconData motion_photos_on = Icons.motion_photos_on;
  static const IconData motion_photos_on_outlined =
      Icons.motion_photos_on_outlined;
  static const IconData open_in_full_rotate_45 = IconData(
    0xe80c,
    fontFamily: _kFontFam,
  );
  static const IconData player_dm_tip_back = Icons.report_outlined;
  static const IconData player_dm_tip_copy = Icons.content_copy_rounded;
  static const IconData player_dm_tip_like = Icons.thumb_up_alt_outlined;
  static const IconData player_dm_tip_like_solid = Icons.thumb_up_alt;
  static const IconData player_dm_tip_recall = Icons.undo_rounded;
  static const IconData repeat_rounded_rotate_90 = Icons.sync_rounded;
  static const IconData replay_rounded = Icons.replay_rounded;
  static const IconData share_node = Icons.share_rounded;
  static const IconData shield_play_arrow = IconData(
    0xe815,
    fontFamily: _kFontFam,
  );
  static const IconData shield_published = IconData(
    0xe816,
    fontFamily: _kFontFam,
  );
  static const IconData shield_reply = IconData(0xe817, fontFamily: _kFontFam);
  static const IconData shopping_bag_not_interested = IconData(
    0xe818,
    fontFamily: _kFontFam,
  );
  static const IconData splitscreen_rotate_90 = IconData(
    0xe819,
    fontFamily: _kFontFam,
  );
  static const IconData star_favorite_line = Icons.star_outline_rounded;
  static const IconData star_favorite_solid = Icons.star_rounded;
  static const IconData subscriptions_outlined = Icons.subscriptions_outlined;
  static const IconData topic_tag = Icons.tag_rounded;
  static const IconData touch_app_rotate_270 = Icons.swipe_right_outlined;
  static const IconData view_headline_rotate_90 = Icons.view_column_outlined;
  static const IconData watch_later_outlined = Icons.watch_later_outlined;
}
