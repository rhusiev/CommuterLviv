/// How the app looks, in one place. Depth is a hairline outline and a shadow
/// rather than elevation, which tints a surface towards the seed colour and
/// over a map reads as a second map. Nothing docks to an edge: [floatingTop]
/// and [floatingBottom] are how anything works out what it has to clear.
library;

import 'dart:ui' show ImageFilter;

import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';

const plate = Color(0xff0b0f14);
const panel = Color(0xff121822);
const raised = Color(0xff1b2432);
const accent = Color(0xff38bdf8);
const hair = Color(0x14ffffff);

const panelRadius = 20.0;
const controlRadius = 12.0;

/// The gap every floating thing leaves, and the heights of the two bars.
const floatingGap = 12.0;
const topBarHeight = 48.0;
const tabBarHeight = 52.0;

/// Clear of the status bar, a gap below it
double floatingTop(BuildContext context) =>
    MediaQuery.paddingOf(context).top + floatingGap;

/// Whether the keyboard is up, whatever a Scaffold in between made of the
/// insets: it takes them out for its body, which stands above the keyboard
bool keyboardUp(BuildContext context) => View.of(context).viewInsets.bottom > 0;

/// Clear of the tab bar, which steps aside while the keyboard is up: what
/// floats then stands right on the keyboard
double floatingBottom(BuildContext context) =>
    MediaQuery.paddingOf(context).bottom +
    floatingGap +
    (keyboardUp(context) ? 0 : tabBarHeight + floatingGap);

const stadium = StadiumBorder(side: BorderSide(color: hair));
const circle = CircleBorder(side: BorderSide(color: hair));

/// How see-through a floating surface is, and how much it blurs the map behind
/// it: the web's `bg-panel/80` and `backdrop-blur-xl`, a 24 px blur.
const floatingAlpha = 0.8;
const floatingBlurSigma = 12.0;

/// The look every control floating over the map shares: the map shows through
/// it blurred. The surface tint is off because it pulls a surface towards the
/// seed colour, which over a map reads as a second map.
class Floating extends StatelessWidget {
  const Floating({
    super.key,
    required this.child,
    this.shape = stadium,
    this.elevation = 2,
    this.clipBehavior = Clip.none,
  });

  final Widget child;
  final ShapeBorder shape;
  final double elevation;
  final Clip clipBehavior;

  @override
  Widget build(BuildContext context) {
    // Without the blur the map behind an 80% panel is noise under the text,
    // so the surface is solid instead
    if (!Blurring.of(context)) {
      return Material(
        color: panel,
        surfaceTintColor: Colors.transparent,
        shape: shape,
        elevation: elevation,
        clipBehavior: clipBehavior,
        child: child,
      );
    }
    return Material(
      // The tint sits inside the filter, not here: a grouped read is the map
      // alone, so a colour painted before it is painted over by the blurred
      // map and the surface reads as clear glass
      color: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      shape: shape,
      elevation: elevation,
      // The blur reaches as far as the clip, so a surface left unclipped would
      // blur the whole screen behind it
      clipBehavior: clipBehavior == Clip.none ? Clip.antiAlias : clipBehavior,
      // Grouped: every surface shares the one backdrop read the home screen's
      // `BackdropGroup` makes, rather than each reading the map again
      child: BackdropFilter.grouped(
        filter: ImageFilter.blur(
          sigmaX: floatingBlurSigma,
          sigmaY: floatingBlurSigma,
        ),
        child: ColoredBox(
          color: panel.withValues(alpha: floatingAlpha),
          child: child,
        ),
      ),
    );
  }
}

/// Whether what floats over the map blurs it, as the layers sheet sets it. On
/// where nothing says otherwise.
class Blurring extends InheritedWidget {
  const Blurring({super.key, required this.on, required super.child});

  final bool on;

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<Blurring>()?.on ?? true;

  @override
  bool updateShouldNotify(Blurring old) => on != old.on;
}

/// One round button floating over the map.
class RoundButton extends StatelessWidget {
  const RoundButton({
    super.key,
    required this.tooltip,
    required this.onPressed,
    required this.child,
  });

  final String tooltip;
  final VoidCallback? onPressed;
  final Widget child;

  @override
  Widget build(BuildContext context) => Floating(
    shape: circle,
    child: IconButton(tooltip: tooltip, onPressed: onPressed, icon: child),
  );
}

ThemeData appTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: accent,
    brightness: Brightness.dark,
    surface: panel,
    surfaceContainerLowest: plate,
    surfaceContainerHighest: raised,
  );
  final panelShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(panelRadius),
    side: const BorderSide(color: hair),
  );
  return ThemeData(
    colorScheme: scheme,
    useMaterial3: true,
    scaffoldBackgroundColor: plate,
    cardTheme: CardThemeData(
      color: panel,
      elevation: 0,
      shape: panelShape,
      margin: EdgeInsets.zero,
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: plate,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
    ),
    navigationBarTheme: const NavigationBarThemeData(
      backgroundColor: plate,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      indicatorColor: Color(0x2638bdf8),
    ),
    // `showFloatingSheet` stands every sheet off the bottom edge, so square
    // corners there would read as cropped
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: panel,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(panelRadius),
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: panel,
      surfaceTintColor: Colors.transparent,
      shape: panelShape,
    ),
    // Dialogs take the sheets' surface and shape, not the framework's gray
    dialogTheme: DialogThemeData(
      backgroundColor: panel,
      surfaceTintColor: Colors.transparent,
      shape: panelShape,
    ),
    // One chip style in both clients (the web's `Choice` and `Narrow`): an
    // outlined choice, lit in the accent, fill, ring and text, while chosen
    chipTheme: ChipThemeData(
      shape: const StadiumBorder(),
      showCheckmark: false,
      color: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? accent.withValues(alpha: 0.15)
            : Colors.transparent,
      ),
      side: WidgetStateBorderSide.resolveWith(
        (states) => BorderSide(
          color: states.contains(WidgetState.selected)
              ? accent.withValues(alpha: 0.6)
              : Colors.white.withValues(alpha: 0.15),
        ),
      ),
      labelStyle: WidgetStateTextStyle.resolveWith(
        (states) => TextStyle(
          color: states.contains(WidgetState.selected)
              ? accent
              : const Color(0xffcbd5e1),
        ),
      ),
      iconTheme: const IconThemeData(size: 18),
    ),
    dividerTheme: const DividerThemeData(color: hair, space: 1, thickness: 1),
    listTileTheme: const ListTileThemeData(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(controlRadius)),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(controlRadius),
        ),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: raised,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(controlRadius),
        borderSide: const BorderSide(color: hair),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(controlRadius),
        borderSide: const BorderSide(color: hair),
      ),
    ),
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.android: ZoomPageTransitionsBuilder(),
        TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
      },
    ),
  );
}
