import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;

/// Page-turning physics for the mushaf: the pages follow the finger the same way on every platform, and a flick carries
/// on with a softer, longer glide than the default snap (a hard flick no longer stops dead at the next page), while the
/// page still always comes to rest exactly on a page.
class MushafPagePhysics extends PageScrollPhysics {
  const MushafPagePhysics({super.parent});

  @override
  MushafPagePhysics applyTo(ScrollPhysics? ancestor) => MushafPagePhysics(parent: buildParent(ancestor));

  // Critically damped and stiff enough to settle in about a third of a second: a page turn that lingers feels "stuck".
  @override
  SpringDescription get spring => const SpringDescription(mass: 0.5, stiffness: 260, damping: 16.8);

  @override
  double get minFlingVelocity => 60;

  @override
  double get minFlingDistance => 8; // a very short flick is enough

  /// A fifth of the page is enough to turn it, however slowly the finger moved (the default asks for half); a flick of
  /// any length turns it too. The finger's last direction decides, so dragging back cancels.
  @override
  Simulation? createBallisticSimulation(ScrollMetrics position, double velocity) {
    if ((velocity <= 0 && position.pixels <= position.minScrollExtent) || (velocity >= 0 && position.pixels >= position.maxScrollExtent)) {
      return super.createBallisticSimulation(position, velocity);
    }
    final double size = position.viewportDimension;
    final double page = position.pixels / size;
    final ScrollDirection direction = position is ScrollPosition ? position.userScrollDirection : ScrollDirection.idle;
    double target;
    if (velocity.abs() > minFlingVelocity) {
      target = (page + (velocity > 0 ? 0.5 : -0.5)).roundToDouble();
    } else if (direction == ScrollDirection.reverse) {
      target = (page + 0.8).floorToDouble();
    } else if (direction == ScrollDirection.forward) {
      target = (page - 0.8).ceilToDouble();
    } else {
      target = page.roundToDouble();
    }
    final double pixels = (target * size).clamp(position.minScrollExtent, position.maxScrollExtent).toDouble();
    if ((pixels - position.pixels).abs() < 0.5) {
      return null;
    }
    return ScrollSpringSimulation(spring, position.pixels, pixels, velocity, tolerance: toleranceFor(position));
  }
}
