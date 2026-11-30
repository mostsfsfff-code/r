import 'package:flutter/material.dart';

/// Page-turning physics for the mushaf: the pages follow the finger the same way on every platform, and a flick carries
/// on with a softer, longer glide than the default snap (a hard flick no longer stops dead at the next page), while the
/// page still always comes to rest exactly on a page.
class MushafPagePhysics extends PageScrollPhysics {
  const MushafPagePhysics({super.parent});

  @override
  MushafPagePhysics applyTo(ScrollPhysics? ancestor) => MushafPagePhysics(parent: buildParent(ancestor));

  // Critically damped and stiff enough to settle in about a third of a second: a page turn that lingers feels "stuck".
  @override
  SpringDescription get spring => const SpringDescription(mass: 0.5, stiffness: 140, damping: 16.8);

  @override
  double get minFlingVelocity => 60;
}
