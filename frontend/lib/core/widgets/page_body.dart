import 'package:flutter/material.dart';

/// Standard page content: readable width on a wide screen, scrollable on a short one, and
/// vertically centred when [center] is set and there is room to spare.
class PageBody extends StatelessWidget {
  final Widget child;
  final bool center;

  static const double maxWidth = 520;

  const PageBody({super.key, required this.child, this.center = false});

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: Align(
              alignment: center ? Alignment.center : Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: maxWidth),
                child: Padding(padding: const EdgeInsets.all(24), child: child),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
