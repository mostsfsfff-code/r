import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

/// Page-turning physics for the mushaf: the pages follow the finger the same way on every platform, and a flick carries
/// on with a softer, longer glide than the default snap (a hard flick no longer stops dead at the next page), while the
/// page still always comes to rest exactly on a page.
class MushafPagePhysics extends PageScrollPhysics {
  const MushafPagePhysics({super.parent});

  @override
  MushafPagePhysics applyTo(ScrollPhysics? ancestor) => MushafPagePhysics(parent: buildParent(ancestor));

  @override
  SpringDescription get spring => const SpringDescription(mass: 0.55, stiffness: 78, damping: 11.5);

  @override
  double get minFlingVelocity => 90;
}
