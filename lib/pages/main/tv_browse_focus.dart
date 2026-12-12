import 'package:PiliPlus/utils/tv.dart' show isTelevision;
import 'package:material_ui/material_ui.dart';

enum TvBrowseTarget { fallback, item, playable }

typedef TvBrowsePriority = TvBrowseTarget? Function(Widget ancestor);

extension TvBrowse on Widget {
  Widget withBrowseFocus({
    bool active = true,
    TabController? tabs,
    TvBrowsePriority? priority,
  }) => isTelevision
      ? _BrowseFocus(active: active, tabs: tabs, priority: priority, child: this)
      : this;
}

class _BrowseFocus extends StatefulWidget {
  const _BrowseFocus({
    required this.active,
    required this.tabs,
    required this.priority,
    required this.child,
  });

  final bool active;
  final TabController? tabs;
  final TvBrowsePriority? priority;
  final Widget child;

  @override
  State<_BrowseFocus> createState() => _BrowseFocusState();
}

class _BrowseFocusState extends State<_BrowseFocus> {
  final _region = FocusNode(canRequestFocus: false);
  final _previous = <int, FocusNode>{};
  int _index = 0;
  bool _current = false;
  bool _pending = false;
  FocusNode? _initial;
  Iterable<FocusNode>? _checked;

  @override
  void initState() {
    super.initState();
    _index = widget.tabs?.index ?? 0;
    widget.tabs?.addListener(_tabChanged);
    FocusManager.instance.addListener(_focusChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final current = ModalRoute.isCurrentOf(context) ?? true;
    if (current == _current) return;
    _current = current;
    if (current) _schedule();
  }

  @override
  void didUpdateWidget(_BrowseFocus oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.tabs != widget.tabs) {
      oldWidget.tabs?.removeListener(_tabChanged);
      widget.tabs?.addListener(_tabChanged);
      _previous.clear();
      _index = widget.tabs?.index ?? 0;
      _schedule();
    }
    if (!oldWidget.active && widget.active) _schedule();
  }

  void _tabChanged() {
    final tabs = widget.tabs!;
    if (tabs.indexIsChanging || _index == tabs.index) return;
    _index = tabs.index;
    _schedule();
  }

  void _focusChanged() {
    if (!_current || !widget.active) return;
    final node = primaryFocus;
    if (node == null || node is FocusScopeNode) {
      _schedule();
    } else if (_region.hasFocus && (!_pending || node != _initial) &&
        _target(node) != null) {
      _previous[_index] = node;
    }
  }

  void _schedule() {
    if (!widget.active || !_current) return;
    _initial = primaryFocus;
    _checked = null;
    if (_pending) return;
    _pending = true;
    WidgetsBinding.instance.addPostFrameCallback(_afterLayout);
  }

  TvBrowseTarget? _target(FocusNode node) {
    TvBrowseTarget? result;
    node.context?.visitAncestorElements((element) {
      if (element == context) return false;
      final ancestor = element.widget;
      result = widget.priority?.call(ancestor);
      if (ancestor is FilledButton || ancestor is SliverGrid) {
        result ??= TvBrowseTarget.item;
      }
      return result == null;
    });
    return result;
  }

  bool _visible(FocusNode node, RenderBox region) {
    final box = node.context?.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return false;
    final bounds = MatrixUtils.transformRect(
      box.getTransformTo(region),
      box.paintBounds,
    );
    return bounds.isFinite && bounds.overlaps(Offset.zero & region.size);
  }

  Iterable<FocusNode> _controls(FocusNode parent) sync* {
    for (final node in parent.children) {
      if (node.canRequestFocus && !node.skipTraversal && node is! FocusScopeNode) {
        yield node;
      } else {
        yield* _controls(node);
      }
    }
  }

  void _afterLayout(Duration _) {
    _pending = false;
    if (!mounted || !_current || !widget.active) return;
    final focus = primaryFocus;
    if (focus != null && focus is! FocusScopeNode && focus != _initial) {
      if (_initial != null && _initial is! FocusScopeNode) return;
      _initial = focus;
    }
    final region = context.findRenderObject();
    if (region is! RenderBox || !region.attached || !region.hasSize) return;
    if (!identical(_checked, _region.descendants)) {
      _checked = _region.descendants;
      final previous = _previous[_index];
      if (previous != null &&
          _checked!.contains(previous) &&
          previous.canRequestFocus &&
          !previous.skipTraversal &&
          _visible(previous, region)) {
        previous.requestFocus();
        return;
      }
      FocusNode? choice;
      TvBrowseTarget? best;
      for (final node in _controls(_region)) {
        final target = _target(node);
        if (target == null || target.index <= (best?.index ?? -1)) continue;
        if (!_visible(node, region)) continue;
        choice = node;
        best = target;
        if (best == TvBrowseTarget.playable) break;
      }
      if (choice != null) {
        choice.requestFocus();
        if (best != TvBrowseTarget.fallback) return;
        _initial = choice;
      }
    }
    _pending = true;
    WidgetsBinding.instance.addPostFrameCallback(_afterLayout);
  }

  @override
  void dispose() {
    widget.tabs?.removeListener(_tabChanged);
    FocusManager.instance.removeListener(_focusChanged);
    _region.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Focus(
    focusNode: _region,
    canRequestFocus: false,
    descendantsAreFocusable: widget.active,
    child: widget.child,
  );
}
