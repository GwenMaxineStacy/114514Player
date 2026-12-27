// ignore_for_file: library_private_types_in_public_api

/*
 * This file is part of PiliPlus
 *
 * PiliPlus is free software: you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation, either version 3 of the License, or
 * (at your option) any later version.
 *
 * PiliPlus is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with PiliPlus.  If not, see <https://www.gnu.org/licenses/>.
 */

import 'dart:math' as math;

import 'package:PiliPlus/common/widgets/appbar/appbar.dart';
import 'package:PiliPlus/common/widgets/tv_focus.dart';
import 'package:PiliPlus/common/widgets/tv_tab_rail.dart';
import 'package:PiliPlus/common/widgets/slotted_layout_helper.dart';
import 'package:PiliPlus/utils/tv.dart';
import 'package:flutter/rendering.dart' show ChildLayoutHelper;
import 'package:flutter/services.dart' show KeyDownEvent;
import 'package:material_ui/material_ui.dart';

class SimpleScaffold extends StatelessWidget {
  const SimpleScaffold({
    super.key,
    this.backgroundColor,
    this.fab,
    this.appBar,
    this.extendBodyBehindAppBar = false,
    required this.body,
  });

  final Color? backgroundColor;
  final Widget? fab;
  final Widget? appBar;
  final Widget body;
  final bool extendBodyBehindAppBar;

  @override
  Widget build(BuildContext context) {
    final bar = appBar;
    if (isTelevision && (bar is AppBar || bar is MultiSelectAppBarWidget)) {
      final resolved = bar is MultiSelectAppBarWidget
          ? bar.resolve(context)
          : bar as AppBar;
      return Material(
        color: backgroundColor,
        child: _TvPage(bar: resolved, fab: fab, body: body),
      );
    }
    return Material(
      color: backgroundColor,
      child: ScaffoldLayout(
        fab: fab,
        appBar: appBar,
        body: body,
        extendBodyBehindAppBar: extendBodyBehindAppBar,
      ),
    );
  }
}

class TvReadOnlyHeader extends StatelessWidget {
  const TvReadOnlyHeader({super.key, required this.title, required this.body});

  final Widget title;
  final Widget body;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      ExcludeFocus(
        child: IgnorePointer(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
            child: DefaultTextStyle(
              style: Theme.of(context).textTheme.titleMedium!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              child: title,
            ),
          ),
        ),
      ),
      const Divider(height: 1),
      Expanded(child: body),
    ],
  );
}

class _TvPage extends StatefulWidget {
  const _TvPage({required this.bar, required this.fab, required this.body});
  final AppBar bar;
  final Widget? fab;
  final Widget body;

  @override
  State<_TvPage> createState() => _TvPageState();
}

class _TvPageState extends State<_TvPage> {
  final _anchor = GlobalKey();

  Future<void> _showMenu(PopupMenuButton menu) async {
    final anchor = _anchor.currentContext!.findRenderObject()! as RenderBox;
    final overlay =
        Overlay.of(context).context.findRenderObject()! as RenderBox;
    final entries = menu.itemBuilder(context);
    if (entries.isEmpty) return;
    final value = await showMenu(
      context: context,
      requestFocus: true,
      position: RelativeRect.fromRect(
        anchor.localToGlobal(Offset.zero, ancestor: overlay) & anchor.size,
        Offset.zero & overlay.size,
      ),
      initialValue: menu.initialValue,
      items: entries,
    );
    if (!mounted) return;
    if (value == null) {
      menu.onCanceled?.call();
    } else {
      menu.onSelected?.call(value);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bar = widget.bar;
    final actions = bar.actions ?? const <Widget>[];
    final menu = actions
        .whereType<PopupMenuButton>()
        .where(
          (button) =>
              button.child == null && button.icon == null && button.enabled,
        )
        .firstOrNull;
    final title = bar.title;
    final compact =
        (bar.leading == null || bar.leading is BackButton) &&
        (title == null || title is Text) &&
        bar.bottom == null &&
        widget.fab == null &&
        actions.every(
          (action) =>
              identical(action, menu) ||
              (action is SizedBox && action.child == null),
        );
    final page = compact
        ? KeyedSubtree(
            key: _anchor,
            child: title == null
                ? widget.body
                : TvReadOnlyHeader(title: title, body: widget.body),
          )
        : Row(
            children: [
              Container(
                key: _anchor,
                color: ColorScheme.of(context).surfaceContainerLow,
                width: title is TextField ? 210 : 112,
                child: TvRailColumn(
                  child: ListView(
                    primary: false,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 8,
                    ),
                    children: [
                      if (bar.leading != null && bar.leading is! BackButton)
                        bar.leading!,
                      if (title != null)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          child: DefaultTextStyle(
                            style: Theme.of(context).textTheme.titleSmall!,
                            textAlign: TextAlign.center,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            child: title,
                          ),
                        ),
                      ?bar.bottom,
                      for (final action in actions)
                        if (!identical(action, menu)) action,
                      ?widget.fab,
                    ],
                  ),
                ),
              ),
              Expanded(child: widget.body),
            ],
          );
    return menu == null
        ? page
        : TvContextMenu(openMenu: () => _showMenu(menu), child: page);
  }
}

class PageTabs extends StatelessWidget {
  const PageTabs({
    super.key,
    required this.children,
    this.firstField,
    this.tvTrailing,
    this.crossAxisAlignment = CrossAxisAlignment.center,
  });

  final List<Widget> children;
  final FocusNode? Function(int)? firstField;
  final Widget? tvTrailing;
  final CrossAxisAlignment crossAxisAlignment;

  @override
  Widget build(BuildContext context) {
    if (!isTelevision) {
      return Column(crossAxisAlignment: crossAxisAlignment, children: children);
    }
    final tabs = children.whereType<TabBar>().single;
    final controller = tabs.controller ?? DefaultTabController.of(context);
    return Row(
      children: [
        Container(
          width: 106,
          color: ColorScheme.of(context).surfaceContainerLow,
          child: TvRailColumn(
            tabs: true,
            child: Focus(
              canRequestFocus: false,
              onKeyEvent: (_, event) {
                if (event.logicalKey != .arrowRight) return .ignored;
                final field = firstField?.call(controller.index);
                if (field?.context == null) return .ignored;
                if (event is KeyDownEvent) field!.requestFocus();
                return .handled;
              },
              child: ListenableBuilder(
                listenable: controller,
                builder: (context, _) => ListView(
                  primary: false,
                  padding: const EdgeInsets.all(6),
                  children: [
                    for (final (index, tab) in tabs.tabs.indexed)
                      Semantics(
                        selected: controller.index == index,
                        child: TextButton(
                          style: tvRailButtonStyle(
                            context,
                            selected: controller.index == index,
                          ),
                          onPressed: () {
                            controller.animateTo(index);
                            tabs.onTap?.call(index);
                          },
                          child: tab,
                        ),
                      ),
                    ?tvTrailing,
                  ],
                ),
              ),
            ),
          ),
        ),
        Expanded(
          child: TvRailColumn(
            child: Column(
              crossAxisAlignment: crossAxisAlignment,
              children: children.where((child) => child != tabs).toList(),
            ),
          ),
        ),
      ],
    );
  }
}

enum ScaffoldType { fab, appBar, body }

class ScaffoldLayout
    extends SlottedMultiChildRenderObjectWidget<ScaffoldType, RenderBox> {
  const ScaffoldLayout({
    super.key,
    this.fab,
    this.appBar,
    this.extendBodyBehindAppBar = false,
    required this.body,
  });

  final Widget? fab;
  final Widget? appBar;
  final Widget body;
  final bool extendBodyBehindAppBar;

  @override
  Iterable<ScaffoldType> get slots => ScaffoldType.values;

  @override
  Widget? childForSlot(slot) => switch (slot) {
    .fab => fab,
    .appBar => appBar,
    .body => body,
  };

  @override
  _RenderScaffoldLayout createRenderObject(BuildContext context) {
    return _RenderScaffoldLayout(
      extendBodyBehindAppBar: extendBodyBehindAppBar,
    );
  }

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderScaffoldLayout renderObject,
  ) {
    renderObject.extendBodyBehindAppBar = extendBodyBehindAppBar;
  }
}

class _RenderScaffoldLayout extends RenderBox
    with
        SlottedContainerRenderObjectMixin<ScaffoldType, RenderBox>,
        SlottedLayoutMixin {
  RenderBox? get fab => childForSlot(.fab);
  RenderBox? get appBar => childForSlot(.appBar);
  RenderBox get body => childForSlot(.body)!;

  _RenderScaffoldLayout({
    required this._extendBodyBehindAppBar,
  });

  bool _extendBodyBehindAppBar;
  set extendBodyBehindAppBar(bool value) {
    if (_extendBodyBehindAppBar == value) return;
    _extendBodyBehindAppBar = value;
    markNeedsLayout();
  }

  @override
  Iterable<ScaffoldType> get slots => ScaffoldType.values;

  @override
  void performLayout() {
    final constraints = this.constraints;
    size = constraints.biggest;

    final Offset bodyOffset;
    final BoxConstraints bodyConstraints;

    final appBar = this.appBar;
    if (appBar != null) {
      final appBarHeight = ChildLayoutHelper.layoutChild(
        appBar,
        BoxConstraints.tightFor(width: constraints.maxWidth),
      ).height;
      setOffset(appBar, .zero);

      if (_extendBodyBehindAppBar) {
        bodyOffset = .zero;
        bodyConstraints = constraints;
      } else {
        bodyOffset = Offset(0, appBarHeight);
        bodyConstraints = BoxConstraints.tightFor(
          width: constraints.maxWidth,
          height: math.max(constraints.maxHeight - appBarHeight, 0.0),
        );
      }
    } else {
      bodyOffset = .zero;
      bodyConstraints = constraints;
    }

    final body = this.body..layout(bodyConstraints);
    setOffset(body, bodyOffset);

    final fab = this.fab;
    if (fab != null) {
      final fabSize = ChildLayoutHelper.layoutChild(fab, constraints.loosen());
      setOffset(
        fab,
        Offset(
          constraints.maxWidth - fabSize.width,
          constraints.maxHeight - fabSize.height,
        ),
      );
    }
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    void doPaint(RenderBox? child) {
      if (child != null) {
        context.paintChild(child, getOffset(child) + offset);
      }
    }

    doPaint(body);
    doPaint(appBar);
    doPaint(fab);
  }
}
