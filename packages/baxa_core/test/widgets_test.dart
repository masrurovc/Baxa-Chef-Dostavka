import 'package:baxa_core/baxa_core.dart';
import 'package:flutter_test/flutter_test.dart';

double _contrast(Color a, Color b) {
  final l = [a.computeLuminance(), b.computeLuminance()]..sort();
  return (l[1] + .05) / (l[0] + .05);
}

void main() {
  testWidgets('til tugmalari to\'q va och fonda ham o\'qiladi', (tester) async {
    language.value = 'uz';
    final session = Session(packageName: 'test', mePath: '/me');
    for (final dark in [true, false]) {
      await tester.pumpWidget(MaterialApp(theme: baxaTheme(), home: Scaffold(body: LanguagePicker(session, dark: dark))));
      for (final chip in tester.widgetList<ChoiceChip>(find.byType(ChoiceChip))) {
        final background = chip.color!.resolve({if (chip.selected) WidgetState.selected})!;
        expect(_contrast(background, chip.labelStyle!.color!), greaterThan(4.5), reason: 'dark=$dark ${(chip.label as Text).data}');
      }
    }
  });

  testWidgets('tugma ikki marta bosilsa ham amal bir marta bajariladi', (tester) async {
    var runs = 0;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: BusyButton(label: 'Yuborish', onPressed: () async { runs++; await Future<void>.delayed(const Duration(seconds: 1)); }))));
    await tester.tap(find.byType(BusyButton));
    await tester.pump();
    await tester.tap(find.byType(BusyButton), warnIfMissed: false);
    await tester.pump(const Duration(seconds: 2));
    expect(runs, 1);
  });
}
