// Keep compatibility with Flutter SDKs before Material was split out.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

/// Keeps every tab page mounted so scroll offset and local state survive switches.
class InkFrameTabStack extends StatelessWidget {
  final int index;
  final List<Widget> children;

  const InkFrameTabStack({
    super.key,
    required this.index,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    return IndexedStack(
      index: index,
      sizing: StackFit.expand,
      children: children,
    );
  }
}
