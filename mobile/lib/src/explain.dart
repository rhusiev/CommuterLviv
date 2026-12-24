/// A word that explains itself when tapped, marked by an ⓘ.
library;

import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart' show HitTestResult;
import 'package:flutter/rendering.dart' show RenderMetaData;
import 'package:flutter/semantics.dart';

/// The size of the ⓘ beside a word that explains itself
const infoIconSize = 14.0;

/// The gap kept between the bubble and its word, and to the screen's edges
const _gap = 8.0;

/// The bubble's widest, so a line stays readable
const _maxWidth = 280.0;

/// The one bubble shown, closed when another opens
OverlayEntry? _shown;

/// Says [why] beside the word built at [context], in a bubble floating over
/// the screen: under the word, or over it when there is no room below, never
/// covering it and never moving anything. A touch anywhere closes it. No
/// dialog asking for OK: the why is optional, as a hint is. [title] names it
/// for a screen reader.
void explain(BuildContext context, String title, String why) {
  _shown?.remove();
  _shown = null;
  final overlay = Overlay.of(context, rootOverlay: true);
  final word = context.findRenderObject();
  final room = overlay.context.findRenderObject();
  if (word is! RenderBox || !word.attached || room is! RenderBox) return;
  final anchor = word.localToGlobal(Offset.zero, ancestor: room) & word.size;
  late final OverlayEntry entry;
  void close() {
    if (_shown != entry) return;
    entry.remove();
    _shown = null;
  }

  entry = OverlayEntry(
    builder: (context) => _Bubble(
      anchor: anchor,
      title: title,
      why: why,
      onClose: close,
      viewId: View.of(context).viewId,
    ),
  );
  _shown = entry;
  overlay.insert(entry);
  SemanticsService.sendAnnouncement(
    View.of(context),
    why,
    Directionality.of(context),
  );
}

class _Bubble extends StatelessWidget {
  const _Bubble({
    required this.anchor,
    required this.title,
    required this.why,
    required this.onClose,
    required this.viewId,
  });

  final Rect anchor;
  final String title;
  final String why;
  final VoidCallback onClose;
  final int viewId;

  /// Closed by a tap on it, the bubble passes the tap on to a hint it lay
  /// over, so that hint opens in the one tap, as on the web. Anything else
  /// under it takes no tap: the tap was meant for the bubble
  void _tapUp(TapUpDetails tap) {
    onClose();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final under = HitTestResult();
      WidgetsBinding.instance.hitTestInView(under, tap.globalPosition, viewId);
      for (final hit in under.path) {
        final target = hit.target;
        if (target is RenderMetaData && target.metaData is _OpenHint) {
          return (target.metaData as _OpenHint).open();
        }
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Stack(
      children: [
        // A touch anywhere closes it and goes on to what it touched, so one
        // tap on another word's ⓘ opens that one, as on the web
        Positioned.fill(
          child: Semantics(
            label: MaterialLocalizations.of(context).modalBarrierDismissLabel,
            button: true,
            onTap: onClose,
            child: Listener(
              behavior: HitTestBehavior.translucent,
              onPointerDown: (_) => onClose(),
            ),
          ),
        ),
        CustomSingleChildLayout(
          delegate: _NextTo(anchor, MediaQuery.paddingOf(context)),
          child: Semantics(
            label: title,
            liveRegion: true,
            child: GestureDetector(
              onTapUp: _tapUp,
              child: Material(
                color: theme.colorScheme.surfaceContainerHighest,
                elevation: 6,
                borderRadius: BorderRadius.circular(12),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  child: Text(why, style: theme.textTheme.bodySmall),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Under the word, or over it without room below, inside the safe area.
class _NextTo extends SingleChildLayoutDelegate {
  const _NextTo(this.anchor, this.safe);

  final Rect anchor;
  final EdgeInsets safe;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints(
        maxWidth: (constraints.maxWidth - 2 * _gap).clamp(0, _maxWidth),
        maxHeight: (constraints.maxHeight - safe.vertical - 2 * _gap).clamp(
          0,
          double.infinity,
        ),
      );

  @override
  Offset getPositionForChild(Size size, Size child) {
    final left = anchor.left.clamp(
      _gap,
      (size.width - child.width - _gap).clamp(_gap, double.infinity),
    );
    final below = anchor.bottom + _gap;
    final above = anchor.top - _gap - child.height;
    final fitsBelow = below + child.height <= size.height - safe.bottom - _gap;
    final top = fitsBelow || above < safe.top + _gap ? below : above;
    return Offset(left, top);
  }

  @override
  bool shouldRelayout(_NextTo old) => old.anchor != anchor || old.safe != safe;
}

/// Opens the hint of the ⓘ it is tagged on.
class _OpenHint {
  const _OpenHint(this.open);

  final VoidCallback open;
}

/// An ⓘ that says [why] in a bubble hung from it, named [title] for a
/// screen reader; [builder] gets the way to open it. Tagged, so a tap on
/// another hint's bubble lying over it opens it in one tap.
class HintTap extends StatelessWidget {
  const HintTap({
    super.key,
    required this.title,
    required this.why,
    required this.builder,
  });

  final String title;
  final String why;
  final Widget Function(VoidCallback open) builder;

  @override
  Widget build(BuildContext context) {
    void open() => explain(context, title, why);
    return MetaData(
      metaData: _OpenHint(open),
      behavior: HitTestBehavior.translucent,
      child: builder(open),
    );
  }
}

/// A setting's short label with an ⓘ beside it that says [why] on a tap, as
/// the web's `Why`: the explanation as a hint, not a sentence under the row.
/// Only the ⓘ opens it; the row's own control does what it does.
class HintedLabel extends StatelessWidget {
  const HintedLabel(this.label, {super.key, required this.why, this.onTap});

  final String label;
  final String why;

  /// What a tap on the label's text does, for a control beside it that the
  /// label turns too; the ⓘ only explains
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Flexible(
        child: onTap == null
            ? Text(label)
            : GestureDetector(onTap: onTap, child: Text(label)),
      ),
      HintTap(
        title: label,
        why: why,
        builder: (open) => IconButton(
          onPressed: open,
          icon: const Icon(Icons.info_outline, size: 18),
          tooltip: why,
        ),
      ),
    ],
  );
}

/// An on/off setting as the web's `Toggle`: its [label], an optional ⓘ with
/// [why], an optional [subtitle] and a switch at the row's end. Only the
/// switch and the label's text turn it; the empty space between them takes
/// no tap, unlike a `SwitchListTile`, whose whole row is one target. Null
/// [onChanged] disables both.
class SwitchRow extends StatelessWidget {
  const SwitchRow({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.why,
    this.subtitle,
    this.leading,
    this.padding = const EdgeInsets.only(left: 16, right: 8),
  });

  final String label;
  final bool value;
  final ValueChanged<bool>? onChanged;
  final String? why;
  final String? subtitle;
  final Widget? leading;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final change = onChanged;
    final turn = change == null ? null : () => change(!value);
    final theme = Theme.of(context);
    final style = change == null ? TextStyle(color: theme.disabledColor) : null;
    // The text alone takes the tap, padded to a full-height target; the
    // rest of the label's width stays inert
    final text = GestureDetector(
      onTap: turn,
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Text(label, style: style),
      ),
    );
    final title = Row(
      children: [
        Flexible(child: text),
        if (why case final why?)
          HintTap(
            title: label,
            why: why,
            builder: (open) => IconButton(
              onPressed: open,
              icon: const Icon(Icons.info_outline, size: 18),
              tooltip: why,
            ),
          ),
      ],
    );
    return Padding(
      padding: padding,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: Row(
          children: [
            if (leading case final leading?)
              Padding(
                padding: const EdgeInsets.only(right: 16),
                child: IconTheme.merge(
                  data: IconThemeData(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  child: leading,
                ),
              ),
            Expanded(
              child: subtitle == null
                  ? title
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        title,
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Text(
                            subtitle!,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    ),
            ),
            Semantics(
              label: label,
              child: Switch(value: value, onChanged: onChanged),
            ),
          ],
        ),
      ),
    );
  }
}
