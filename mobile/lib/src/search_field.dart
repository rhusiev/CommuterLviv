/// The one look every search box has: the map's search pill, as a field.
library;

import 'package:flutter/material.dart';

import 'strings.dart';
import 'theme.dart';

/// A stadium field with a search glyph and, once anything is typed, a cross
/// that empties it. Same height and shape as the map's search pill.
class SearchField extends StatefulWidget {
  const SearchField({
    super.key,
    required this.hint,
    required this.onChanged,
    this.controller,
    this.autofocus = false,
    this.lead,
  });

  final String hint;

  /// What leads the field in place of the search glyph: a journey end's icon
  /// and word, so its sheet says which end it edits
  final Widget? lead;
  final ValueChanged<String> onChanged;

  /// The caller's own, when it needs the text; otherwise one of the field's.
  final TextEditingController? controller;
  final bool autofocus;

  @override
  State<SearchField> createState() => _SearchFieldState();
}

class _SearchFieldState extends State<SearchField> {
  late final TextEditingController _own = TextEditingController();

  TextEditingController get _text => widget.controller ?? _own;

  @override
  void dispose() {
    _own.dispose();
    super.dispose();
  }

  void _clear() {
    _text.clear();
    widget.onChanged('');
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(topBarHeight),
      borderSide: const BorderSide(color: hair),
    );
    return SizedBox(
      height: topBarHeight,
      child: TextField(
        controller: _text,
        autofocus: widget.autofocus,
        textInputAction: TextInputAction.search,
        onChanged: (value) {
          widget.onChanged(value);
          setState(() {});
        },
        decoration: InputDecoration(
          hintText: widget.hint,
          prefixIcon: switch (widget.lead) {
            final lead? => Padding(
              padding: const EdgeInsets.only(left: 14, right: 8),
              child: lead,
            ),
            null => const Icon(Icons.search, size: 20),
          },
          suffixIcon: _text.text.isEmpty
              ? null
              : IconButton(
                  tooltip: txt.clear,
                  onPressed: _clear,
                  icon: const Icon(Icons.close, size: 20),
                ),
          contentPadding: EdgeInsets.zero,
          border: border,
          enabledBorder: border,
          focusedBorder: border.copyWith(
            borderSide: BorderSide(
              color: Theme.of(context).colorScheme.primary,
            ),
          ),
        ),
      ),
    );
  }
}
