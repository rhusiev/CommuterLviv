/// A line that floats at the top of the screen for a few seconds, with one
/// action beside it, over any sheet open: a SnackBar would stand under a
/// modal sheet's barrier, out of reach of the card it answers.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import 'theme.dart';

/// How long a toast stands before it goes on its own: chosen, long enough to
/// read a line and reach its button. The web's `TOAST_MS`
const toastFor = Duration(seconds: 6);

OverlayEntry? _shown;

/// Shows [text] with [action] beside it, under the search's place, in place
/// of any toast still up; [onAction] runs on a tap, which also closes it.
/// Without an action, as for a set saved, it is the line alone
void showToast(
  BuildContext context,
  String text, {
  String? action,
  VoidCallback? onAction,
}) {
  final overlay = Overlay.of(context, rootOverlay: true);
  _shown?.remove();
  late final OverlayEntry entry;
  void close() {
    if (_shown != entry) return;
    entry.remove();
    _shown = null;
  }

  entry = OverlayEntry(
    builder: (context) => _Toast(
      text: text,
      action: action,
      onAction: () {
        close();
        onAction?.call();
      },
      onGone: close,
    ),
  );
  _shown = entry;
  overlay.insert(entry);
}

/// The toast itself; its time runs only while it is up, so a screen torn
/// down under it leaves no timer behind
class _Toast extends StatefulWidget {
  const _Toast({
    required this.text,
    required this.action,
    required this.onAction,
    required this.onGone,
  });

  final String text;
  final String? action;
  final VoidCallback onAction;
  final VoidCallback onGone;

  @override
  State<_Toast> createState() => _ToastState();
}

class _ToastState extends State<_Toast> {
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer(toastFor, widget.onGone);
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Positioned(
    left: floatingGap,
    right: floatingGap,
    top: floatingTop(context) + topBarHeight + floatingGap,
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 448),
        child: Floating(
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(panelRadius)),
            side: BorderSide(color: hair),
          ),
          child: Semantics(
            liveRegion: true,
            child: Padding(
              padding: EdgeInsets.only(
                left: 16,
                right: widget.action == null ? 16 : 4,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(widget.text),
                    ),
                  ),
                  if (widget.action case final action?)
                    TextButton(onPressed: widget.onAction, child: Text(action)),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
