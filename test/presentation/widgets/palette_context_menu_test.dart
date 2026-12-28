import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sola/presentation/widgets/palette_context_menu.dart';

void main() {
  testWidgets('empty actions return child', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: PaletteContextMenu(actions: [], child: Text('reader')),
      ),
    );

    expect(find.text('reader'), findsOneWidget);
    expect(find.byIcon(Icons.search), findsNothing);
  });

  testWidgets('short drag closes without selecting', (tester) async {
    var selected = false;
    await tester.pumpWidget(_menu(() => selected = true));

    await tester.drag(find.text('reader'), const Offset(0, 20));
    await tester.pumpAndSettle();

    expect(selected, isFalse);
  });

  testWidgets('drag and release selects the centered action', (tester) async {
    var selected = false;
    await tester.pumpWidget(_menu(() => selected = true));

    await tester.drag(find.text('reader'), const Offset(0, 220));
    await tester.pumpAndSettle();

    expect(selected, isTrue);
  });

  testWidgets('disabled action does not select', (tester) async {
    var selected = false;
    await tester.pumpWidget(
      MaterialApp(
        home: PaletteContextMenu(
          actions: [
            [
              PaletteAction(
                icon: Icons.search,
                label: 'Search',
                disabledWhen: () => true,
                onSelected: () => selected = true,
              ),
            ],
          ],
          child: const Text('reader'),
        ),
      ),
    );

    await tester.drag(find.text('reader'), const Offset(0, 220));
    await tester.pumpAndSettle();

    expect(selected, isFalse);
  });

  testWidgets('release over a gap closes without selecting', (tester) async {
    var selected = false;
    await tester.pumpWidget(
      MaterialApp(
        home: PaletteContextMenu(
          center: 0,
          actions: [
            [
              PaletteAction(
                icon: Icons.search,
                label: 'Search',
                onSelected: () => selected = true,
              ),
            ],
            const [],
          ],
          child: const Text('reader'),
        ),
      ),
    );

    await tester.drag(find.text('reader'), const Offset(140, 360));
    await tester.pumpAndSettle();

    expect(selected, isFalse);
  });
}

Widget _menu(VoidCallback onSelected) {
  return MaterialApp(
    home: PaletteContextMenu(
      actions: [
        [
          PaletteAction(
            icon: Icons.search,
            label: 'Search',
            onSelected: onSelected,
          ),
        ],
      ],
      child: const Text('reader'),
    ),
  );
}
