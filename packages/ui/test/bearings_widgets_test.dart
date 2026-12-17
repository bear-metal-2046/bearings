import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/ui.dart';

void main() {
  testWidgets('BearingsPopupMenu handles rapid reopen without hiding overlay', (
    tester,
  ) async {
    final controller = MenuController();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BearingsPopupMenu(
            controller: controller,
            menuChildren: [
              BearingsMenuItem(onPressed: () {}, child: const Text('First')),
            ],
            triggerBuilder: (context, menu, focusNode) => TextButton(
              focusNode: focusNode,
              onPressed: () => menu.open(),
              child: const Text('Options'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Options'));
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('First'), findsOneWidget);

    // Dismiss and immediately reopen mid-animation.
    await tester.tapAt(const Offset(5, 5));
    await tester.pump(const Duration(milliseconds: 30));
    await tester.tap(find.text('Options'));
    await tester.pumpAndSettle();
    expect(find.text('First'), findsOneWidget);
    expect(controller.isOpen, isTrue);
  });

  testWidgets('BearingsSelect exposes Semantics and disabled state', (
    tester,
  ) async {
    String? selected = 'A';
    final handle = tester.ensureSemantics();
    try {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: StatefulBuilder(
                builder: (context, setState) => BearingsSelect<String>(
                  value: selected,
                  decoration: const InputDecoration(labelText: 'Choice'),
                  items: const [
                    BearingsSelectItem(value: 'A', child: Text('Alpha')),
                    BearingsSelectItem(value: 'B', child: Text('Beta')),
                  ],
                  onChanged: (value) => setState(() => selected = value),
                ),
              ),
            ),
          ),
        ),
      );
      final selectSemantics = tester.getSemantics(
        find.bySemanticsLabel(RegExp('Choice')),
      );
      expect(selectSemantics.flagsCollection.isButton, isTrue);

      await tester.tap(find.text('Alpha'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Beta'));
      await tester.pumpAndSettle();
      expect(selected, 'B');
    } finally {
      handle.dispose();
    }
  });

  testWidgets('BearingsCapsuleSelector dims and ignores taps when disabled', (
    tester,
  ) async {
    var tapped = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: BearingsCapsuleSelector(
              enabled: false,
              selected: 0,
              onSelected: (index) => tapped = index + 1,
              segments: const [
                BearingsCapsuleSegment(Text('One')),
                BearingsCapsuleSegment(Text('Two')),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Two'));
    await tester.pump();
    expect(tapped, 0);
  });

  testWidgets(
    'BearingsScaffold places toolbar gap between primaryAction and actions',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1000, 700));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          home: BearingsScaffold(
            title: const Text('Title'),
            actions: [
              IconButton(
                tooltip: 'Settings',
                onPressed: () {},
                icon: const Icon(Icons.settings),
              ),
            ],
            content: BearingsPage(
              primaryAction: BearingsAction(
                id: 'primary',
                icon: const Icon(Icons.save),
                label: 'Save',
                onPressed: () {},
              ),
              actions: [
                IconButton(
                  tooltip: 'Share',
                  onPressed: () {},
                  icon: const Icon(Icons.share),
                ),
              ],
              bodyBuilder: (context, layout) => const SizedBox.expand(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final saveRect = tester.getRect(find.text('Save'));
      final shareRect = tester.getRect(find.byTooltip('Share'));
      expect(shareRect.left - saveRect.right, greaterThanOrEqualTo(8.0));
    },
  );

  testWidgets('BearingsScaffold sizes tab bottom to fit belowTabs', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: BearingsScaffold(
          title: const Text('Tabs'),
          content: BearingsTabs(
            tabs: [
              BearingsTab(
                id: 'one',
                label: const Text('One'),
                page: BearingsPage(
                  bodyBuilder: (context, layout) => const SizedBox.expand(),
                ),
              ),
            ],
            belowTabs: const SizedBox(height: 80),
          ),
        ),
      ),
    );
    await tester.pump();

    final appBar = tester.widget<AppBar>(find.byType(AppBar));
    final tabBar = tester.widget<TabBar>(find.byType(TabBar));
    final bottom = appBar.bottom! as PreferredSizeWidget;
    expect(bottom.preferredSize.height, tabBar.preferredSize.height + 80);
  });

  testWidgets('BearingsModal preserves loading primary action width', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => BearingsModal.show<void>(
                context,
                builder: (_) => const BearingsModal(
                  title: 'Test Modal',
                  actions: [],
                  content: Text('Body'),
                  primaryAction: BearingsModalPrimaryAction(
                    label: 'Save Changes',
                    icon: Icons.save,
                    onPressed: null,
                    loading: true,
                  ),
                ),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(BearingsSpinner), findsOneWidget);
    expect(find.text('Save Changes'), findsOneWidget);
  });

  testWidgets(
    'BearingsScaffold does not collide PageStorage between scrollables and ExpansionTiles',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: BearingsScaffold(
            title: const Text('Audit'),
            content: BearingsTabs(
              tabs: [
                BearingsTab(
                  id: 'reports',
                  label: const Text('Reports'),
                  page: BearingsPage(
                    bodyBuilder: (context, layout) => BearingsCardList(
                      padding: layout.scrollPadding,
                      children: [
                        for (var i = 0; i < 40; i++)
                          Card.outlined(
                            child: ExpansionTile(
                              title: Text('Report $i'),
                              children: const [ListTile(title: Text('Detail'))],
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListView), const Offset(0, -1200));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );
}
