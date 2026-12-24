/// The layers and account sheets, and [showFloatingSheet] that puts every
/// sheet in the app on screen.
library;

import 'dart:async' show unawaited;

import 'package:flutter/material.dart' hide Theme;
import 'package:flutter/material.dart' as material show Theme;

import 'api.dart';
import 'explain.dart' show HintedLabel, SwitchRow;
import 'map_theme.dart';
import 'models.dart' show hurryKmh;
import 'strings.dart';
import 'theme.dart';
import 'walk_speed.dart' show SpeedStepper;

/// A sheet that floats rather than docks. `showModalBottomSheet` is docked by
/// construction, so the sheet itself is transparent and the gap is padding
/// inside it; the handle is drawn here for the same reason. The card stops
/// [floatingGap] above the system navigation bar, not behind it: a bar drawn
/// over the card's foot hid its last row and rounded corners.
Future<T?> showFloatingSheet<T>(
  BuildContext context,
  WidgetBuilder builder, {
  bool scrollControlled = false,
  bool dim = true,
  bool clearTabs = false,
}) => showModalBottomSheet<T>(
  context: context,
  isScrollControlled: scrollControlled,
  // Off for a sheet read beside what it is about, as the map stays seen
  barrierColor: dim ? null : Colors.transparent,
  // A scroll-controlled sheet may grow to the full height, under the status bar
  useSafeArea: true,
  backgroundColor: Colors.transparent,
  builder: (context) => GestureDetector(
    // Taps on the sheet's own padding dismiss it: the barrier behind a
    // full-height sheet never sees them, and Back alone is no discoverable way out
    behavior: HitTestBehavior.translucent,
    onTap: () => Navigator.pop(context),
    child: Padding(
      // The keyboard covers the navigation bar: over it the sheet clears the
      // keyboard alone, which its content's own inset already does
      padding: const EdgeInsets.all(floatingGap).copyWith(
        bottom:
            floatingGap +
            (keyboardUp(context)
                ? 0
                : MediaQuery.viewPaddingOf(context).bottom +
                      // Ending above the tab bar, as the web's sheets do
                      (clearTabs ? tabBarHeight + floatingGap : 0)),
      ),
      // The bar is cleared above, so the sheets' own SafeArea adds no more
      child: MediaQuery.removePadding(
        context: context,
        removeBottom: true,
        // Never the full height: a strip of the dimmed barrier stays tappable
        // to dismiss, which a full-height sheet would swallow
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.92,
          ),
          // Absorb taps inside the card so only the padding ring around it
          // reaches the dismissing detector above
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {},
            child: Material(
              color: panel,
              surfaceTintColor: Colors.transparent,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(panelRadius),
                side: const BorderSide(color: hair),
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const _Handle(),
                  Flexible(child: builder(context)),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  ),
);

/// What to call a place at a point, proposing [was]; null unless a name was given.
Future<String?> askPlaceName(BuildContext context, {String? was}) async {
  // The sheet every name in the app is given in, on the keyboard with a
  // filled Save, as the web's form: a dialog mid-screen with two text
  // buttons was the framework's look and out of the thumb's reach
  final name = await showFloatingSheet<String>(
    context,
    (_) => _NameSheet(txt.namePlace, was: was ?? ''),
    scrollControlled: true,
  );
  return name == null || name.isEmpty ? null : name;
}

/// The one-field dialog behind every name in the app.
Future<String?> askName(
  BuildContext context,
  String title, {
  String? was,
  String? action,
}) => showDialog<String>(
  context: context,
  builder: (context) => _NameDialog(title, was: was, action: action),
);

/// Owns its field, so the field is disposed once the dialog has closed.
class _NameDialog extends StatefulWidget {
  const _NameDialog(this.title, {this.was, this.action});

  final String title;
  final String? was;
  final String? action;

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final _field = TextEditingController(text: widget.was);

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog.adaptive(
    title: Text(widget.title),
    content: TextField(controller: _field, autofocus: true),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(txt.cancel),
      ),
      TextButton(
        onPressed: () => Navigator.pop(context, _field.text.trim()),
        child: Text(widget.action ?? txt.save),
      ),
    ],
  );
}

/// What to call a thing named [was], asked over the sheet's edge on the
/// keyboard as a set is first named; null unless a new name was given.
Future<String?> askNameBelow(
  BuildContext context,
  String title, {
  required String was,
}) async {
  final name = await showFloatingSheet<String>(
    context,
    (_) => _NameSheet(title, was: was),
    scrollControlled: true,
  );
  return name == null || name.isEmpty || name == was ? null : name;
}

/// Owns its field, so the field is disposed once the sheet has closed.
class _NameSheet extends StatefulWidget {
  const _NameSheet(this.title, {required this.was});

  final String title;
  final String was;

  @override
  State<_NameSheet> createState() => _NameSheetState();
}

class _NameSheetState extends State<_NameSheet> {
  late final _field = TextEditingController(text: widget.was)
    ..selection = TextSelection(baseOffset: 0, extentOffset: widget.was.length);

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  void _done() => Navigator.pop(context, _field.text.trim());

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(
      16,
      4,
      16,
      16 + MediaQuery.viewInsetsOf(context).bottom,
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          widget.title,
          style: material.Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _field,
                autofocus: true,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _done(),
              ),
            ),
            const SizedBox(width: 8),
            ListenableBuilder(
              listenable: _field,
              builder: (_, _) => FilledButton(
                onPressed: _field.text.trim().isEmpty ? null : _done,
                child: Text(txt.save),
              ),
            ),
          ],
        ),
      ],
    ),
  );
}

/// How to save the lines watched: over the set shown, or as a new one.
typedef SetSaving = ({bool over, String name});

/// Saves the lines watched, over the sheet's edge where the thumb and the
/// keyboard are: as a new set or, once they differ from the set shown, over it
/// - by its name, so nothing is overwritten unnamed.
class SaveSet extends StatefulWidget {
  const SaveSet({
    super.key,
    this.over,
    this.empty = false,
    this.taken = const [],
  });

  /// The name of the set that may be overwritten.
  final String? over;

  /// The names of the sets saved already. A name typed that is one of them
  /// saves over that set, not beside it as a twin.
  final List<String> taken;

  /// Nothing is watched: it says what to watch first, and Save stays off.
  final bool empty;

  @override
  State<SaveSet> createState() => _SaveSetState();
}

class _SaveSetState extends State<SaveSet> {
  final _field = TextEditingController();

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  /// The saved name [_field] matches, case aside, if any.
  String? get _same {
    final typed = _field.text.trim().toLowerCase();
    return widget.taken
        .where((name) => name.trim().toLowerCase() == typed)
        .firstOrNull;
  }

  void _new() {
    final name = _same ?? _field.text.trim();
    if (name.isNotEmpty) Navigator.pop(context, (over: false, name: name));
  }

  @override
  Widget build(BuildContext context) {
    final over = widget.over;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        4,
        16,
        16 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            txt.saveAsSet,
            style: material.Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          if (widget.empty) ...[
            Text(
              txt.saveNeedsLine,
              style: material.Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
          ],
          if (over != null && !widget.empty) ...[
            FilledButton.tonal(
              onPressed: () => Navigator.pop(context, (over: true, name: over)),
              child: Text(
                txt.updateSet(over),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(height: 12),
          ],
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _field,
                  autofocus: over == null,
                  textInputAction: TextInputAction.done,
                  decoration: InputDecoration(hintText: txt.nameSet),
                  onSubmitted: (_) => _new(),
                ),
              ),
              const SizedBox(width: 8),
              ListenableBuilder(
                listenable: _field,
                builder: (_, _) {
                  final same = _same;
                  return ConstrainedBox(
                    // A long name gives way, not the field
                    constraints: BoxConstraints(
                      maxWidth: MediaQuery.sizeOf(context).width * 0.5,
                    ),
                    child: FilledButton(
                      onPressed: widget.empty || _field.text.trim().isEmpty
                          ? null
                          : _new,
                      child: Text(
                        same == null ? txt.save : txt.updateSet(same),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// What a long press on a saved thing offers. A thing that cannot be renamed -
/// a pinned stop wears the stop's own name - passes a null [onRename], and
/// one that is let go of rather than deleted names that in [deleteLabel].
/// One action needs no sheet to choose it: it goes straight to asking.
Future<void> manage(
  BuildContext context, {
  Future<void> Function()? onRename,
  required Future<void> Function() onDelete,
  String? deleteLabel,
  String? name,
}) async {
  final what = onRename == null
      ? 'delete'
      : await showFloatingSheet<String>(
          context,
          (_) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.drive_file_rename_outline),
                title: Text(txt.rename),
                onTap: () => Navigator.pop(context, 'rename'),
              ),
              ListTile(
                leading: const Icon(Icons.delete_outline),
                title: Text(deleteLabel ?? txt.delete),
                onTap: () => Navigator.pop(context, 'delete'),
              ),
            ],
          ),
        );
  if (what == 'rename') await onRename!();
  if (what == 'delete') {
    if (!context.mounted) return;
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          name == null
              ? (deleteLabel ?? txt.delete)
              : deleteLabel == null
              ? txt.deleteNamed(name)
              : name,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(txt.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(deleteLabel ?? txt.delete),
          ),
        ],
      ),
    );
    if (yes ?? false) await onDelete();
  }
}

class _Handle extends StatelessWidget {
  const _Handle();

  @override
  Widget build(BuildContext context) => Container(
    width: 32,
    height: 4,
    margin: const EdgeInsets.symmetric(vertical: 10),
    decoration: BoxDecoration(
      color: Colors.white24,
      borderRadius: BorderRadius.circular(2),
    ),
  );
}

/// Everything that changes what the map shows, in one place: the overlays as
/// switches, the basemap as a choice. Anything here is visible on the map the
/// moment it is touched, which is the rule for what belongs in this sheet
/// rather than in the Mine tab.
class LayersSheet extends StatefulWidget {
  const LayersSheet({
    super.key,
    required this.lines,
    required this.onLines,
    required this.traffic,
    required this.onTraffic,
    required this.theme,
    required this.onTheme,
    required this.blur,
    required this.onBlur,
    required this.lowFloor,
    required this.onLowFloor,
    this.privateMode = false,
  });

  final bool lines;
  final ValueChanged<bool> onLines;
  final bool traffic;
  final ValueChanged<bool> onTraffic;
  final MapTheme theme;
  final void Function(MapTheme theme) onTheme;
  final bool blur;
  final ValueChanged<bool> onBlur;
  final bool lowFloor;
  final ValueChanged<bool> onLowFloor;

  /// Private mode: the basemap is the downloaded pack and traffic needs the
  /// live socket, so both stay but cannot be changed here
  final bool privateMode;

  @override
  State<LayersSheet> createState() => _LayersSheetState();
}

/// The sheet is its own route and the screen behind it never rebuilds it, so a
/// switch has to hold its own position while the map changes under the sheet.
class _LayersSheetState extends State<LayersSheet> {
  late bool _lines = widget.lines;
  late bool _traffic = widget.traffic;
  late MapTheme _theme = widget.theme;
  late bool _blur = widget.blur;
  late bool _lowFloor = widget.lowFloor;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _Label(txt.layers),
          SwitchRow(
            leading: const Icon(Icons.polyline_outlined),
            label: txt.everyLine,
            why: txt.everyLineHint,
            value: _lines,
            onChanged: (on) {
              setState(() => _lines = on);
              widget.onLines(on);
            },
          ),
          SwitchRow(
            leading: const Icon(Icons.traffic_outlined),
            label: txt.traffic,
            why: txt.trafficHint,
            value: _traffic,
            onChanged: widget.privateMode
                ? null
                : (on) {
                    setState(() => _traffic = on);
                    widget.onTraffic(on);
                  },
          ),
          SwitchRow(
            leading: const Icon(Icons.accessible),
            label: txt.lowFloorSetting,
            why: txt.lowFloorHint,
            value: _lowFloor,
            onChanged: (on) {
              setState(() => _lowFloor = on);
              widget.onLowFloor(on);
            },
          ),
          SwitchRow(
            leading: const Icon(Icons.blur_on),
            label: txt.blur,
            why: txt.blurHint,
            value: _blur,
            onChanged: (on) {
              setState(() => _blur = on);
              widget.onBlur(on);
            },
          ),
          const Divider(height: 1),
          _Label(txt.mapStyle),
          for (final t in mapThemes)
            ListTile(
              leading: Icon(
                t.dark ? Icons.dark_mode_outlined : Icons.light_mode_outlined,
              ),
              title: Text(txt.themeNames[t.id] ?? t.id),
              trailing: t.id == _theme.id ? const Icon(Icons.check) : null,
              enabled: !widget.privateMode,
              onTap: () {
                setState(() => _theme = t);
                widget.onTheme(t);
              },
            ),
        ],
      ),
    ),
  );
}

/// Everything that belongs to the account rather than to the map, in the order
/// it is reached for: what was kept, then how the app is set up, then the way
/// out, set apart below a rule so it is never the tap next to anything else.
class AccountSheet extends StatefulWidget {
  const AccountSheet({
    super.key,
    required this.api,
    required this.server,
    required this.followAway,
    required this.onFollowAway,
    required this.routeRefresh,
    required this.onRouteRefresh,
    required this.privateMode,
    required this.onPrivateMode,
    required this.guest,
    required this.onSignIn,
    this.gpsOnly,
    this.onGpsOnly,
    required this.offlineReady,
    required this.citySize,
    required this.onDownloadCity,
    this.mapReady = false,
    this.mapSize,
    this.mapBusy = false,
    this.onDownloadMap,
    required this.onServer,
    this.onPassword,
    required this.onOut,
  });

  /// Where the language, the speeds and the journey switches are kept the
  /// moment one is changed.
  final Api api;
  final String server;
  final bool followAway;
  final ValueChanged<bool> onFollowAway;
  final bool routeRefresh;
  final ValueChanged<bool> onRouteRefresh;

  /// Whether searches run on the device from a downloaded city. The switch
  /// takes [onPrivateMode], which remounts the app in the new mode.
  final bool privateMode;
  final ValueChanged<bool> onPrivateMode;

  /// Without an account everything stays on this device: the sheet says so
  /// and offers [onSignIn] rather than a way out.
  final bool guest;
  final VoidCallback onSignIn;

  /// Whether a private location starts from GPS alone. Null where the
  /// platform offers no provider choice (iOS), which hides the row.
  final bool? gpsOnly;
  final ValueChanged<bool>? onGpsOnly;

  /// Whether an offline city is held, its file of [citySize] such as
  /// "18.4 MB" when known, and what fetches one when none is.
  final bool offlineReady;
  final String? citySize;
  final VoidCallback onDownloadCity;

  /// Whether the whole basemap is held as one downloaded pack, its size in
  /// [mapSize], and what fetches it when none is. Shown only in private mode,
  /// the one that draws from it. Null [onDownloadMap] hides the download row.
  final bool mapReady;
  final String? mapSize;
  final bool mapBusy;
  final VoidCallback? onDownloadMap;

  final VoidCallback onServer;

  /// Null where the service does not let a password be changed, which hides the row.
  final VoidCallback? onPassword;
  final VoidCallback onOut;

  @override
  State<AccountSheet> createState() => _AccountSheetState();
}

class _AccountSheetState extends State<AccountSheet> {
  late bool _followAway = widget.followAway;
  late bool _routeRefresh = widget.routeRefresh;
  late bool _private = widget.privateMode;
  late bool? _gpsOnly = widget.gpsOnly;
  late double _speed = widget.api.walkSpeed;
  late double? _hurry = widget.api.hurrySpeed;
  late bool _close = widget.api.closeOptions;
  late bool _timetable = widget.api.useTimetable;

  /// Hurrying starts a step above walking, or turning it on would change
  /// nothing until it is raised by hand
  void _hurryOn(bool on) => _keepHurry(on ? _hurryFrom : null);

  double get _hurryFrom =>
      _speed + 1 > hurryKmh.max ? hurryKmh.max : _speed + 1;

  void _keepHurry(double? kmh) {
    setState(() => _hurry = kmh);
    unawaited(widget.api.setHurrySpeed(kmh));
  }

  @override
  Widget build(BuildContext context) {
    final colours = material.Theme.of(context).colorScheme;
    // No row has a leading icon, as on the web: some rows with one and some
    // without made two columns of labels (A-18)
    // The same groups in the same order as the web's settings (docs/clients.md,
    // One product): who you are, the language, journeys, privacy, the server
    // and account, then signing out below a rule, never the tap next to
    // anything else
    return SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.guest)
              ListTile(title: Text(txt.guest), subtitle: Text(txt.guestHint)),
            if (widget.guest)
              ListTile(title: Text(txt.signIn), onTap: widget.onSignIn),
            // Everything on the one page, as the web's: the language chosen
            // in place, the speeds stepped and the switches flipped in their
            // rows, no sheet over this one (2026-12-23, B34)
            _Label(txt.language),
            for (final l in Lang.values)
              ListTile(
                title: Text(l == Lang.uk ? 'Українська' : 'English'),
                trailing: l == lang ? const Icon(Icons.check) : null,
                selected: l == lang,
                onTap: () {
                  useLang(l);
                  unawaited(widget.api.setLanguage(l.name));
                  setState(() {});
                },
              ),
            _Label(txt.settingsJourneys),
            // Short labels, left, each with its control at the right end and
            // its why behind an ⓘ, in the web's order
            _SpeedRow(
              label: HintedLabel(txt.walkSpeed, why: txt.walkSpeedHint),
              stepper: SpeedStepper(
                kmh: _speed,
                onChanged: (v) {
                  setState(() => _speed = v);
                  unawaited(widget.api.setWalkSpeed(v));
                },
              ),
            ),
            // Its pace on its row, before the switch, not an unlabelled
            // stepper under it; turning it on adds no row
            Padding(
              padding: const EdgeInsets.only(left: 16, right: 8),
              child: Row(
                children: [
                  Expanded(
                    child: HintedLabel(
                      txt.hurrySpeed,
                      why: txt.hurrySpeedHint,
                      onTap: () => _hurryOn(_hurry == null),
                    ),
                  ),
                  // Shown while off too, dimmed at the pace turning it on
                  // sets: the label reads with it, and turning it on moves
                  // nothing
                  IgnorePointer(
                    ignoring: _hurry == null,
                    child: Opacity(
                      opacity: _hurry == null ? 0.4 : 1,
                      child: SpeedStepper(
                        kmh: _hurry ?? _hurryFrom,
                        max: hurryKmh.max,
                        onChanged: _keepHurry,
                      ),
                    ),
                  ),
                  Switch(value: _hurry != null, onChanged: _hurryOn),
                ],
              ),
            ),
            SwitchRow(
              label: txt.closeOptions,
              why: txt.closeOptionsHint,
              value: _close,
              onChanged: (on) {
                setState(() => _close = on);
                unawaited(widget.api.setCloseOptions(on));
              },
            ),
            SwitchRow(
              label: txt.useTimetable,
              why: txt.useTimetableHint,
              value: _timetable,
              onChanged: (on) {
                setState(() => _timetable = on);
                unawaited(widget.api.setUseTimetable(on));
              },
            ),
            // In private mode nothing is searched again on its own: the fix
            // would leave the device with the search.
            if (!widget.privateMode)
              SwitchRow(
                label: txt.journeyRefresh,
                why: txt.journeyRefreshHint,
                value: _routeRefresh,
                onChanged: (on) {
                  setState(() => _routeRefresh = on);
                  widget.onRouteRefresh(on);
                },
              ),
            SwitchRow(
              label: txt.followAway,
              why: txt.followAwayHint,
              value: _followAway,
              onChanged: (on) {
                setState(() => _followAway = on);
                widget.onFollowAway(on);
              },
            ),
            _Label(txt.settingsPrivacy),
            SwitchRow(
              label: txt.privateMode,
              subtitle: txt.privateModeHint,
              value: _private,
              onChanged: (on) {
                setState(() => _private = on);
                widget.onPrivateMode(on);
              },
            ),
            // The pack the private map draws from: once held, said so; until
            // then, fetched here. Nowhere else draws from it.
            if (widget.privateMode)
              widget.mapReady
                  ? ListTile(
                      title: Text(txt.mapDownloaded),
                      subtitle: widget.mapSize == null
                          ? null
                          : Text(txt.mapOnDevice(widget.mapSize!)),
                    )
                  : ListTile(
                      title: Text(
                        widget.mapBusy
                            ? txt.downloadingMap
                            : txt.downloadMap(
                                widget.mapSize ?? txt.mapAboutSize,
                              ),
                      ),
                      subtitle: Text(txt.downloadMapHint),
                      trailing: widget.mapBusy
                          ? const SizedBox(
                              width: 24,
                              height: 24,
                              child: CircularProgressIndicator.adaptive(
                                strokeWidth: 3,
                              ),
                            )
                          : null,
                      onTap: widget.mapBusy ? null : widget.onDownloadMap,
                    ),
            // GPS alone, where the platform lets the app choose its provider.
            // Null on iOS, which has no provider choice, hides the row.
            if (widget.privateMode &&
                widget.gpsOnly != null &&
                widget.onGpsOnly != null)
              SwitchRow(
                label: txt.gpsOnly,
                why: txt.gpsOnlyHint,
                value: _gpsOnly ?? false,
                onChanged: (on) {
                  setState(() => _gpsOnly = on);
                  widget.onGpsOnly!(on);
                },
              ),
            // Nothing to report in private mode: the searches that a report
            // would send never leave the device.
            if (widget.privateMode) ListTile(title: Text(txt.privateNoReports)),
            if (!widget.offlineReady)
              ListTile(
                title: Text(txt.downloadCity),
                subtitle: Text(
                  widget.citySize == null
                      ? txt.downloadCityHint
                      : txt.cityOnDevice(widget.citySize!),
                ),
                onTap: widget.onDownloadCity,
              ),
            _Label(txt.settingsServer),
            ListTile(
              title: Text(txt.server),
              subtitle: Text(widget.server),
              onTap: widget.onServer,
            ),
            if (widget.onPassword case final onPassword?)
              ListTile(title: Text(txt.changePassword), onTap: onPassword),
            if (!widget.guest) ...[
              const Divider(height: 25),
              ListTile(
                title: Text(
                  txt.signOut,
                  style: TextStyle(color: colours.error),
                ),
                onTap: widget.onOut,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerLeft,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
      child: Text(text, style: material.Theme.of(context).textTheme.labelLarge),
    ),
  );
}

/// A label at the left and a speed's stepper at the right end
class _SpeedRow extends StatelessWidget {
  const _SpeedRow({required this.label, required this.stepper});

  final Widget label;
  final Widget stepper;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: 16, right: 8),
    child: Row(
      children: [
        Expanded(child: label),
        stepper,
      ],
    ),
  );
}
