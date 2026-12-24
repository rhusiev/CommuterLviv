/// Ukrainian and English, switchable while the app is running. `txt` is a
/// top-level value read in `build`, and `langChanged` rebuilds from the root
/// once it has moved.
library;

import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/foundation.dart' show ValueNotifier;

import 'models.dart' show Prefer;

enum Lang { uk, en }

class Strings {
  const Strings({
    required this.signIn,
    required this.tagline,
    required this.inviteCode,
    required this.inviteHint,
    required this.username,
    required this.password,
    required this.passwordHint,
    required this.changePassword,
    required this.currentPassword,
    required this.newPassword,
    required this.passwordChanged,
    required this.stayIn,
    required this.createAccount,
    required this.join,
    required this.haveAccount,
    required this.wantAccount,
    required this.haveInvite,
    required this.map,
    required this.mine,
    required this.lines,
    required this.onlyWatched,
    required this.onMapOf,
    required this.watchAll,
    required this.watchNone,
    required this.setsMenu,
    required this.nearLines,
    required this.nothingNearLines,
    required this.noneWatched,
    required this.noneWatchedFiltered,
    required this.noLinesMatch,
    required this.clearFilter,
    required this.noMoreToday,
    required this.recentLines,
    required this.otherWay,
    required this.towards,
    required this.noLineStops,
    required this.vehicleHere,
    required this.mapStyle,
    required this.themeNames,
    required this.server,
    required this.signOut,
    required this.routes,
    required this.kinds,
    required this.everyLine,
    required this.layers,
    required this.attributions,
    required this.account,
    required this.findStop,
    required this.tryAgain,
    required this.offlineLabel,
    required this.privateNoCity,
    required this.filterRoutes,
    required this.clear,
    required this.saveAsSet,
    required this.setChanged,
    required this.updateSet,
    required this.nameSet,
    required this.rename,
    required this.delete,
    required this.deleteNamed,
    required this.deleteSet,
    required this.deleteSetNamed,
    required this.renameSetNamed,
    required this.places,
    required this.savePlace,
    required this.getHere,
    required this.namePlace,
    required this.thisPlace,
    required this.savePlaceAs,
    required this.placeNameTaken,
    required this.replace,
    required this.toHere,
    required this.fromHere,
    required this.nearHere,
    required this.nearStop,
    required this.nothingNearHere,
    required this.saved,
    required this.mineStops,
    required this.minePlaces,
    required this.saveHow,
    required this.foundStops,
    required this.foundPlaces,
    required this.noSearch,
    required this.nearMe,
    required this.nothingNear,
    required this.nothingFound,
    required this.noStopFound,
    required this.savedToggle,
    required this.searchSaved,
    required this.searchRecent,
    required this.noSavedYet,
    required this.howToSave,
    required this.noSavedMatch,
    required this.noRecentYet,
    required this.howRecent,
    required this.noRecentMatch,
    required this.placesNeedConnection,
    required this.traffic,
    required this.trafficHint,
    required this.everyLineHint,
    required this.hideStops,
    required this.showStops,
    required this.blur,
    required this.blurHint,
    required this.lowFloorSetting,
    required this.lowFloorHint,
    required this.lowFloor,
    required this.doubtStuck,
    required this.doubtSilent,
    required this.fleet,
    required this.lastSeen,
    required this.seconds,
    required this.followVehicle,
    required this.recentSearches,
    required this.firstDeparture,
    required this.lastDeparture,
    required this.everyMinutes,
    required this.lineHoursHint,
    required this.nextAtStop,
    required this.nextAtStopWhy,
    required this.leftOut,
    required this.departAt,
    required this.preferBy,
    required this.quietPart,
    required this.saveHere,
    required this.cancel,
    required this.save,
    required this.use,
    required this.sets,
    required this.activeSet,
    required this.noSets,
    required this.pin,
    required this.unpin,
    required this.pinnedIn,
    required this.pinnedStop,
    required this.savedPlaceIn,
    required this.savedPlace,
    required this.savedSet,
    required this.undo,
    required this.callsHere,
    required this.dueNext,
    required this.stopCode,
    required this.showDepartures,
    required this.nothingDue,
    required this.lineEnds,
    required this.pickALine,
    required this.pinAStop,
    required this.language,
    required this.settings,
    required this.settingsJourneys,
    required this.settingsPrivacy,
    required this.settingsServer,
    required this.noBasemap,
    required this.faceNorth,
    required this.zoomIn,
    required this.zoomOut,
    required this.whereAmI,
    required this.noLocation,
    required this.renewed,
    required this.quietTitle,
    required this.quietDetail,
    required this.plannerPreparing,
    required this.stopsAhead,
    required this.vehicleGone,
    required this.onIt,
    required this.onItHint,
    required this.aboard,
    required this.done,
    required this.editEnds,
    required this.now,
    required this.oneMinute,
    required this.plan,
    required this.from,
    required this.to,
    required this.tapMap,
    required this.pointOnMap,
    required this.awayFrom,
    required this.useHere,
    required this.hereAt,
    required this.swap,
    required this.findJourney,
    required this.setBothEnds,
    required this.sameEnds,
    required this.searching,
    required this.noJourney,
    required this.alreadyThere,
    required this.searchHint,
    required this.report,
    required this.reportNote,
    required this.reported,
    required this.send,
    required this.toDoor,
    required this.prefer,
    required this.schedulePart,
    required this.chooseOnMap,
    required this.hidePanel,
    required this.showPanel,
    required this.walkSpeed,
    required this.walkSpeedHint,
    required this.hurrySpeed,
    required this.hurrySpeedHint,
    required this.useTimetable,
    required this.useTimetableHint,
    required this.timetableWhy,
    required this.offNoRide,
    required this.offTooFar,
    required this.onNoRide,
    required this.noRideNow,
    required this.off,
    required this.closeOptions,
    required this.closeOptionsHint,
    required this.hurry,
    required this.hurryHint,
    required this.hurryAt,
    required this.paceHint,
    required this.slower,
    required this.faster,
    required this.alsoOptionHint,
    required this.showJourney,
    required this.showLine,
    required this.lineOf,
    required this.watchRoute,
    required this.unwatchRoute,
    required this.searchAgain,
    required this.today,
    required this.otherDay,
    required this.otherDayTitle,
    required this.weekdays,
    required this.monthShort,
    required this.close,
    required this.leaveTime,
    required this.earlier,
    required this.later,
    required this.clearTime,
    required this.timeNeeded,
    required this.setTimeFirst,
    required this.pastTimeFirst,
    required this.badTime,
    required this.lastKindWhy,
    required this.saveNeedsLine,
    required this.tomorrow,
    required this.backups,
    required this.backupsWhy,
    required this.backupsOutline,
    required this.noBackup,
    required this.moreBackups,
    required this.moreActions,
    required this.scheduleWhy,
    required this.terminusPart,
    required this.terminusWhy,
    required this.quietWhy,
    required this.wholeWalk,
    required this.follow,
    required this.followingIt,
    required this.followHint,
    required this.followAbout,
    required this.endFollow,
    required this.endFollowing,
    required this.followLaterTitle,
    required this.followLaterBody,
    required this.noTimetable,
    required this.allBut,
    required this.onlyKind,
    required this.backToUsual,
    required this.paceWhy,
    required this.rideHeading,
    required this.walkHeading,
    required this.journeyOptions,
    required this.locating,
    required this.walkTo,
    required this.walkHome,
    required this.waitAt,
    required this.showSteps,
    required this.hideSteps,
    required this.dueIn,
    required this.offAt,
    required this.offSoon,
    required this.toGo,
    required this.passedStop,
    required this.offTheWay,
    required this.laterThanPlanned,
    required this.showJourneys,
    required this.hurryNow,
    required this.hurryAhead,
    required this.noLonger,
    required this.missedRide,
    required this.findAnother,
    required this.planAgain,
    required this.followAway,
    required this.followAwayHint,
    required this.journeyRefresh,
    required this.journeyRefreshHint,
    required this.privateMode,
    required this.privateModeHint,
    required this.privateChip,
    required this.liveAsOf,
    required this.gpsOnly,
    required this.gpsOnlyHint,
    required this.privateNoReports,
    required this.downloadCity,
    required this.downloadCityHint,
    required this.cityOnDevice,
    required this.downloadMap,
    required this.downloadMapHint,
    required this.mapOnDevice,
    required this.mapAboutSize,
    required this.mapDownloaded,
    required this.downloadingMap,
    required this.guest,
    required this.guestHint,
    required this.journeyUpdated,
    required this.followChannel,
    required this.alertChannel,
    required this.arrived,
    required this.arrivedAt,
    required this.followEnded,
    required this.metres,
    required this.away,
    required this.km,
    required this.walkLeg,
    required this.waitLeg,
    required this.rideLeg,
    required this.wait,
    required this.changeCount,
    required this.changeAt,
    required this.backupCount,
    required this.shortDay,
    required this.minutes,
    required this.kmh,
    required this.alsoOption,
    required this.unreachable,
  });

  final String signIn;
  final String tagline;
  final String inviteCode;
  final String inviteHint;
  final String username;
  final String password;
  final String passwordHint;
  final String changePassword;
  final String currentPassword;
  final String newPassword;

  /// Said once the service has taken it, and signed every other device out.
  final String passwordChanged;
  final String stayIn;
  final String createAccount;
  final String join;
  final String haveAccount;
  final String wantAccount;
  final String haveInvite;
  final String map;
  final String mine;

  /// The routes, and one line of them open; "Lines" so it does not read as the
  /// journey tab in Ukrainian, which is "Шлях" there too
  final String lines;
  final String onlyWatched;
  final String Function(int n, int of) onMapOf;
  final String watchAll;
  final String watchNone;
  final String setsMenu;
  final String nearLines;
  final String Function(int metres) nothingNearLines;
  final String noneWatched;
  final String noneWatchedFiltered;
  final String noLinesMatch;
  final String clearFilter;
  final String noMoreToday;
  final String recentLines;
  final String otherWay;

  /// The way a line runs, by its last stop's name.
  final String Function(String stop) towards;
  final String noLineStops;
  final String vehicleHere;
  final String mapStyle;

  /// Each basemap's name, by its [MapTheme.id].
  final Map<String, String> themeNames;
  final String server;
  final String signOut;
  final String routes;

  /// Headings over the route chips, by `TransitRoute.type`
  final Map<String, String> kinds;

  final String everyLine;
  final String layers;

  /// The map's ⓘ, which opens the credits for its data and tiles
  final String attributions;
  final String account;
  final String findStop;
  final String tryAgain;

  /// Shown while the socket is away and a journey is followed: times are
  /// the timetable's, not tracked.
  final String offlineLabel;
  final String privateNoCity;
  final String filterRoutes;
  final String clear;
  final String saveAsSet;

  /// Beside a set's name when what is watched no longer matches it
  final String setChanged;
  final String Function(String name) updateSet;

  final String nameSet;
  final String rename;
  final String delete;
  final String Function(String name) deleteNamed;

  /// A set's delete, asked on its row, and its two icon buttons' names
  final String deleteSet;
  final String Function(String name) deleteSetNamed;
  final String Function(String name) renameSetNamed;
  final String places;
  final String savePlace;

  /// Plans the way to a place shown on the map
  final String getHere;
  final String namePlace;

  /// A point held on the map, and what its sheet offers for it
  final String thisPlace;
  final String savePlaceAs;

  /// A rename refused, or a save asked first: the name is a place's identity
  /// on the server, so a second place of that name would replace the first
  final String placeNameTaken;
  final String replace;
  final String toHere;
  final String fromHere;
  final String nearHere;

  /// A point nothing names, called by the stop near it
  final String Function(String stop) nearStop;
  final String nothingNearHere;
  final String saved;

  /// The switch between the account's lists: its pinned stops, its places
  final String mineStops;
  final String minePlaces;

  /// Where places get saved from, for an empty list of them
  final String saveHow;

  final String foundStops;
  final String foundPlaces;
  final String noSearch;
  final String nearMe;
  final String nothingNear;
  final String nothingFound;
  final String noStopFound;
  final String savedToggle;
  final String searchSaved;
  final String searchRecent;
  final String noSavedYet;
  final String howToSave;
  final String noSavedMatch;
  final String noRecentYet;
  final String howRecent;
  final String noRecentMatch;
  final String placesNeedConnection;
  final String traffic;
  final String trafficHint;
  final String everyLineHint;
  final String hideStops;
  final String showStops;
  final String blur;
  final String blurHint;
  final String lowFloorSetting;
  final String lowFloorHint;
  final String lowFloor;
  final String Function(String route) doubtStuck;
  final String Function(String route) doubtSilent;
  final String Function(String number) fleet;
  final String Function(String ago) lastSeen;
  final String Function(int n) seconds;
  final String followVehicle;
  final String recentSearches;
  final String Function(String at) firstDeparture;
  final String Function(String at, {bool nextDay}) lastDeparture;
  final String Function(int n) everyMinutes;
  final String lineHoursHint;
  final String nextAtStop;

  /// Why [nextAtStop]'s times can go back and forth, said on a tap.
  final String nextAtStopWhy;
  final String Function(String kinds) leftOut;
  final String departAt;
  final String preferBy;

  /// The timetable on a line nothing has been seen running on.
  final String quietPart;
  final String saveHere;
  final String cancel;
  final String save;
  final String use;
  final String sets;
  final String activeSet;

  /// Where sets are made, for an empty list of them
  final String noSets;
  final String pin;
  final String unpin;

  /// Says a stop was pinned and where it went
  final String Function(String stop) pinnedIn;

  /// A pin said on the Mine tab, which shows where it went
  final String Function(String stop) pinnedStop;
  final String Function(String name) savedPlaceIn;

  /// A place saved said on the Mine tab
  final String Function(String name) savedPlace;
  final String Function(String name) savedSet;
  final String undo;
  final String callsHere;
  final String dueNext;
  final String stopCode;
  final String showDepartures;
  final String nothingDue;
  final String lineEnds;
  final String pickALine;
  final String pinAStop;
  final String language;
  final String settings;

  /// The settings' groups, in both clients' order after the language
  final String settingsJourneys;
  final String settingsPrivacy;
  final String settingsServer;
  final String noBasemap;
  final String faceNorth;
  final String zoomIn;
  final String zoomOut;
  final String whereAmI;

  /// Location refused or switched off: the phone does not say which to the app.
  final String noLocation;

  /// The service moved to new routes and timetables while the app was open.
  final String renewed;

  /// Too few vehicles report for what the timetable has running.
  final String quietTitle;
  final String quietDetail;

  final String plannerPreparing;
  final String stopsAhead;
  final String vehicleGone;
  final String onIt;
  final String onItHint;
  final String aboard;
  final String done;
  final String editEnds;
  final String now;
  final String oneMinute;
  final String plan;
  final String from;
  final String to;
  final String tapMap;
  final String pointOnMap;

  /// A saved place further than a stop names it by: how far from the
  /// nearest, such as "1.2 km from Opera"
  final String Function(String away, String stop) awayFrom;
  final String useHere;
  final String Function(String time) hereAt;
  final String swap;
  final String findJourney;
  final String setBothEnds;

  /// Under a waiting Find, both ends being one place
  final String sameEnds;
  final String searching;
  final String noJourney;
  final String alreadyThere;
  final String searchHint;
  final String report;
  final String reportNote;
  final String reported;
  final String send;
  final String toDoor;
  final String Function(Prefer p) prefer;
  final String schedulePart;
  final String chooseOnMap;
  final String hidePanel;
  final String showPanel;
  final String walkSpeed;
  final String walkSpeedHint;
  final String hurrySpeed;
  final String hurrySpeedHint;
  final String useTimetable;
  final String useTimetableHint;

  /// Beside the switch for one journey, in the planner's options.
  final String timetableWhy;

  /// No ride found because the timetable is off
  final String offNoRide;

  /// No ride found because it is too early to track any, and the timetable is off
  final String offTooFar;

  /// No ride found though the timetable was just turned on for it
  final String onNoRide;

  /// Above a walk alone, found with the timetable on
  final String noRideNow;
  final String off;
  final String closeOptions;
  final String closeOptionsHint;
  final String hurry;
  final String hurryHint;

  /// Hurrying, and the [pace] that catches the bus with time to spare
  final String Function(String pace) hurryAt;
  final String paceHint;
  final String slower;
  final String faster;
  final String alsoOptionHint;
  final String showJourney;
  final String showLine;

  /// What the body of a route chip is called for [route], read out by a screen reader.
  /// A route named as a rider says it, "Bus 1": its kind and number
  final String Function(String type, String number) lineOf;
  final String Function(String type, String number) watchRoute;
  final String Function(String type, String number) unwatchRoute;
  final String searchAgain;
  final String today;

  /// Opens the days after tomorrow the server plans for.
  final String otherDay;

  /// Heads the days it opens.
  final String otherDayTitle;

  /// Heads the day grid's columns, Monday first.
  final List<String> weekdays;

  /// Over a month's first day in that grid.
  final String Function(DateTime day) monthShort;
  final String close;

  /// The time field's name, said by a screen reader.
  final String leaveTime;

  final String earlier;
  final String later;
  final String clearTime;

  /// In the empty time field: a later day has no now to leave at.
  final String timeNeeded;

  /// Under a waiting Find, as [setBothEnds].
  final String setTimeFirst;
  final String pastTimeFirst;

  /// Beside a time field holding what is not a time.
  final String badTime;

  /// Why the last vehicle type ridden stays on, said on a tap.
  final String lastKindWhy;

  /// Why saving a set is off: nothing is watched to save.
  final String saveNeedsLine;
  final String tomorrow;
  final String backups;
  final String backupsWhy;
  final String backupsOutline;
  final String noBackup;
  final String Function(int more) moreBackups;
  final String moreActions;
  final String scheduleWhy;
  final String terminusPart;
  final String terminusWhy;
  final String quietWhy;
  final String wholeWalk;
  final String follow;

  /// Marks the option of the journey followed now, where Follow stood
  final String followingIt;
  final String followHint;

  /// The label of the ⓘ beside Follow, which says [followHint].
  final String followAbout;
  final String endFollow;
  final String endFollowing;

  /// Asked before following a journey planned for later: when it leaves.
  /// [ahead] days from today; [day] names a day past tomorrow.
  final String Function(int ahead, String day, String time) followLaterTitle;
  final String followLaterBody;
  final String noTimetable;

  /// The filters' summary when some vehicle types are left out: it names
  /// what is still ridden, never the left-out types alone, which read as
  /// the only ones chosen. [allBut] takes the vehicle type ids left out.
  final String Function(Iterable<String> kinds) allBut;
  final String Function(String kind) onlyKind;
  final String Function(String kmh) backToUsual;
  final String paceWhy;
  final String rideHeading;

  /// Heads the options' pace, as [rideHeading] heads what is ridden.
  final String walkHeading;
  final String journeyOptions;
  final String locating;
  final String Function(String stop) walkTo;
  final String walkHome;
  final String Function(String stop) waitAt;
  final String showSteps;
  final String hideSteps;
  final String Function(String when) dueIn;
  final String Function(String stop) offAt;
  final String Function(String stop) offSoon;
  final String Function(String distance) toGo;
  final String passedStop;
  final String offTheWay;

  /// The next ride to board leaves this much later than the plan said
  final String Function(String time) laterThanPlanned;
  final String showJourneys;

  /// What the watch on the next connection says: hurry while walking to it,
  /// a change ahead that needs hurrying, or a ride that will be missed
  final String Function(String route, String left) hurryNow;
  final String Function(String route, String stop) hurryAhead;
  final String noLonger;
  final String Function(String route, String stop) missedRide;
  final String findAnother;
  final String planAgain;

  /// The switch that keeps a journey followed with the app off the screen
  final String followAway;
  final String followAwayHint;

  /// The switch that searches a followed journey again as it goes
  final String journeyRefresh;
  final String journeyRefreshHint;

  /// Said on the card when that search changed the route
  final String journeyUpdated;

  /// The switch that plans on the device from a downloaded city instead of
  /// asking the server, sending no location, destination or saved data.
  final String privateMode;
  final String privateModeHint;

  /// The pill shown over the map while private mode is on.
  final String privateChip;

  /// Under the private chip, once a snapshot is held: how live the map is.
  final String Function(String time) liveAsOf;

  /// The switch that starts a private location from GPS alone, Android only.
  final String gpsOnly;
  final String gpsOnlyHint;

  /// Said in private mode, where a search leaves nothing to report.
  final String privateNoReports;

  /// Fetches the offline city the private planner runs on.
  final String downloadCity;
  final String downloadCityHint;

  /// The bundle held on this device, of [size] such as "18.4 MB".
  final String Function(String size) cityOnDevice;

  /// Fetches the whole basemap in one file for private mode.
  final String Function(String size) downloadMap;
  final String downloadMapHint;

  /// The pack held on this device, of [size] such as "16.0 MB".
  final String Function(String size) mapOnDevice;

  /// What the pack's size reads as before it is known: the pack is ~16 MB.
  final String mapAboutSize;

  /// The pack is held, so the private map draws with no per-tile request.
  final String mapDownloaded;

  /// The pack is on its way down now.
  final String downloadingMap;

  /// No account: everything stays on this device and nothing syncs.
  final String guest;
  final String guestHint;

  /// Names of the notification channels, as the phone's settings list them
  final String followChannel;
  final String alertChannel;
  final String arrived;

  /// Arrived, the place named.
  final String Function(String place) arrivedAt;

  /// Said with an Undo once following is ended.
  final String followEnded;
  final String Function(int metres) metres;

  /// How far a stop is, in metres under a kilometre and in kilometres to
  /// 0.1 past it, a whole one without its ".0": the web's `away`
  final String Function(int metres) away;
  final String Function(double km) km;
  final String Function(int minutes) walkLeg;
  final String Function(int minutes) waitLeg;
  final String Function(int minutes) rideLeg;
  final String wait;
  final String Function(int changes) changeCount;
  final String Function(String stops) changeAt;
  final String Function(int backups) backupCount;
  final String Function(DateTime day) shortDay;
  final String Function(int minutes) minutes;
  final String Function(double kmh) kmh;
  final String Function(int option) alsoOption;
  final String Function(String server) unreachable;
}

const _en = Strings(
  signIn: 'Sign in',
  tagline: 'Live buses, trams and trolleybuses in Lviv',
  inviteCode: 'Invite code',
  inviteHint: 'The last part of the link you were sent',
  username: 'Username',
  password: 'Password',
  passwordHint: 'At least 10 characters',
  changePassword: 'Change password',
  currentPassword: 'Current password',
  newPassword: 'New password',
  passwordChanged: 'Password changed - every other device is signed out',
  stayIn: 'Stay signed in on this device',
  createAccount: 'Create the account',
  join: 'Join',
  haveAccount: 'I already have an account',
  wantAccount: 'Create an account',
  haveInvite: 'I have an invite code',
  map: 'Map',
  mine: 'Mine',
  lines: 'Lines',
  onlyWatched: 'Watched only',
  onMapOf: _enOnMapOf,
  watchAll: 'Watch every line',
  watchNone: 'Watch none',
  setsMenu: 'Sets',
  nearLines: 'Near me',
  nothingNearLines: _enNothingNearLines,
  noneWatched: 'Nothing watched yet. Tap the eye beside a line to watch it.',
  noneWatchedFiltered:
      'Nothing watched yet. Turn off Watched only to pick a line.',
  noLinesMatch: 'No lines match that filter',
  clearFilter: 'Clear filter',
  noMoreToday: 'No more vehicles today',
  recentLines: 'Opened lately',
  otherWay: 'The other direction',
  towards: _enTowards,
  noLineStops: 'The stops of this line are not known',
  vehicleHere: 'A vehicle heading here',
  mapStyle: 'Map style',
  themeNames: {
    'colorful-dark': 'Colorful dark',
    'natural-dark': 'Natural dark',
    'muted-dark': 'Muted dark',
    'gray-dark': 'Gray dark',
    'colorful': 'Colorful',
    'natural': 'Natural',
    'muted': 'Muted',
    'gray': 'Gray',
  },
  server: 'Server',
  signOut: 'Sign out',
  routes: 'Lines',
  kinds: {'bus': 'Buses', 'tram': 'Trams', 'trolleybus': 'Trolleybuses'},
  everyLine: 'Every line',
  layers: 'Layers',
  attributions: 'Attributions',
  account: 'Account',
  findStop: 'Stop or place',
  tryAgain: 'Try again',
  offlineLabel: 'Offline – scheduled times',
  privateNoCity: 'Private mode: the offline city is not downloaded yet',
  filterRoutes: 'Filter lines',
  clear: 'Clear',
  saveAsSet: 'Save as a set',
  setChanged: 'edited',
  updateSet: _enUpdateSet,
  nameSet: 'Name this set',
  rename: 'Rename',
  delete: 'Delete',
  deleteNamed: _enDeleteNamed,
  deleteSet: 'Delete this set',
  deleteSetNamed: _enDeleteSetNamed,
  renameSetNamed: _enRenameSetNamed,
  places: 'Saved places',
  savePlace: 'Save this place',
  getHere: 'Journey to here',
  namePlace: 'Name this place',
  thisPlace: 'This place',
  savePlaceAs: 'Save this place...',
  placeNameTaken: 'A place with that name is already saved',
  replace: 'Replace',
  toHere: 'Journey to here',
  fromHere: 'Journey from here',
  nearHere: 'Stops near here',
  nearStop: _enNearStop,
  nothingNearHere: 'No stop within 2 km of this place',
  saved: 'Saved',
  mineStops: 'Stops',
  minePlaces: 'Places',
  saveHow: 'No places saved yet. Hold a point on the map, or use Save this place in From or To on the Journey tab.',
  foundStops: 'Stops',
  foundPlaces: 'Places',
  noSearch: 'Place search is unavailable',
  nearMe: 'Stops near me',
  nothingNear: 'No stop within 2 km of where you are',
  nothingFound: 'No stop or place by that name',
  noStopFound: 'No stop by that name',
  savedToggle: 'Saved',
  searchSaved: 'Search saved places',
  searchRecent: 'Search recent picks',
  noSavedYet: 'No saved place yet',
  howToSave: 'Hold a point on the map, or use Save this place in From or To on the Journey tab',
  noSavedMatch: 'No saved place by that name',
  noRecentYet: 'Nothing picked yet',
  howRecent: 'Stops and places you pick in a search are kept here, on this device only',
  noRecentMatch: 'No recent pick by that name',
  placesNeedConnection: 'Places need a connection',
  traffic: 'Traffic',
  trafficHint: 'Only on streets where enough trams and buses ran lately',
  everyLineHint: 'Draw every line, not only the lines watched',
  hideStops: 'Hide the stops, keeping the line on the map',
  showStops: 'Show the stops',
  blur: 'Blur behind panels',
  blurHint: 'Soften the map behind panels',
  lowFloorSetting: 'Mark low-floor vehicles',
  lowFloorHint: 'A wheelchair mark on vehicles described as low-floor',
  lowFloor: 'Low floor',
  doubtStuck: _enDoubtStuck,
  doubtSilent: _enDoubtSilent,
  fleet: _fleet,
  lastSeen: _enLastSeen,
  seconds: _enSeconds,
  followVehicle: 'Keep it in the middle of the map',
  recentSearches: 'Recent',
  firstDeparture: _enFirst,
  lastDeparture: _enLast,
  everyMinutes: _enEvery,
  lineHoursHint: 'By the timetable, from the first stop in this direction',
  nextAtStop: 'Next vehicle at each stop',
  nextAtStopWhy: 'The times need not run in order down the line: each is for whichever vehicle comes next to that stop. A clock marks a time from the timetable, while the vehicle finishes its previous trip. The vehicle\'s icon marks the stop it heads for.',
  leftOut: _enLeftOut,
  departAt: 'Leave',
  preferBy: 'Order',
  quietPart: 'Line unseen',
  saveHere: 'Save',
  cancel: 'Cancel',
  save: 'Save',
  use: 'Use',
  sets: 'Sets',
  activeSet: 'Active',
  noSets:
      'No sets yet. Watch some lines and save them as a set in the Lines tab.',
  pin: 'Pin',
  unpin: 'Unpin',
  pinnedIn: _enPinnedIn,
  pinnedStop: _enPinnedStop,
  savedPlaceIn: _enSavedPlaceIn,
  savedPlace: _enSavedPlace,
  savedSet: _enSavedPlace,
  undo: 'Undo',
  callsHere: 'Every line here',
  dueNext: 'Due next',
  stopCode: 'Stop code',
  showDepartures: 'Show departures',
  nothingDue: 'No vehicle due here right now',
  lineEnds: 'The line ends here',
  pickALine: 'Pick a line to see it moving',
  pinAStop: 'Nothing pinned yet. Open a stop and pin it with the pushpin.',
  language: 'Language',
  settings: 'Settings',
  settingsJourneys: 'Journeys',
  settingsPrivacy: 'Privacy',
  settingsServer: 'Server and account',
  noBasemap: 'The basemap would not load',
  faceNorth: 'Face north',
  zoomIn: 'Zoom in',
  zoomOut: 'Zoom out',
  whereAmI: 'Where I am',
  noLocation: "Location is off or not allowed for the app - turn it on in the phone's settings",
  renewed: "The city's routes and timetables were updated",
  quietTitle: 'Possibly an air raid alert',
  quietDetail:
      'Few vehicles are reporting where they are, so positions and arrival '
      'times may be missing or off',
  plannerPreparing:
      'The journey planner is getting ready - try again in a few minutes',
  plan: 'Journey',
  from: 'From',
  to: 'To',
  tapMap: 'Tap the map',
  pointOnMap: 'Point on the map',
  awayFrom: _enAwayFrom,
  useHere: 'Where I am',
  hereAt: _enHereAt,
  swap: 'Swap',
  findJourney: 'Find a journey',
  setBothEnds: 'Set both ends first',
  sameEnds: 'From and To are the same place',
  searching: 'Looking for a journey',
  noJourney: 'No journey found',
  alreadyThere: 'You are already there',
  searchHint: 'Type a stop or place name, or use Stops near me',
  report: 'Send the results and live data to the developers',
  reportNote:
      'What looks wrong? Optional. The search and the live data it ran on '
      'are sent with it.',
  reported: 'Reported, thank you',
  send: 'Send',
  toDoor: 'To the destination',
  prefer: _enPrefer,
  schedulePart: 'Timetable',
  chooseOnMap: 'Choose on the map',
  hidePanel: 'Hide, keeping the journey on the map',
  showPanel: 'Show the journey',
  walkSpeed: 'Walking speed',
  walkSpeedHint: 'Your pace on flat ground; hills are taken into account',
  hurrySpeed: 'Hurry at',
  hurrySpeedHint:
      'Offers a bus you would miss by seconds, at this hurrying pace',
  useTimetable: 'Use the timetable',
  useTimetableHint: 'Adds timetable times where no vehicle is tracked yet',
  timetableWhy: 'For this journey only. Adds timetable times where no vehicle is tracked yet. Your usual choice is in Settings',
  offNoRide: 'No tracked ride found. The timetable is off',
  offTooFar: 'No ride found. Vehicles are tracked only about 45\u00a0min ahead, and the timetable is off',
  onNoRide: 'No ride on the timetable either',
  noRideNow: 'No ride at this time',
  off: 'off',
  closeOptions: 'Show close options',
  closeOptionsHint:
      'Journeys a few minutes behind the best, from another stop or line',
  hurry: 'Hurry',
  hurryHint: 'Only hurrying to the first stop catches this bus',
  hurryAt: _enHurryAt,
  paceHint: 'Walk at least this fast to be at the stop with time to spare, in case the bus comes early',
  slower: 'Slower',
  faster: 'Faster',
  alsoOptionHint: 'This journey is also among the options',
  showJourney: 'Show this journey on the map',
  showLine: 'Show this line',
  lineOf: _enLineOf,
  watchRoute: _enWatchRoute,
  unwatchRoute: _enUnwatchRoute,
  searchAgain: 'That search is no longer held; search again',
  today: 'Today',
  otherDay: 'Other day…',
  otherDayTitle: 'Other day',
  weekdays: ['Mo', 'Tu', 'We', 'Th', 'Fr', 'Sa', 'Su'],
  monthShort: _enMonth,
  close: 'Close',
  leaveTime: 'Time to leave, 24 h',
  earlier: '15 min earlier',
  later: '15 min later',
  clearTime: 'Clear the time',
  timeNeeded: 'Set a time',
  setTimeFirst: 'Set a time to leave first',
  pastTimeFirst: 'That time has passed today',
  badTime: 'Use 24 h, like 07:30',
  lastKindWhy: 'At least one type stays on: there would be nothing to ride',
  saveNeedsLine: 'Tap the eye beside a line to watch it, then save',
  tomorrow: 'Tomorrow',
  backups: 'Backups',
  backupsWhy: 'Later journeys if you miss a ride, within 45 min of it. The highlighted one is your plan',
  backupsOutline: 'An outlined badge: a ride already in your plan',
  noBackup: 'None within 45 minutes',
  moreBackups: _enMoreBackups,
  moreActions: 'More actions',
  scheduleWhy:
      'No vehicle tracked for this ride yet - the time is from the timetable',
  terminusPart: 'Next trip',
  terminusWhy: 'The vehicle has not set off on this trip yet - the time is estimated from when this line usually leaves its first stop',
  quietWhy: 'Timetabled, but nothing on this line has been seen for an hour. It may not be running.',
  wholeWalk: 'Walk all the way',
  follow: 'Follow it',
  followingIt: 'Following',
  followAbout: 'What following sends',
  followHint:
      'Says what to do next. Your position stays on this device, unless you '
      'ask for other journeys or turn journey updates on',
  endFollow: 'End',
  followLaterTitle: _enFollowLaterTitle,
  followLaterBody: 'Following now takes the next ride today instead. Or come back nearer the time.',
  noTimetable: 'No timetable',
  allBut: _enAllBut,
  onlyKind: _enOnlyKind,
  backToUsual: _enBackToUsual,
  paceWhy: 'For this journey only. Your usual speed is in Settings',
  rideHeading: 'Ride',
  walkHeading: 'Walk',
  journeyOptions: 'Journey options',
  endFollowing: 'End following?',
  locating: 'Finding where you are',
  walkTo: _enWalkTo,
  walkHome: 'Walk to the destination',
  waitAt: _enWaitAt,
  showSteps: 'Show every step of the journey',
  hideSteps: 'Hide the steps',
  dueIn: _enDueIn,
  offAt: _enOffAt,
  offSoon: _enOffSoon,
  toGo: _enToGo,
  passedStop: 'You have passed your stop',
  offTheWay: 'You are off the planned journey',
  laterThanPlanned: _enLaterThanPlanned,
  showJourneys: 'Show other journeys',
  hurryNow: _enHurryNow,
  hurryAhead: _enHurryAhead,
  noLonger: 'This journey no longer works',
  missedRide: _enMissedRide,
  findAnother: 'Find another journey',
  planAgain: 'Search again',
  followAway: 'Follow with the app closed',
  followAwayHint: 'The next step in a notification, with the screen off',
  journeyRefresh: 'Keep the journey updated',
  journeyRefreshHint:
      'Searches again every 30 s while following. Sends your position',
  journeyUpdated: 'Journey updated',
  privateMode: 'Private mode',
  privateModeHint: 'Sends no location or destination, syncs nothing. Plans and draws from the downloaded city',
  privateChip: 'Private - planned on this device',
  liveAsOf: _enLiveAsOf,
  gpsOnly: 'GPS only',
  gpsOnlyHint: 'No Google network location: slower first fix, worse indoors, the same outdoors. Android only',
  privateNoReports:
      'Reports are off in private mode. Switch to online to report a search.',
  downloadCity: 'Download city data',
  downloadCityHint: 'For plans and times without a connection',
  cityOnDevice: _enCityOnDevice,
  downloadMap: _enDownloadMap,
  downloadMapHint:
      'The whole basemap in one file, drawn with no per-tile request',
  mapOnDevice: _enMapOnDevice,
  mapAboutSize: 'about 16 MB',
  mapDownloaded: 'Map downloaded',
  downloadingMap: 'Downloading the map…',
  guest: 'Guest',
  guestHint: 'Nothing is synced',
  followChannel: 'Journey being followed',
  alertChannel: 'When to get off',
  arrived: 'You have arrived',
  arrivedAt: _enArrivedAt,
  followEnded: 'Following ended',
  metres: _enMetres,
  away: _enAway,
  km: _enKm,
  walkLeg: _enWalkLeg,
  waitLeg: _enWaitLeg,
  rideLeg: _enRideLeg,
  wait: 'Wait',
  changeCount: _enChangeCount,
  changeAt: _enChangeAt,
  backupCount: _enBackupCount,
  shortDay: _enShortDay,
  stopsAhead: 'Stops ahead',
  vehicleGone: 'This one is no longer being tracked',
  onIt: "I'm on it",
  onItHint: 'Plan a journey starting on board this vehicle',
  aboard: 'On board',
  done: 'Done',
  editEnds: 'Edit',
  now: 'Now',
  oneMinute: '1 min',
  minutes: _enMinutes,
  kmh: _enKmh,
  alsoOption: _enAlsoOption,
  unreachable: _enUnreachable,
);

String _enUpdateSet(String name) => 'Update “$name”';
String _enTowards(String stop) => 'Towards $stop';
String _enCityOnDevice(String size) => 'City data on this device: $size';
String _enDownloadMap(String size) => 'Download map ($size)';
String _enMapOnDevice(String size) => 'Map on this device: $size';
String _enNothingNearLines(int metres) =>
    'No stop within $metres m of where you are';
String _enWalkLeg(int m) => 'Walk $m min';
String _enHereAt(String time) => 'My location at $time';
String _enLiveAsOf(String time) => 'Live as of $time';
String _enDoubtStuck(String route) => '$route has stood still for over 5 min';
String _enDoubtSilent(String route) =>
    '$route has stopped reporting where it is';
String _fleet(String number) => '№ $number';
String _enLastSeen(String ago) => 'Last seen $ago ago';
String _enSeconds(int n) => '$n s';
String _enLeftOut(String kinds) => 'Leaving out: $kinds';
String _enWaitLeg(int m) => 'Wait $m min';
String _enRideLeg(int m) => 'Ride $m min';
String _enChangeCount(int n) => n == 1 ? '1 change' : '$n changes';
String _enChangeAt(String stops) => 'Change at $stops';
String _enBackupCount(int n) => n == 1 ? '1 backup' : '$n backups';
String _enMoreBackups(int n) => '$n more';
String _enFollowLaterTitle(int ahead, String day, String time) =>
    'This journey leaves ${ahead <= 0
        ? 'today'
        : ahead == 1
        ? 'tomorrow'
        : day} at $time';
String _enArrivedAt(String place) => 'At $place';
String _enShortDay(DateTime d) =>
    '${const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'][d.weekday - 1]} '
    '${d.day} '
    '${_enMonth(d)}';
String _enMonth(DateTime d) => const [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec', //
][d.month - 1];

String _enPrefer(Prefer p) => switch (p) {
  Prefer.fastest => 'Fastest',
  Prefer.walk => 'Less walking',
  Prefer.changes => 'Fewer changes',
  Prefer.reliable => 'Most backups',
};
String _enMinutes(int m) => '$m min';
String _enOnMapOf(int n, int of) => '$n of $of on the map';
String _enFirst(String at) => 'First $at';
String _enLast(String at, {bool nextDay = false}) =>
    nextDay ? 'Last $at next day' : 'Last $at';
String _enEvery(int m) => 'Every ≈$m min';
String _enBackToUsual(String kmh) => 'Back to your usual $kmh';
String _ukBackToUsual(String kmh) => 'Повернути звичні $kmh';

String _enKmh(double v) => '${v.toStringAsFixed(1)} km/h';

String _enHurryAt(String pace) => 'Hurry: $pace';
String _enAlsoOption(int n) => 'Option $n';
String _enLineOf(String type, String n) => '${_enKindOne[type] ?? 'Line'} $n';
String _enWatchRoute(String type, String n) =>
    'Watch ${_enKindOne[type] ?? 'line'} $n on the map';
String _enUnwatchRoute(String type, String n) =>
    'Stop watching ${_enKindOne[type] ?? 'line'} $n';
String _enUnreachable(String _) => 'Could not reach the service';
String _enDeleteNamed(String name) => 'Delete “$name”?';
String _enWalkTo(String stop) => 'Walk to $stop';
String _enWaitAt(String stop) => 'Wait at $stop';
String _enDueIn(String when) => 'Due: $when';
String _enPinnedIn(String stop) => '$stop pinned. Find it in Mine';
String _enPinnedStop(String stop) => '$stop pinned';
String _enSavedPlaceIn(String name) => '$name saved. Find it in Mine';
String _enSavedPlace(String name) => '$name saved';
String _enLaterThanPlanned(String time) => 'Leaves $time, later than planned';
String _enOffAt(String stop) => 'Get off at $stop';
String _enOffSoon(String stop) => 'Get ready to get off at $stop';
String _enHurryNow(String route, String left) =>
    'Hurry: $route leaves in $left';
String _enHurryAhead(String route, String stop) =>
    '$route at $stop is caught only by hurrying';
String _enAllBut(Iterable<String> kinds) =>
    'All but ${[for (final k in kinds) _en.kinds[k]?.toLowerCase() ?? k].join(', ')}';
String _enOnlyKind(String kind) => '${_en.kinds[kind] ?? kind} only';

String _enMissedRide(String route, String stop) =>
    '$route at $stop will be missed';
String _enToGo(String distance) => '$distance to go';
String _enNearStop(String stop) => 'Near $stop';
String _enAwayFrom(String away, String stop) => '$away from $stop';
String _enMetres(int m) => '$m m';

/// To 10 m, then to 0.1 km: the two clients measure a metre or two apart
String _enAway(int m) =>
    m < 995 ? _enMetres((m / 10).round() * 10) : '${_tenthsKm(m)} km';
String _enKm(double km) => '${km.toStringAsFixed(1)} km';

const _uk = Strings(
  signIn: 'Увійти',
  tagline: 'Автобуси, трамваї й тролейбуси Львова наживо',
  inviteCode: 'Код запрошення',
  inviteHint: 'Остання частина надісланого посилання',
  username: 'Імʼя',
  password: 'Пароль',
  passwordHint: 'Щонайменше 10 символів',
  changePassword: 'Змінити пароль',
  currentPassword: 'Поточний пароль',
  newPassword: 'Новий пароль',
  passwordChanged: 'Пароль змінено - на всіх інших пристроях виконано вихід',
  stayIn: 'Не виходити на цьому пристрої',
  createAccount: 'Створити акаунт',
  join: 'Приєднатися',
  haveAccount: 'У мене вже є акаунт',
  wantAccount: 'Створити акаунт',
  haveInvite: 'У мене є код запрошення',
  map: 'Мапа',
  mine: 'Моє',
  lines: 'Лінії',
  onlyWatched: 'Лише відстежувані',
  onMapOf: _ukOnMapOf,
  watchAll: 'Відстежувати всі лінії',
  watchNone: 'Не відстежувати жодного',
  setsMenu: 'Набори',
  nearLines: 'Поруч',
  nothingNearLines: _ukNothingNearLines,
  noneWatched: 'Поки нічого не відстежується. Торкніться ока біля лінії, щоб відстежувати її.',
  noneWatchedFiltered: 'Поки нічого не відстежується. Вимкніть «Лише відстежувані», щоб обрати лінію.',
  noLinesMatch: 'Жодна лінія не відповідає цьому фільтру',
  clearFilter: 'Очистити фільтр',
  noMoreToday: 'Сьогодні більше немає транспорту',
  recentLines: 'Нещодавно відкриті',
  otherWay: 'Інший напрямок',
  towards: _ukTowards,
  noLineStops: 'Зупинки цієї лінії невідомі',
  vehicleHere: 'Транспорт прямує сюди',
  mapStyle: 'Вигляд мапи',
  themeNames: {
    'colorful-dark': 'Кольорова темна',
    'natural-dark': 'Природна темна',
    'muted-dark': 'Приглушена темна',
    'gray-dark': 'Сіра темна',
    'colorful': 'Кольорова',
    'natural': 'Природна',
    'muted': 'Приглушена',
    'gray': 'Сіра',
  },
  server: 'Сервер',
  signOut: 'Вийти',
  routes: 'Лінії',
  kinds: {'bus': 'Автобуси', 'tram': 'Трамваї', 'trolleybus': 'Тролейбуси'},
  everyLine: 'Усі лінії',
  layers: 'Шари',
  attributions: 'Джерела мапи',
  account: 'Обліковий запис',
  findStop: 'Зупинка/місце',
  tryAgain: 'Спробувати ще',
  offlineLabel: 'Офлайн — за розкладом',
  privateNoCity: 'Приватний режим: офлайн-місто ще не завантажено',
  filterRoutes: 'Фільтр ліній',
  clear: 'Очистити',
  saveAsSet: 'Зберегти як набір',
  setChanged: 'змінено',
  updateSet: _ukUpdateSet,
  nameSet: 'Назва набору',
  rename: 'Перейменувати',
  delete: 'Видалити',
  deleteNamed: _ukDeleteNamed,
  deleteSet: 'Видалити цей набір',
  deleteSetNamed: _ukDeleteSetNamed,
  renameSetNamed: _ukRenameSetNamed,
  places: 'Збережені місця',
  savePlace: 'Зберегти це місце',
  getHere: 'Шлях сюди',
  namePlace: 'Назва місця',
  thisPlace: 'Це місце',
  savePlaceAs: 'Зберегти це місце...',
  placeNameTaken: 'Місце з такою назвою вже збережено',
  replace: 'Замінити',
  toHere: 'Шлях сюди',
  fromHere: 'Шлях звідси',
  nearHere: 'Зупинки поруч із цим місцем',
  nearStop: _ukNearStop,
  nothingNearHere: 'Немає зупинки ближче ніж за 2 км звідси',
  saved: 'Збережене',
  mineStops: 'Зупинки',
  minePlaces: 'Місця',
  saveHow: 'Збережених місць ще немає. Утримуйте точку на мапі або виберіть «Зберегти це місце» в полі «Звідки» чи «Куди» на вкладці «Шлях».',
  foundStops: 'Зупинки',
  foundPlaces: 'Місця',
  noSearch: 'Пошук місць недоступний',
  nearMe: 'Зупинки поруч',
  nothingNear: 'Немає зупинки ближче ніж за 2 км',
  nothingFound: 'Немає зупинки чи місця з такою назвою',
  noStopFound: 'Немає зупинки з такою назвою',
  savedToggle: 'Збережені',
  searchSaved: 'Пошук у збережених місцях',
  searchRecent: 'Пошук у нещодавніх',
  noSavedYet: 'Ще немає збереженого місця',
  howToSave: 'Утримуйте точку на мапі або виберіть «Зберегти це місце» в полі «Звідки» чи «Куди» на вкладці «Шлях»',
  noSavedMatch: 'Немає збереженого місця з такою назвою',
  noRecentYet: 'Ще нічого не вибрано',
  howRecent: 'Зупинки й місця, вибрані в пошуку, зберігаються тут, лише на цьому пристрої',
  noRecentMatch: 'Немає нещодавнього вибору з такою назвою',
  placesNeedConnection: 'Для місць потрібне зʼєднання',
  traffic: 'Затори',
  trafficHint: 'Лише на вулицях, де останнім часом проїхало досить транспорту',
  everyLineHint: 'Малювати всі лінії, не лише ті, що відстежуються',
  hideStops: 'Сховати зупинки, лишивши лінію на мапі',
  showStops: 'Показати зупинки',
  blur: 'Розмиття під панелями',
  blurHint: "Пом'якшувати мапу під панелями",
  lowFloorSetting: 'Позначати низькопідлогові',
  lowFloorHint: 'Позначка на транспорті, який позначено як низькопідлоговий',
  lowFloor: 'Низька підлога',
  doubtStuck: _ukDoubtStuck,
  doubtSilent: _ukDoubtSilent,
  fleet: _fleet,
  lastSeen: _ukLastSeen,
  seconds: _ukSeconds,
  followVehicle: 'Тримати його посередині мапи',
  recentSearches: 'Нещодавні',
  firstDeparture: _ukFirst,
  lastDeparture: _ukLast,
  everyMinutes: _ukEvery,
  lineHoursHint: 'За розкладом, від першої зупинки в цей бік',
  nextAtStop: 'Наступний транспорт на кожній зупинці',
  nextAtStopWhy: 'Час може йти не по порядку вздовж лінії: на кожній зупинці це той транспорт, що прибуде туди першим. Годинник позначає час за розкладом, поки транспорт завершує попередній рейс. Значок транспорту позначає зупинку, до якої він прямує.',
  leftOut: _ukLeftOut,
  departAt: 'Вирушити',
  preferBy: 'Порядок',
  quietPart: 'Лінії не видно',
  saveHere: 'Зберегти',
  cancel: 'Скасувати',
  save: 'Зберегти',
  use: 'Використати',
  sets: 'Набори',
  activeSet: 'Активний',
  noSets: 'Наборів ще немає. Відстежуйте кілька ліній і збережіть їх як набір у вкладці Лінії',
  pin: 'Закріпити',
  unpin: 'Відкріпити',
  pinnedIn: _ukPinnedIn,
  pinnedStop: _ukPinnedStop,
  savedPlaceIn: _ukSavedPlaceIn,
  savedPlace: _ukSavedPlace,
  savedSet: _ukSavedPlace,
  undo: 'Скасувати',
  callsHere: 'Усі лінії тут',
  dueNext: 'Найближчі',
  stopCode: 'Код зупинки',
  showDepartures: 'Показати відправлення',
  nothingDue: 'Поки що сюди нічого не їде',
  lineEnds: 'Тут лінія закінчується',
  pickALine: 'Оберіть лінію, щоб побачити рух',
  pinAStop:
      'Поки нічого не закріплено. Відкрийте зупинку та закріпіть її шпилькою.',
  language: 'Мова',
  settings: 'Налаштування',
  settingsJourneys: 'Шляхи',
  settingsPrivacy: 'Приватність',
  settingsServer: 'Сервер і обліковий запис',
  noBasemap: 'Не вдалося завантажити мапу',
  faceNorth: 'На північ',
  zoomIn: 'Наблизити',
  zoomOut: 'Віддалити',
  whereAmI: 'Де я',
  noLocation: 'Геолокацію вимкнено або не дозволено застосунку - увімкніть її в налаштуваннях телефона',
  renewed: 'Маршрути й розклади міста оновилися',
  quietTitle: 'Можливо, повітряна тривога',
  quietDetail:
      'Мало транспорту передає, де він є, тож розташування й час прибуття '
      'можуть бути неповні або неточні',
  plannerPreparing:
      'Планувальник поїздок готується - спробуйте за кілька хвилин',
  plan: 'Шлях',
  from: 'Звідки',
  to: 'Куди',
  tapMap: 'Торкніться мапи',
  pointOnMap: 'Точка на мапі',
  awayFrom: _ukAwayFrom,
  useHere: 'Де я',
  hereAt: _ukHereAt,
  swap: 'Поміняти',
  findJourney: 'Знайти шлях',
  setBothEnds: 'Спершу вкажіть обидва кінці',
  sameEnds: '«Звідки» і «Куди» - те саме місце',
  searching: 'Шукаємо шлях',
  noJourney: 'Шляху не знайдено',
  alreadyThere: 'Ви вже там',
  searchHint:
      "Введіть назву зупинки чи місця або скористайтеся «Зупинки поруч»",
  report: 'Надіслати результати й живі дані розробникам',
  reportNote:
      "Що не так? Необов'язково. Разом із цим надсилається пошук і живі дані, "
      'за якими його зроблено.',
  reported: 'Надіслано, дякуємо',
  send: 'Надіслати',
  toDoor: 'До місця',
  prefer: _ukPrefer,
  schedulePart: 'За розкладом',
  chooseOnMap: 'Вибрати на мапі',
  hidePanel: 'Сховати, лишивши шлях на мапі',
  showPanel: 'Показати шлях',
  walkSpeed: 'Швидкість ходьби',
  walkSpeedHint: 'По рівному - схили враховано',
  hurrySpeed: 'Поспіх',
  hurrySpeedHint: 'Пропонує автобус, який ви пропустили б на секунди, якщо поспішати з цією швидкістю',
  useTimetable: 'Використовувати розклад',
  useTimetableHint: 'Додає час за розкладом, де транспорт ще не відстежується',
  timetableWhy: 'Лише для цього шляху. Додає час за розкладом, де транспорт ще не відстежується. Звичний вибір задають у налаштуваннях',
  offNoRide: 'Відстежуваних поїздок не знайдено. Розклад вимкнено',
  offTooFar: 'Поїздок не знайдено. Транспорт відстежується лише приблизно на 45\u00a0хв наперед, а розклад вимкнено',
  onNoRide: 'За розкладом поїздок теж немає',
  noRideNow: 'На цей час поїздок немає',
  off: 'вимкнено',
  closeOptions: 'Показувати близькі варіанти',
  closeOptionsHint:
      'Шляхи на кілька хвилин гірші за найкращий: з іншої зупинки чи лінії',
  hurry: 'Поспішіть',
  hurryHint: 'На цей автобус встигнете, лише якщо поспішите до першої зупинки',
  hurryAt: _ukHurryAt,
  paceHint: 'Ідіть щонайменше так швидко, щоб бути на зупинці із запасом, якщо автобус прийде раніше',
  slower: 'Повільніше',
  faster: 'Швидше',
  alsoOptionHint: 'Цей шлях є і серед варіантів',
  showJourney: 'Показати цей шлях на мапі',
  showLine: 'Показати лінію',
  lineOf: _ukLineOf,
  watchRoute: _ukWatchRoute,
  unwatchRoute: _ukUnwatchRoute,
  searchAgain: 'Цей пошук уже не збережено; шукайте знову',
  today: 'Сьогодні',
  otherDay: 'Інша дата…',
  otherDayTitle: 'Інша дата',
  weekdays: ['Пн', 'Вт', 'Ср', 'Чт', 'Пт', 'Сб', 'Нд'],
  monthShort: _ukMonth,
  close: 'Закрити',
  leaveTime: 'Коли вирушити, 24 год',
  earlier: 'На 15 хв раніше',
  later: 'На 15 хв пізніше',
  clearTime: 'Очистити час',
  timeNeeded: 'Вкажіть час',
  setTimeFirst: 'Спершу вкажіть, коли вирушити',
  pastTimeFirst: 'Цей час сьогодні вже минув',
  badTime: 'Формат 24 год, як-от 07:30',
  lastKindWhy: 'Хоча б один вид лишається: інакше нема чим їхати',
  saveNeedsLine:
      'Торкніться ока біля лінії, щоб відстежувати її, тоді збережіть',
  tomorrow: 'Завтра',
  backups: 'Запасні',
  backupsWhy: 'Пізніші шляхи, якщо пропустите рейс, у межах 45 хв після нього. Виділений - ваш план',
  backupsOutline: 'Значок у рамці: рейс, уже у вашому плані',
  noBackup: 'Жодного за 45 хвилин',
  moreBackups: _ukMoreBackups,
  moreActions: 'Більше дій',
  scheduleWhy:
      'Для цієї поїздки ще не відстежується транспорт - час із розкладу',
  terminusPart: 'Наступний рейс',
  terminusWhy: 'Транспорт ще не вирушив у цей рейс - час оцінено за тим, коли ця лінія зазвичай рушає з кінцевої',
  quietWhy: 'За розкладом курсує, але транспорту цієї лінії не видно вже годину. Можливо, вона не їздить.',
  wholeWalk: 'Пішки весь шлях',
  follow: 'Супроводити',
  followingIt: 'Супроводжую',
  followAbout: 'Що надсилає супровід',
  followHint:
      'Підказує, що робити далі. Ваше місце лишається на пристрої, якщо не '
      'просити інших шляхів і не вмикати оновлення шляху',
  endFollow: 'Завершити',
  followLaterTitle: _ukFollowLaterTitle,
  followLaterBody: 'Супровід зараз поведе на найближчий рейс сьогодні. Або поверніться ближче до часу.',
  noTimetable: 'Без розкладу',
  allBut: _ukAllBut,
  onlyKind: _ukOnlyKind,
  backToUsual: _ukBackToUsual,
  paceWhy: 'Лише для цього шляху. Звичну швидкість задають у налаштуваннях',
  rideHeading: 'Транспорт',
  walkHeading: 'Пішки',
  journeyOptions: 'Параметри шляху',
  endFollowing: 'Завершити супровід?',
  locating: 'Визначаємо, де ви',
  walkTo: _ukWalkTo,
  walkHome: 'Ідіть до місця призначення',
  waitAt: _ukWaitAt,
  showSteps: 'Показати всі кроки поїздки',
  hideSteps: 'Сховати кроки',
  dueIn: _ukDueIn,
  offAt: _ukOffAt,
  offSoon: _ukOffSoon,
  toGo: _ukToGo,
  passedStop: 'Ви проїхали свою зупинку',
  offTheWay: 'Ви зійшли з запланованого шляху',
  laterThanPlanned: _ukLaterThanPlanned,
  showJourneys: 'Показати інші шляхи',
  hurryNow: _ukHurryNow,
  hurryAhead: _ukHurryAhead,
  noLonger: 'Цей шлях більше не працює',
  missedRide: _ukMissedRide,
  findAnother: 'Знайти інший шлях',
  planAgain: 'Шукати знову',
  followAway: 'Супровід із закритим застосунком',
  followAwayHint: 'Наступний крок у сповіщенні, з вимкненим екраном',
  journeyRefresh: 'Тримати шлях актуальним',
  journeyRefreshHint:
      'Шукає знову кожні 30 с під час супроводу. Надсилає вашу позицію',
  journeyUpdated: 'Шлях оновлено',
  privateMode: 'Приватний режим',
  privateModeHint: 'Не надсилає місце чи напрямок, нічого не синхронізує. Планує й малює із завантаженого міста',
  privateChip: 'Приватно - рахується на пристрої',
  liveAsOf: _ukLiveAsOf,
  gpsOnly: 'Лише GPS',
  gpsOnlyHint: 'Без мережевого визначення Google: перше визначення повільніше, у приміщенні гірше, надворі так само. Лише Android',
  privateNoReports: 'У приватному режимі звіти вимкнено. Щоб повідомити про пошук, перейдіть в онлайн-режим.',
  downloadCity: 'Завантажити дані міста',
  downloadCityHint: 'Для планів і часу без зʼєднання',
  cityOnDevice: _ukCityOnDevice,
  downloadMap: _ukDownloadMap,
  downloadMapHint: 'Уся мапа одним файлом, малюється без запитів по тайлах',
  mapOnDevice: _ukMapOnDevice,
  mapAboutSize: 'близько 16 МБ',
  mapDownloaded: 'Мапу завантажено',
  downloadingMap: 'Завантажуємо мапу…',
  guest: 'Гість',
  guestHint: 'Нічого не синхронізується',
  followChannel: 'Шлях, який супроводжують',
  alertChannel: 'Коли виходити',
  arrived: 'Ви на місці',
  arrivedAt: _ukArrivedAt,
  followEnded: 'Супровід завершено',
  metres: _ukMetres,
  away: _ukAway,
  km: _ukKm,
  walkLeg: _ukWalkLeg,
  waitLeg: _ukWaitLeg,
  rideLeg: _ukRideLeg,
  wait: 'Чекати',
  changeCount: _ukChangeCount,
  changeAt: _ukChangeAt,
  backupCount: _ukBackupCount,
  shortDay: _ukShortDay,
  stopsAhead: 'Наступні зупинки',
  vehicleGone: 'Цей транспорт більше не відстежується',
  onIt: 'Я в ньому',
  onItHint: 'Спланувати поїздку, починаючи в цьому транспорті',
  aboard: 'У транспорті',
  done: 'Готово',
  editEnds: 'Змінити',
  now: 'Зараз',
  oneMinute: '1 хв',
  minutes: _ukMinutes,
  kmh: _ukKmh,
  alsoOption: _ukAlsoOption,
  unreachable: _ukUnreachable,
);

String _ukTowards(String stop) => 'У напрямку «$stop»';
String _ukUpdateSet(String name) => 'Оновити «$name»';
String _ukCityOnDevice(String size) => 'Дані міста на пристрої: $size';
String _ukDownloadMap(String size) => 'Завантажити мапу ($size)';
String _ukMapOnDevice(String size) => 'Мапа на пристрої: $size';
String _ukNothingNearLines(int metres) =>
    'Немає зупинки ближче ніж за $metres м';
String _ukWalkLeg(int m) => 'Пішки $m хв';
String _ukHereAt(String time) => 'Моє місце о $time';
String _ukLiveAsOf(String time) => 'Наживо станом на $time';
String _ukDoubtStuck(String route) => '$route стоїть понад 5 хв';
String _ukDoubtSilent(String route) => '$route перестав повідомляти, де він';
String _ukLastSeen(String ago) => 'Востаннє видно $ago тому';
String _ukSeconds(int n) => '$n с';
String _ukLeftOut(String kinds) => 'Без: $kinds';
String _ukWaitLeg(int m) => 'Чекати $m хв';
String _ukRideLeg(int m) => 'Їхати $m хв';
String _ukChangeCount(int n) => n == 1 ? '1 пересадка' : 'Пересадок: $n';
String _ukChangeAt(String stops) => 'Пересадка: $stops';
String _ukBackupCount(int n) =>
    '$n ${_ukForm(n, 'запасний', 'запасні', 'запасних')}';

/// The Ukrainian form for a count: one, few (2-4, not 12-14), many
String _ukForm(int n, String one, String few, String many) {
  final ten = n % 10;
  final hundred = n % 100;
  if (ten == 1 && hundred != 11) return one;
  if (ten >= 2 && ten <= 4 && (hundred < 12 || hundred > 14)) return few;
  return many;
}

String _ukMoreBackups(int n) => 'Ще $n';
String _ukFollowLaterTitle(int ahead, String day, String time) =>
    'Цей шлях вирушає ${ahead <= 0
        ? 'сьогодні'
        : ahead == 1
        ? 'завтра'
        : day} о $time';
String _ukArrivedAt(String place) => 'На місці: $place';
String _ukShortDay(DateTime d) =>
    '${const ['Пн', 'Вт', 'Ср', 'Чт', 'Пт', 'Сб', 'Нд'][d.weekday - 1]} '
    '${d.day} '
    '${_ukMonth(d)}';
String _ukMonth(DateTime d) => const [
  'січ.', 'лют.', 'бер.', 'квіт.', 'трав.', 'черв.', //
  'лип.', 'серп.', 'вер.', 'жовт.', 'лист.', 'груд.', //
][d.month - 1];

String _ukPrefer(Prefer p) => switch (p) {
  Prefer.fastest => 'Швидше',
  Prefer.walk => 'Менше пішки',
  Prefer.changes => 'Менше пересадок',
  Prefer.reliable => 'Більше запасних',
};
String _ukMinutes(int m) => '$m хв';
String _ukOnMapOf(int n, int of) => '$n з $of на мапі';
String _ukFirst(String at) => 'Перший $at';
String _ukLast(String at, {bool nextDay = false}) =>
    nextDay ? 'Останній $at наступного дня' : 'Останній $at';
String _ukEvery(int m) => 'Кожні ≈$m хв';
String _ukKmh(double v) =>
    '${v.toStringAsFixed(1).replaceAll('.', ',')} км/год';

String _ukHurryAt(String pace) => 'Поспішіть: $pace';
String _ukAlsoOption(int n) => 'Варіант $n';
String _ukLineOf(String type, String n) => '${_ukKindOne[type] ?? 'Лінія'} $n';
String _ukWatchRoute(String type, String n) =>
    'Стежити за ${_ukKindWith[type] ?? 'лінією'} $n на мапі';
String _ukUnwatchRoute(String type, String n) =>
    'Не стежити за ${_ukKindWith[type] ?? 'лінією'} $n';

/// One vehicle's kind, as a route is named: "Bus 1"
const _enKindOne = {'bus': 'Bus', 'tram': 'Tram', 'trolleybus': 'Trolleybus'};
const _ukKindOne = {
  'bus': 'Автобус',
  'tram': 'Трамвай',
  'trolleybus': 'Тролейбус',
};

/// The same after "за", in the instrumental: "стежити за автобусом 1"
const _ukKindWith = {
  'bus': 'автобусом',
  'tram': 'трамваєм',
  'trolleybus': 'тролейбусом',
};
String _ukDeleteNamed(String name) => 'Видалити «$name»?';
String _ukUnreachable(String _) => 'Не вдалося зʼєднатися зі службою';
String _ukWalkTo(String stop) => 'Ідіть до зупинки $stop';
String _ukWaitAt(String stop) => 'Чекайте на зупинці $stop';
String _ukDueIn(String when) => 'Прибуде: $when';
String _ukPinnedIn(String stop) => '$stop закріплено. Шукайте в «Моє»';
String _ukPinnedStop(String stop) => '$stop закріплено';
String _ukSavedPlaceIn(String name) => '«$name» збережено. Шукайте в «Моє»';
String _ukSavedPlace(String name) => '«$name» збережено';
String _ukLaterThanPlanned(String time) =>
    'Вирушає о $time, пізніше, ніж у плані';
String _ukOffAt(String stop) => 'Виходьте на зупинці $stop';
String _ukOffSoon(String stop) => 'Готуйтеся виходити на зупинці $stop';
String _ukHurryNow(String route, String left) =>
    'Поспішіть: $route відходить через $left';
String _ukHurryAhead(String route, String stop) =>
    'На $route на зупинці $stop встигнете, лише якщо поспішите';
const _ukKindsOf = {
  'bus': 'автобусів',
  'tram': 'трамваїв',
  'trolleybus': 'тролейбусів',
};
String _ukAllBut(Iterable<String> kinds) =>
    'Усі, крім ${[for (final k in kinds) _ukKindsOf[k] ?? k].join(', ')}';
String _ukOnlyKind(String kind) =>
    'Лише ${_uk.kinds[kind]?.toLowerCase() ?? kind}';

String _ukMissedRide(String route, String stop) =>
    'на $route на зупинці $stop не встигнете';
String _ukToGo(String distance) => 'Ще $distance';
String _ukNearStop(String stop) => 'Поруч із зупинкою $stop';
String _ukAwayFrom(String away, String stop) => '$away від зупинки $stop';
String _ukMetres(int m) => '$m м';
String _ukAway(int m) => m < 995
    ? _ukMetres((m / 10).round() * 10)
    : '${_tenthsKm(m).replaceAll('.', ',')} км';

/// [m] in kilometres to 0.1, a whole one written without its ".0"
String _tenthsKm(int m) {
  final tenths = (m / 100).round();
  return tenths % 10 == 0 ? '${tenths ~/ 10}' : '${tenths / 10}';
}

String _ukKm(double km) => '${km.toStringAsFixed(1).replaceAll('.', ',')} км';

/// Set from `main` before anything is drawn, and again from the picker.
Lang lang = Lang.uk;
Strings txt = _uk;

/// What `main` listens to, to rebuild the tree from the root once.
final langChanged = ValueNotifier(lang);

void useLang(Lang next) {
  lang = next;
  txt = next == Lang.uk ? _uk : _en;
  langChanged.value = next;
}

Lang phoneLang() =>
    PlatformDispatcher.instance.locales.any((l) => l.languageCode == 'uk')
    ? Lang.uk
    : Lang.en;
String _enDeleteSetNamed(String name) => 'Delete set “$name”';
String _enRenameSetNamed(String name) => 'Rename set “$name”';
String _ukDeleteSetNamed(String name) => 'Видалити набір «$name»';
String _ukRenameSetNamed(String name) => 'Перейменувати набір «$name»';
