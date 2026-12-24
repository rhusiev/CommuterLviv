/// A word worth knowing about a journey, as a pill that says why on a tap:
/// hurrying in amber with a runner, a timetable ride in its note colour.
library;

import 'package:flutter/material.dart';

import 'explain.dart';

/// [text] in [colour], with an ⓘ when a tap says [hint].
class NotePill extends StatelessWidget {
  const NotePill({
    super.key,
    required this.text,
    required this.hint,
    required this.colour,
    this.icon,
    this.explains = true,
  });

  final String text;

  /// Said on a tap
  final String hint;
  final Color colour;
  final IconData? icon;

  /// Whether a tap says [hint]. Off where the card around it is the target
  final bool explains;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.labelSmall
        ?.copyWith(color: colour, fontWeight: FontWeight.w600);
    final pill = Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: colour.withValues(alpha: 0.15),
        border: Border.all(color: colour.withValues(alpha: 0.5)),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 14, color: colour),
            const SizedBox(width: 4),
          ],
          // Wraps inside the pill on a line too narrow for it
          Flexible(child: Text(text, style: style)),
          if (explains) ...[
            const SizedBox(width: 2),
            Icon(Icons.info_outline, size: infoIconSize, color: colour),
          ],
        ],
      ),
    );
    if (!explains) return pill;
    // A full touch target, however small the pill is drawn
    return InkWell(
      onTap: () => explain(context, text, hint),
      borderRadius: BorderRadius.circular(12),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: kMinInteractiveDimension),
        child: Align(widthFactor: 1, child: pill),
      ),
    );
  }
}

/// Hurrying asked for, in amber with a runner.
class HurryPill extends StatelessWidget {
  const HurryPill({
    super.key,
    required this.text,
    required this.hint,
    this.explains = true,
  });

  final String text;

  /// Said on a tap
  final String hint;

  /// Whether a tap says [hint]. Off where the card around it is the target
  final bool explains;

  @override
  Widget build(BuildContext context) => NotePill(
    text: text,
    hint: hint,
    colour: Colors.amber,
    icon: Icons.directions_run,
    explains: explains,
  );
}
