import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'theme.dart';
import 'tokens.dart';

/// Tablet layout, in one place. A phone is laid out exactly as before; these rules only do something on wider screens.

/// A tablet: the shorter side is at least this wide (a Galaxy Tab A 8" is 600 dp, a 10.5" one 800 dp).
const double kTabletShortestSide = 600;
bool isTabletSize(Size size) => size.shortestSide >= kTabletShortestSide;

/// From this window width (and wider than tall) the signed-in shell puts the navigation at the side instead of the bottom bar.
const double kSideNavFrom = 840;

/// The widest one column of content gets (lists, forms, details), a home dashboard (two columns of cards), and an entry flow (sign in).
const double kPageMaxWidth = 760;
const double kHomeMaxWidth = 1080;
const double kFlowMaxWidth = 600;

/// Home cards sit in two columns from this content width.
const double kTwoColumnsFrom = 720;

/// The floating bottom bar never grows wider than this (five items spread over a whole tablet are hard to reach).
const double kNavBarMaxWidth = 560;

/// Keeps [child] at most [maxWidth] wide, centred on the page colour. Everything below sees that width as the screen width, so widgets
/// that size themselves from `MediaQuery` stay inside the column. The widget tree is the same at every width, so turning the tablet
/// keeps scroll positions and typed text.
class PageFrame extends StatelessWidget {
  const PageFrame({super.key, required this.child, this.maxWidth = kPageMaxWidth});
  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final mq = MediaQuery.of(context);
      final available = box.hasBoundedWidth ? box.maxWidth : mq.size.width;
      final width = math.min(available, maxWidth);
      return ColoredBox(
        color: context.tokens.bg,
        child: Align(
          alignment: Alignment.topCenter,
          child: SizedBox(
            width: width,
            height: box.hasBoundedHeight ? box.maxHeight : null,
            child: MediaQuery(
              data: width == mq.size.width ? mq : mq.copyWith(size: Size(width, mq.size.height)),
              child: child,
            ),
          ),
        ),
      );
    },
  );
}

/// A column of cards. On a tablet the cards sit in two columns, filled left then right in turn, so reading order stays top to bottom.
/// [spacing] is the gap between cards stacked in a column (leave it 0 for cards that bring their own top padding).
class ResponsiveColumns extends StatelessWidget {
  const ResponsiveColumns({super.key, required this.children, this.spacing = 0});
  final List<Widget> children;
  final double spacing;

  static bool twoColumns(BuildContext context) => MediaQuery.sizeOf(context).width >= kTwoColumnsFrom;

  Widget _column(List<Widget> items) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    children: [
      for (final (i, w) in items.indexed) ...[if (i > 0 && spacing > 0) SizedBox(height: spacing), w],
    ],
  );

  @override
  Widget build(BuildContext context) {
    if (!twoColumns(context) || children.length < 2) return _column(children);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: _column([for (var i = 0; i < children.length; i += 2) children[i]])),
        const SizedBox(width: Gaps.lg),
        Expanded(child: _column([for (var i = 1; i < children.length; i += 2) children[i]])),
      ],
    );
  }
}

/// Phones stay upright; tablets may be turned either way.
class OrientationPolicy extends StatefulWidget {
  const OrientationPolicy({super.key, required this.child});
  final Widget child;

  @override
  State<OrientationPolicy> createState() => _OrientationPolicyState();
}

class _OrientationPolicyState extends State<OrientationPolicy> {
  bool? _tablet;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final size = MediaQuery.sizeOf(context);
    // Some devices report no size for the very first frame.
    if (size.isEmpty) return;
    final tablet = isTabletSize(size);
    if (tablet == _tablet) return;
    _tablet = tablet;
    // An empty list hands the choice back to the system (it still respects the device's rotation lock).
    SystemChrome.setPreferredOrientations(tablet ? const [] : const [DeviceOrientation.portraitUp, DeviceOrientation.portraitDown]);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
