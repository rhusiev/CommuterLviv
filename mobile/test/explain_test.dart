import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:commuterlviv/src/explain.dart';

void main() {
  testWidgets('with one hint open, one tap on another opens that one', (
    tester,
  ) async {
    var tapped = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            // Apart, so no bubble lies over the next word
            spacing: 120,
            children: [
              for (final word in ['first', 'second'])
                Builder(
                  builder: (context) => TextButton(
                    onPressed: () => explain(context, word, 'why $word'),
                    child: Text(word),
                  ),
                ),
              TextButton(onPressed: () => tapped++, child: const Text('other')),
            ],
          ),
        ),
      ),
    );

    await tester.tap(find.text('first'));
    await tester.pumpAndSettle();
    expect(find.text('why first'), findsOneWidget);

    await tester.tap(find.text('second'));
    await tester.pumpAndSettle();
    expect(find.text('why first'), findsNothing);
    expect(find.text('why second'), findsOneWidget);

    await tester.tap(find.text('other'));
    await tester.pumpAndSettle();
    expect(find.text('why second'), findsNothing);
    expect(tapped, 1);
  });

  testWidgets('a hint under another\'s bubble opens in one tap, and nothing '
      'else under it takes the tap', (tester) async {
    var tapped = 0;
    Widget hint(String word) => HintTap(
      title: word,
      why: 'why $word, a reason long enough to lie over the next row',
      builder: (open) => IconButton(
        onPressed: open,
        icon: const Icon(Icons.info_outline),
        tooltip: word,
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              hint('first'),
              hint('second'),
              TextButton(onPressed: () => tapped++, child: const Text('other')),
            ],
          ),
        ),
      ),
    );
    final second = tester.getCenter(find.byTooltip('second'));

    await tester.tap(find.byTooltip('first'));
    await tester.pumpAndSettle();
    final bubble = find.textContaining('why first');
    expect(tester.getRect(bubble).inflate(12).contains(second), isTrue);

    await tester.tapAt(second);
    await tester.pumpAndSettle();
    expect(find.textContaining('why first'), findsNothing);
    expect(find.textContaining('why second'), findsOneWidget);

    // Over a control that is not a hint, the tap only closes the bubble
    final other = tester.getCenter(find.text('other'));
    expect(
      tester
          .getRect(find.textContaining('why second'))
          .inflate(12)
          .contains(other),
      isTrue,
    );
    await tester.tapAt(other);
    await tester.pumpAndSettle();
    expect(find.textContaining('why second'), findsNothing);
    expect(tapped, 0);
  });
}
