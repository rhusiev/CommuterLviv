/// Lviv's buses, on a phone.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'src/api.dart';
import 'src/home.dart';
import 'src/sign_in.dart';
import 'src/strings.dart';
import 'src/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // The one theme is dark: the system bars take its plate, not the default
  // light strip under it
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      systemNavigationBarColor: plate,
      systemNavigationBarIconBrightness: Brightness.light,
      systemNavigationBarDividerColor: Colors.transparent,
    ),
  );
  final api = await Api.open();
  // Must run before the map builds: it settles where the basemap comes from
  // and whether the city needs an account, and a resumed session never passes
  // through the sign-in screen
  await api.health().catchError((_) => 'code');
  useLang(
    Lang.values.firstWhere((l) => l.name == api.language, orElse: phoneLang),
  );
  runApp(CommuterLvivApp(api: api));
}

class CommuterLvivApp extends StatefulWidget {
  const CommuterLvivApp({super.key, required this.api});

  final Api api;

  @override
  State<CommuterLvivApp> createState() => _CommuterLvivAppState();
}

class _CommuterLvivAppState extends State<CommuterLvivApp> {
  String? _user;

  /// Home without an account: nothing syncs and no list is asked of the
  /// server.
  bool _guest = false;
  bool _checked = false;

  /// Private mode with no city held: neither a guest home nor sign-in is any
  /// use until the device is online again.
  String? _blocked;

  @override
  void initState() {
    super.initState();
    _resume();
  }

  /// A session that survived the last run, or a remember-me cookie traded for
  /// one - or, with no session, a guest home where the server allows it. In
  /// private mode `/api/me` is asked only for the name: the cache decides the
  /// city, even signed out.
  Future<void> _resume() async {
    final mode = widget.api.searchMode;
    String? who;
    var guest = false;
    String? blocked;
    if (mode == SearchMode.private) {
      // An account action is allowed privately: know who is signed in, so
      // switching back online keeps their sets and places. A refusal or a
      // network failure still leaves a usable private home from the cache.
      try {
        who = (await widget.api.me()).username;
      } on Exception {
        // Signed out or offline: the cached city is enough, and who == null
        // leaves the account sheet offering a sign-in.
      }
      try {
        await widget.api.catalog();
        guest = who == null;
      } on Exception catch (e) {
        if (widget.api.holdsCatalog) {
          guest = who == null;
        } else {
          blocked = widget.api.failure(e);
        }
      }
    } else {
      try {
        who = (await widget.api.me()).username;
      } on ApiError catch (e) {
        if (e.unauthorised) {
          // No session: a server that needs none still lets a guest in.
          guest = !widget.api.accountsRequired;
        } else {
          guest = await _guestFromCache();
        }
      } on Exception {
        guest = await _guestFromCache();
      }
    }
    // A quick mode flip starts a second resume: only the one for the mode on
    // screen may write its answer.
    if (mounted && widget.api.searchMode == mode) {
      setState(() {
        _user = who;
        _guest = guest;
        _blocked = blocked;
        _checked = true;
      });
    }
  }

  /// A guest home off the cache, where the server lets a guest in or the
  /// device is private: offline, or signed out where no account is needed.
  Future<bool> _guestFromCache() async {
    if (widget.api.accountsRequired &&
        widget.api.searchMode != SearchMode.private) {
      return false;
    }
    try {
      await widget.api.catalog();
      return true;
    } on Exception {
      return false;
    }
  }

  /// The private-mode switch flipped in the account sheet: remount the home
  /// in the new mode, so everything starts in it, and ask again whether a
  /// session is held: a private start does not end one.
  void _modeChanged() {
    setState(() {});
    unawaited(_resume());
  }

  /// A signed-in home signs out to the sign-in screen; a guest home signs in
  /// from it. A signed-in rider's local lists go with them.
  void _signOut() {
    final who = _user;
    if (who != null) unawaited(widget.api.clearLocalSets(user: who));
    setState(() {
      _user = null;
      _guest = false;
    });
  }

  /// Sign-in as a pushed route over the guest home, so Back returns to it
  /// instead of leaving the app
  void _pushSignIn(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SignInScreen(
          api: widget.api,
          pushed: true,
          onIn: (name) {
            Navigator.of(context).pop();
            setState(() {
              _user = name;
              _guest = false;
            });
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: langChanged,
      builder: (context, _) => MaterialApp(
        title: 'CommuterLviv',
        debugShowCheckedModeBanner: false,
        theme: appTheme(),
        // Flutter's own words - Back, the screen reader's labels - follow the
        // app's language, not the phone's
        locale: Locale(lang.name),
        supportedLocales: [for (final l in Lang.values) Locale(l.name)],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: !_checked
            ? const _Splash()
            : _blocked != null
            ? _Blocked(
                text: _blocked!,
                onSignIn: () => setState(() {
                  _blocked = null;
                  _guest = false;
                }),
                onRetry: () => setState(() {
                  _checked = false;
                  _resume();
                }),
              )
            : _user == null && !_guest
            ? SignInScreen(
                api: widget.api,
                onIn: (name) => setState(() {
                  _user = name;
                  _guest = false;
                }),
              )
            : HomeScreen(
                api: widget.api,
                username: _user,
                onOut: _signOut,
                onModeChanged: _modeChanged,
                onPushSignIn: _pushSignIn,
                key: ValueKey('${_user ?? 'guest'}-${widget.api.searchMode}'),
              ),
      ),
    );
  }
}

/// Private mode with no city held: what is wrong, and the two ways out - try
/// again once online, or sign in instead.
class _Blocked extends StatelessWidget {
  const _Blocked({
    required this.text,
    required this.onSignIn,
    required this.onRetry,
  });

  final String text;
  final VoidCallback onSignIn;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('CommuterLviv')),
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(text),
            const SizedBox(height: 12),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                FilledButton.tonal(
                  onPressed: onSignIn,
                  child: Text(txt.signIn),
                ),
                const SizedBox(width: 12),
                FilledButton.tonal(
                  onPressed: onRetry,
                  child: Text(txt.tryAgain),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Splash extends StatelessWidget {
  const _Splash();

  @override
  Widget build(BuildContext context) =>
      const Scaffold(body: Center(child: CircularProgressIndicator.adaptive()));
}
