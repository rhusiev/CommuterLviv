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
    required this.noMoreToday,
    required this.recentLines,
    required this.otherWay,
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
    required this.updateSet,
    required this.nameSet,
    required this.rename,
    required this.delete,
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
    required this.noPlaces,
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
    required this.callsHere,
    required this.dueNext,
    required this.stopCode,
    required this.modesHeading,
    required this.showDepartures,
    required this.nothingDue,
    required this.pickALine,
    required this.pinAStop,
    required this.language,
    required this.settings,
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
    required this.useHere,
    required this.hereAt,
    required this.swap,
    required this.findJourney,
    required this.searching,
    required this.noJourney,
    required this.alreadyThere,
    required this.searchHint,
    required this.report,
    required this.reportNote,
    required this.reported,
    required this.send,
    required this.toDoor,
    required this.noChange,
    required this.prefer,
    required this.schedulePart,
    required this.chooseOnMap,
    required this.hidePanel,
    required this.showPanel,
    required this.leaveOn,
    required this.paces,
    required this.pacesNow,
    required this.walkSpeed,
    required this.walkSpeedHint,
    required this.hurrySpeed,
    required this.hurrySpeedHint,
    required this.useTimetable,
    required this.useTimetableHint,
    required this.offNoRide,
    required this.offTooFar,
    required this.onNoRide,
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
    required this.tomorrow,
    required this.backups,
    required this.backupsWhy,
    required this.noBackup,
    required this.moreBackups,
    required this.moreActions,
    required this.scheduleWhy,
    required this.terminusPart,
    required this.terminusWhy,
    required this.quietWhy,
    required this.wholeWalk,
    required this.follow,
    required this.followHint,
    required this.endFollow,
    required this.endFollowing,
    required this.followLaterTitle,
    required this.followLaterBody,
    required this.noTimetable,
    required this.filtersAll,
    required this.leftOutCount,
    required this.savedForNextTime,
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
    required this.metres,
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
  final String noMoreToday;
  final String recentLines;
  final String otherWay;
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
  final String Function(String name) updateSet;
  final String nameSet;
  final String rename;
  final String delete;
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
  final String noPlaces;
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
  final String Function(String at) lastDeparture;
  final String Function(int n) everyMinutes;
  final String lineHoursHint;
  final String nextAtStop;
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
  final String callsHere;
  final String dueNext;
  final String stopCode;
  final String modesHeading;
  final String showDepartures;
  final String nothingDue;
  final String pickALine;
  final String pinAStop;
  final String language;
  final String settings;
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
  final String useHere;
  final String Function(String time) hereAt;
  final String swap;
  final String findJourney;
  final String searching;
  final String noJourney;
  final String alreadyThere;
  final String searchHint;
  final String report;
  final String reportNote;
  final String reported;
  final String send;
  final String toDoor;
  final String noChange;
  final String Function(Prefer p) prefer;
  final String schedulePart;
  final String chooseOnMap;
  final String hidePanel;
  final String showPanel;
  final String leaveOn;
  final String paces;

  /// The usual walking speed and the hurrying one, null when hurrying is off.
  final String Function(double walk, double? hurry) pacesNow;
  final String walkSpeed;
  final String walkSpeedHint;
  final String hurrySpeed;
  final String hurrySpeedHint;
  final String useTimetable;
  final String useTimetableHint;

  /// No ride found because the timetable is off
  final String offNoRide;

  /// No ride found because it is too early to track any, and the timetable is off
  final String offTooFar;

  /// No ride found though the timetable was just turned on for it
  final String onNoRide;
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
  final String Function(String route) lineOf;
  final String Function(String route) watchRoute;
  final String Function(String route) unwatchRoute;
  final String searchAgain;
  final String today;
  final String tomorrow;
  final String backups;
  final String backupsWhy;
  final String noBackup;
  final String Function(int more) moreBackups;
  final String moreActions;
  final String scheduleWhy;
  final String terminusPart;
  final String terminusWhy;
  final String quietWhy;
  final String wholeWalk;
  final String follow;
  final String followHint;
  final String endFollow;
  final String endFollowing;
  final String followLaterTitle;
  final String followLaterBody;
  final String noTimetable;
  final String filtersAll;
  final String Function(int n) leftOutCount;
  final String savedForNextTime;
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
  final String Function(int metres) metres;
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
  tagline: 'Where the buses actually are',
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
  noMoreToday: 'No more vehicles today',
  recentLines: 'Opened lately',
  otherWay: 'The other direction',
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
  findStop: 'Find a stop or a place',
  tryAgain: 'Try again',
  offlineLabel: 'Offline – scheduled times',
  privateNoCity: 'Private mode: the offline city is not downloaded yet',
  filterRoutes: 'Filter lines',
  clear: 'Clear',
  saveAsSet: 'Save as a set',
  updateSet: _enUpdateSet,
  nameSet: 'Name this set',
  rename: 'Rename',
  delete: 'Delete',
  places: 'Saved places',
  savePlace: 'Save this place',
  getHere: 'Directions here',
  namePlace: 'Name this place',
  thisPlace: 'This place',
  savePlaceAs: 'Save this place...',
  placeNameTaken: 'A place with that name is already saved',
  replace: 'Replace',
  toHere: 'Directions to here',
  fromHere: 'Directions from here',
  nearHere: 'Stops near here',
  nearStop: _enNearStop,
  nothingNearHere: 'No stop within 2 km of this place',
  noPlaces: 'Save a place and it is offered here',
  saved: 'Saved',
  mineStops: 'Stops',
  minePlaces: 'Places',
  saveHow: 'Save a place with the star in the search or by holding the map',
  foundStops: 'Stops',
  foundPlaces: 'Places',
  noSearch: 'Place search is unavailable',
  nearMe: 'Stops near me',
  nothingNear: 'No stop within 2 km of where you are',
  nothingFound: 'No stop or place by that name',
  noStopFound: 'No stop by that name',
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
  nextAtStop: 'Next vehicle at each stop — times need not run in order, as they are for different vehicles',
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
  callsHere: 'Every line here',
  dueNext: 'Due next',
  stopCode: 'Stop code',
  modesHeading: 'Vehicle types',
  showDepartures: 'Show departures',
  nothingDue: 'No vehicle due here right now',
  pickALine: 'Pick a line to see it moving',
  pinAStop: 'Pin a stop and its times show up here',
  language: 'Language',
  settings: 'Settings',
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
  useHere: 'Where I am',
  hereAt: _enHereAt,
  swap: 'Swap',
  findJourney: 'Find a journey',
  searching: 'Looking for a journey',
  noJourney: 'No journey found',
  alreadyThere: 'You are already there',
  searchHint: 'Type a stop or place name, or tap the target for stops near you',
  report: 'Something looks wrong? Report it',
  reportNote:
      'What looks wrong? Optional. The search and the live data it ran on '
      'are sent with it.',
  reported: 'Reported, thank you',
  send: 'Send',
  toDoor: 'To the destination',
  noChange: 'No changes',
  prefer: _enPrefer,
  schedulePart: 'Timetable',
  chooseOnMap: 'Choose on the map',
  hidePanel: 'Hide, keeping the journey on the map',
  showPanel: 'Show the journey',
  leaveOn: 'Leave',
  paces: 'Pace and timetable',
  pacesNow: _enPacesNow,
  walkSpeed: 'Walking speed',
  walkSpeedHint: 'Your pace on flat ground; hills are taken into account',
  hurrySpeed: 'Hurrying speed',
  hurrySpeedHint: 'How fast you would walk to catch a bus. On: a bus you would miss by seconds is offered as one to hurry for. Off: it is not',
  useTimetable: 'Use the timetable',
  useTimetableHint: 'On: rides on the timetable are offered too. Off: only rides on vehicles tracked now are offered, the walk stands alone, and a followed journey is searched again without the timetable',
  offNoRide: 'No tracked ride found. The timetable is off',
  offTooFar: 'No ride found. Vehicles are tracked only about 45\u00a0min ahead, and the timetable is off',
  onNoRide: 'No ride on the timetable either',
  off: 'off',
  closeOptions: 'Show close options',
  closeOptionsHint: 'Also offer journeys that arrive only a few minutes after the best one, from another stop or on another line',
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
  tomorrow: 'Tomorrow',
  backups: 'Backups',
  backupsWhy: 'Later journeys from the same stop if you miss a ride, leaving within 45 minutes of it. Outlined: a vehicle already in your plan.',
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
  followHint:
      'Says what to do next as you travel. Following keeps your position on this device unless journey updates are on; '
      'showing other journeys or turning journey updates on sends it to the service.',
  endFollow: 'End',
  followLaterTitle: 'This journey starts later',
  followLaterBody: 'Following now starts walking today. Follow anyway, or come back nearer the departure.',
  noTimetable: 'No timetable',
  filtersAll: 'All',
  leftOutCount: _enLeftOutCount,
  savedForNextTime: 'Saved for next time',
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
  showJourneys: 'Show other journeys',
  hurryNow: _enHurryNow,
  hurryAhead: _enHurryAhead,
  noLonger: 'This journey no longer works',
  missedRide: _enMissedRide,
  findAnother: 'Find another journey',
  planAgain: 'Search again',
  followAway: 'Follow with the app closed',
  followAwayHint:
      'Follows with the screen off and shows the next step in a notification.',
  journeyRefresh: 'Keep the journey updated',
  journeyRefreshHint: 'While you follow a journey, the app searches again every 30 seconds so the journey and its times stay current. With this on, your position is sent while following',
  journeyUpdated: 'Journey updated',
  privateMode: 'Private mode',
  privateModeHint: 'Plans on the device from the downloaded city, sends no location or destination, the map comes from a downloaded pack, nothing syncs.',
  privateChip: 'Private - planned on this device',
  liveAsOf: _enLiveAsOf,
  gpsOnly: 'GPS only',
  gpsOnlyHint: 'Starts the location from GPS alone: a slower first fix, worse indoors. Android only.',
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
  guestHint: 'Guest - nothing is synced',
  followChannel: 'Journey being followed',
  alertChannel: 'When to get off',
  arrived: 'You have arrived',
  metres: _enMetres,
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
String _enShortDay(DateTime d) =>
    '${const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'][d.weekday - 1]} '
    '${d.day} '
    '${const ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'][d.month - 1]}';

String _enPrefer(Prefer p) => switch (p) {
  Prefer.fastest => 'Fastest',
  Prefer.walk => 'Less walking',
  Prefer.changes => 'Fewer changes',
  Prefer.reliable => 'Most backups',
};
String _enMinutes(int m) => '$m min';
String _enOnMapOf(int n, int of) => '$n of $of on the map';
String _enFirst(String at) => 'First $at';
String _enLast(String at) => 'Last $at';
String _enEvery(int m) => 'Every ≈$m min';
String _enKmh(double v) => '${v.toStringAsFixed(1)} km/h';
String _enPacesNow(double walk, double? hurry) =>
    '${_enKmh(walk)}, ${hurry == null ? 'not hurrying' : 'hurrying ${_enKmh(hurry)}'}';

String _enHurryAt(String pace) => 'Hurry: $pace';
String _enAlsoOption(int n) => 'Option $n';
String _enLineOf(String route) => 'Line $route';
String _enWatchRoute(String route) => 'Watch $route on the map';
String _enUnwatchRoute(String route) => 'Stop watching $route';
String _enUnreachable(String server) => 'Could not reach $server';
String _enWalkTo(String stop) => 'Walk to $stop';
String _enWaitAt(String stop) => 'Wait at $stop';
String _enDueIn(String when) => 'Due: $when';
String _enOffAt(String stop) => 'Get off at $stop';
String _enOffSoon(String stop) => 'Get ready to get off at $stop';
String _enHurryNow(String route, String left) =>
    'Hurry: $route leaves in $left';
String _enHurryAhead(String route, String stop) =>
    '$route at $stop is caught only by hurrying';
String _enLeftOutCount(int n) => '$n left out';

String _enMissedRide(String route, String stop) =>
    '$route at $stop will be missed';
String _enToGo(String distance) => '$distance to go';
String _enNearStop(String stop) => 'Near $stop';
String _enMetres(int m) => '$m m';
String _enKm(double km) => '${km.toStringAsFixed(1)} km';

const _uk = Strings(
  signIn: 'Увійти',
  tagline: 'Де насправді їде транспорт',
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
  noneWatched: 'Поки нічого не відстежується. Торкніться ока біля лінії, щоб стежити за нею.',
  noneWatchedFiltered: 'Поки нічого не відстежується. Вимкніть «Лише відстежувані», щоб обрати лінію.',
  noLinesMatch: 'Жодна лінія не відповідає цьому фільтру',
  noMoreToday: 'Сьогодні більше немає транспорту',
  recentLines: 'Нещодавно відкриті',
  otherWay: 'Інший напрямок',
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
  findStop: 'Зупинка або місце',
  tryAgain: 'Спробувати ще',
  offlineLabel: 'Офлайн — за розкладом',
  privateNoCity: 'Приватний режим: офлайн-місто ще не завантажено',
  filterRoutes: 'Фільтр ліній',
  clear: 'Очистити',
  saveAsSet: 'Зберегти як набір',
  updateSet: _ukUpdateSet,
  nameSet: 'Назва набору',
  rename: 'Перейменувати',
  delete: 'Видалити',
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
  nearHere: 'Зупинки поблизу',
  nearStop: _ukNearStop,
  nothingNearHere: 'Немає зупинки ближче ніж за 2 км звідси',
  noPlaces: 'Збережене місце зʼявиться тут',
  saved: 'Збережене',
  mineStops: 'Зупинки',
  minePlaces: 'Місця',
  saveHow: 'Збережіть місце зірочкою в пошуку або утримавши мапу',
  foundStops: 'Зупинки',
  foundPlaces: 'Місця',
  noSearch: 'Пошук місць недоступний',
  nearMe: 'Зупинки поруч',
  nothingNear: 'Немає зупинки ближче ніж за 2 км',
  nothingFound: 'Немає зупинки чи місця з такою назвою',
  noStopFound: 'Немає зупинки з такою назвою',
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
  nextAtStop: 'Наступний транспорт на кожній зупинці — час може йти не по порядку, бо це різні машини',
  leftOut: _ukLeftOut,
  departAt: 'Виїзд',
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
  callsHere: 'Усі лінії тут',
  dueNext: 'Найближчі',
  stopCode: 'Код зупинки',
  modesHeading: 'Типи транспорту',
  showDepartures: 'Показати відправлення',
  nothingDue: 'Поки що сюди нічого не їде',
  pickALine: 'Оберіть лінію, щоб побачити рух',
  pinAStop: 'Закріпіть зупинку - і час буде тут',
  language: 'Мова',
  settings: 'Налаштування',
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
  useHere: 'Де я',
  hereAt: _ukHereAt,
  swap: 'Поміняти',
  findJourney: 'Знайти шлях',
  searching: 'Шукаємо шлях',
  noJourney: 'Шляху не знайдено',
  alreadyThere: 'Ви вже там',
  searchHint:
      "Введіть назву зупинки чи місця або торкніться прицілу для зупинок поруч",
  report: 'Щось не так? Повідомити',
  reportNote:
      "Що не так? Необов'язково. Разом із цим надсилається пошук і живі дані, "
      'за якими його зроблено.',
  reported: 'Надіслано, дякуємо',
  send: 'Надіслати',
  toDoor: 'До місця',
  noChange: 'Без пересадок',
  prefer: _ukPrefer,
  schedulePart: 'За розкладом',
  chooseOnMap: 'Вибрати на мапі',
  hidePanel: 'Сховати, лишивши шлях на мапі',
  showPanel: 'Показати шлях',
  leaveOn: 'Виїзд',
  paces: 'Швидкість і розклад',
  pacesNow: _ukPacesNow,
  walkSpeed: 'Швидкість ходьби',
  walkSpeedHint: 'По рівному - схили враховано',
  hurrySpeed: 'Швидкість, коли поспішаєте',
  hurrySpeedHint: 'Як швидко ви йшли б, щоб встигнути на автобус. Увімкнено - пропонуємо поспішити на той автобус, що ви пропустили б на секунди. Вимкнено - ні',
  useTimetable: 'Використовувати розклад',
  useTimetableHint: 'Увімкнено: пропонуються також поїздки за розкладом. Вимкнено: пропонуються лише поїздки транспорту, який зараз відстежується; залишається сама прогулянка, а супроведуваний шлях шукається знову без розкладу',
  offNoRide: 'Відстежуваних поїздок не знайдено. Розклад вимкнено',
  offTooFar: 'Поїздок не знайдено. Транспорт відстежується лише приблизно на 45\u00a0хв наперед, а розклад вимкнено',
  onNoRide: 'За розкладом поїздок теж немає',
  off: 'вимкнено',
  closeOptions: 'Показувати близькі варіанти',
  closeOptionsHint: 'Пропонувати також шлях, який лише трохи гірший за інший - на кілька хвилин пізніше, з іншої зупинки чи іншою лінією',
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
  tomorrow: 'Завтра',
  backups: 'Запасні',
  backupsWhy: 'Пізніші шляхи з тієї ж зупинки, якщо ви пропустили рейс, що вирушають протягом 45 хвилин після нього. У рамці - транспорт, який уже є у вашому плані.',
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
  followHint:
      'Підказує, що робити далі, поки ви в дорозі. Супровід тримає ваше '
      'місце лише на цьому пристрої, якщо не увімкнено оновлення шляху; показ інших шляхів і ввімкнення оновлення надсилають його службі.',
  endFollow: 'Завершити',
  followLaterTitle: 'Цей шлях починається пізніше',
  followLaterBody: 'Супроводження зараз одразу почне рух сьогодні. Продовжити чи повернутися ближче до відправлення?',
  noTimetable: 'Без розкладу',
  filtersAll: 'Усі',
  leftOutCount: _ukLeftOutCount,
  savedForNextTime: 'Збережено на наступний раз',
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
  showJourneys: 'Показати інші шляхи',
  hurryNow: _ukHurryNow,
  hurryAhead: _ukHurryAhead,
  noLonger: 'Цей шлях більше не працює',
  missedRide: _ukMissedRide,
  findAnother: 'Знайти інший шлях',
  planAgain: 'Шукати знову',
  followAway: 'Супровід із закритим застосунком',
  followAwayHint:
      'Супроводжує з вимкненим екраном і показує наступний крок у '
      'сповіщенні.',
  journeyRefresh: 'Тримати шлях актуальним',
  journeyRefreshHint: 'Під час супроводу застосунок шукає знову кожні 30 секунд, щоб шлях і час були актуальні. Коли це увімкнено, позиція надсилається під час супроводу.',
  journeyUpdated: 'Шлях оновлено',
  privateMode: 'Приватний режим',
  privateModeHint: 'Планує на пристрої із завантаженого міста, не надсилає місце чи напрямок, мапа — із завантаженого пакета, нічого не синхронізується.',
  privateChip: 'Приватно - рахується на пристрої',
  liveAsOf: _ukLiveAsOf,
  gpsOnly: 'Лише GPS',
  gpsOnlyHint: 'Визначає місце лише за GPS: перше визначення повільніше, у приміщенні гірше. Лише Android.',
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
  guestHint: 'Гість - нічого не синхронізується',
  followChannel: 'Шлях, який супроводжують',
  alertChannel: 'Коли виходити',
  arrived: 'Ви на місці',
  metres: _ukMetres,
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
String _ukBackupCount(int n) => n == 1 ? '1 запасний' : 'Запасних: $n';
String _ukMoreBackups(int n) => 'Ще $n';
String _ukShortDay(DateTime d) =>
    '${const ['Пн', 'Вт', 'Ср', 'Чт', 'Пт', 'Сб', 'Нд'][d.weekday - 1]} '
    '${d.day} '
    '${const ['січ.', 'лют.', 'бер.', 'квіт.', 'трав.', 'черв.', 'лип.', 'серп.', 'вер.', 'жовт.', 'лист.', 'груд.'][d.month - 1]}';

String _ukPrefer(Prefer p) => switch (p) {
  Prefer.fastest => 'Швидше',
  Prefer.walk => 'Менше пішки',
  Prefer.changes => 'Менше пересадок',
  Prefer.reliable => 'Більше запасних',
};
String _ukMinutes(int m) => '$m хв';
String _ukOnMapOf(int n, int of) => '$n з $of на мапі';
String _ukFirst(String at) => 'Перший $at';
String _ukLast(String at) => 'Останній $at';
String _ukEvery(int m) => 'Кожні ≈$m хв';
String _ukKmh(double v) =>
    '${v.toStringAsFixed(1).replaceAll('.', ',')} км/год';
String _ukPacesNow(double walk, double? hurry) =>
    '${_ukKmh(walk)}, ${hurry == null ? 'без поспіху' : 'поспіх ${_ukKmh(hurry)}'}';

String _ukHurryAt(String pace) => 'Поспішіть: $pace';
String _ukAlsoOption(int n) => 'Варіант $n';
String _ukLineOf(String route) => 'Лінія $route';
String _ukWatchRoute(String route) => 'Стежити за $route на мапі';
String _ukUnwatchRoute(String route) => 'Не стежити за $route';
String _ukUnreachable(String server) => 'Не вдалося зʼєднатися з $server';
String _ukWalkTo(String stop) => 'Ідіть до зупинки $stop';
String _ukWaitAt(String stop) => 'Чекайте на зупинці $stop';
String _ukDueIn(String when) => 'Прибуде: $when';
String _ukOffAt(String stop) => 'Виходьте на зупинці $stop';
String _ukOffSoon(String stop) => 'Готуйтеся виходити на зупинці $stop';
String _ukHurryNow(String route, String left) =>
    'Поспішіть: $route відходить через $left';
String _ukHurryAhead(String route, String stop) =>
    'На $route на зупинці $stop встигнете, лише якщо поспішите';
String _ukLeftOutCount(int n) => 'Виключено: $n';

String _ukMissedRide(String route, String stop) =>
    'на $route на зупинці $stop не встигнете';
String _ukToGo(String distance) => 'Ще $distance';
String _ukNearStop(String stop) => 'Біля зупинки $stop';
String _ukMetres(int m) => '$m м';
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
