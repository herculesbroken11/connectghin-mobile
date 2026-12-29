import 'package:connectghin_flutter/core/golf/handicap.dart';
import 'package:connectghin_flutter/core/widgets/cg_handicap_field.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('parseHandicapInput', () {
    test('stores a plus handicap as a negative number', () {
      expect(parseHandicapInput('+4.3'), -4.3);
      expect(parseHandicapInput(' + 4.3 '), -4.3);
      expect(parseHandicapInput('+4,3'), -4.3);
      expect(parseHandicapInput('-4.3'), -4.3);
    });

    test('keeps regular handicaps unchanged', () {
      expect(parseHandicapInput('12.5'), 12.5);
      expect(parseHandicapInput('8'), 8);
      expect(parseHandicapInput('.5'), 0.5);
    });

    test('scratch is plain zero with or without a sign', () {
      for (final text in ['0', '+0', '-0.0']) {
        expect(parseHandicapInput(text).toString(), '0.0');
      }
    });

    test('rejects text that is not a handicap', () {
      for (final text in ['', '+', '4..3', '++4', 'abc']) {
        expect(parseHandicapInput(text), isNull, reason: text);
      }
    });
  });

  test('formatHandicap shows a plus and never a minus', () {
    expect(formatHandicap(-4.3), '+4.3');
    expect(formatHandicap(12.5), '12.5');
    expect(formatHandicap(12), '12.0');
    expect(formatHandicap(0), '0.0');
    expect(formatHandicap(-0.0), '0.0');
  });

  test('saving an unchanged plus handicap keeps its value', () {
    expect(parseHandicapInput(formatHandicap(-4.3)), -4.3);
  });

  testWidgets('the + button adds and removes the plus', (tester) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        // About the width the field gets beside Age on a small phone.
        body: SizedBox(
          width: 128,
          child: CgHandicapField(controller: controller, hint: '12.5'),
        ),
      ),
    ));

    await tester.enterText(find.byType(TextField), '4.3');
    await tester.tap(find.byTooltip('Plus handicap'));
    await tester.pump();
    expect(controller.text, '+4.3');
    expect(parseHandicapInput(controller.text), -4.3);

    await tester.tap(find.byTooltip('Plus handicap'));
    await tester.pump();
    expect(controller.text, '4.3');
    expect(tester.takeException(), isNull);
  });
}
