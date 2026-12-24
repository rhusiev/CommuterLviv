import 'package:flutter_test/flutter_test.dart';

import 'package:commuterlviv/src/strings.dart';

String _in(Lang lang, String Function() said) {
  useLang(lang);
  return said();
}

void main() {
  tearDown(() => useLang(Lang.uk));

  test('the search bar\'s placeholder is no longer in Ukrainian than in '
      'English, which fits beside its three buttons', () {
    final uk = _in(Lang.uk, () => txt.findStop);
    final en = _in(Lang.en, () => txt.findStop);

    expect(uk.length, lessThanOrEqualTo(en.length), reason: uk);
  });

  test('a stop is said to be metres away under a kilometre, then '
      'kilometres to 0.1, as on the web', () {
    expect(_in(Lang.en, () => txt.away(820)), '820 m');
    // To 10 m, so the clients' metre apart never shows: 501 and 498 alike
    expect(_in(Lang.en, () => txt.away(501)), '500 m');
    expect(_in(Lang.en, () => txt.away(498)), '500 m');
    expect(_in(Lang.en, () => txt.away(996)), '1 km');
    expect(_in(Lang.uk, () => txt.away(501)), '500 м');
    // A count and its noun, in the form the number takes
    expect(_in(Lang.uk, () => txt.backupCount(1)), '1 запасний');
    expect(_in(Lang.uk, () => txt.backupCount(2)), '2 запасні');
    expect(_in(Lang.uk, () => txt.backupCount(5)), '5 запасних');
    expect(_in(Lang.uk, () => txt.backupCount(12)), '12 запасних');
    expect(_in(Lang.en, () => txt.away(1002)), '1 km');
    expect(_in(Lang.en, () => txt.away(1503)), '1.5 km');
    expect(_in(Lang.uk, () => txt.away(1503)), '1,5 км');
    expect(_in(Lang.uk, () => txt.away(2000)), '2 км');
  });

  test('the day a later journey leaves reads mid-sentence in lower case, '
      'as on the web', () {
    expect(
      _in(Lang.en, () => txt.followLaterTitle(1, 'Wed 23 Dec', '09:00')),
      'This journey leaves tomorrow at 09:00',
    );
    expect(
      _in(Lang.uk, () => txt.followLaterTitle(0, 'ср, 23 груд.', '21:00')),
      'Цей шлях вирушає сьогодні о 21:00',
    );
    expect(
      _in(Lang.en, () => txt.followLaterTitle(2, 'Wed 23 Dec', '09:00')),
      'This journey leaves Wed 23 Dec at 09:00',
    );
  });

  test('the empty lists of saved places name only ways that exist: the map '
      'held and Save this place in an end (U8-1)', () {
    for (final l in Lang.values) {
      final save = _in(l, () => txt.savePlace);
      for (final how in [
        _in(l, () => txt.howToSave),
        _in(l, () => txt.saveHow),
      ]) {
        expect(how, contains(save));
        expect(how, isNot(contains(l == Lang.en ? 'star' : 'зірочк')));
      }
    }
  });

  test('the search\'s hint names the control for the stops near by its own '
      'words, in both languages (B-8)', () {
    for (final lang in Lang.values) {
      expect(
        _in(lang, () => txt.searchHint),
        contains(_in(lang, () => txt.nearMe)),
        reason: '$lang',
      );
    }
  });
}
