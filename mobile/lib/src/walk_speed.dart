/// How fast you walk: a step at a time.
library;

import 'package:flutter/material.dart';

import 'models.dart';
import 'strings.dart';

class SpeedStepper extends StatelessWidget {
  const SpeedStepper({
    super.key,
    required this.kmh,
    required this.onChanged,
    this.max,
  });

  final double kmh;
  final ValueChanged<double> onChanged;

  /// The fastest it steps to, [walkKmh]'s by default.
  final double? max;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      IconButton(
        onPressed: kmh <= walkKmh.min
            ? null
            : () => onChanged(kmh - walkKmh.step),
        icon: const Icon(Icons.remove),
        tooltip: txt.slower,
      ),
      SizedBox(
        width: 72,
        // One line, shrunk at a large text: "5.5 km/" over "h" broke at the
        // slash, which a no-break space does not hold
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            txt.kmh(kmh),
            maxLines: 1,
            softWrap: false,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ),
      IconButton(
        onPressed: kmh >= (max ?? walkKmh.max)
            ? null
            : () => onChanged(kmh + walkKmh.step),
        icon: const Icon(Icons.add),
        tooltip: txt.faster,
      ),
    ],
  );
}
