import 'package:admin_control/pages/audit/audit_page.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grove/grove.dart';
import 'package:material_ui/material_ui.dart';
import 'package:services/providers/grove_provider.dart';
import 'package:services/services.dart';
import 'package:ui/ui.dart';

class _AuditTransport extends WebSocketGroveTransport {
  _AuditTransport()
    : super(uri: Uri.parse('ws://localhost'), accessToken: () async => '');

  final requests = <Json>[];
  bool newEntry = false;

  @override
  Future<Json> audit(Json filters) async {
    requests.add(filters);
    final more = filters.containsKey('before');
    return {
      'entityTypes': ['identity.user'],
      if (!more) 'next': '2:0',
      'entries': [
        if (!more && newEntry)
          {
            'key': '3:0',
            'actor': 'auth0|admin',
            'action': 'create',
            'type': 'identity.user',
            'entityId': 'auth0|new',
            'timestamp': '2026-01-02T00:00:00Z',
            'label': 'New user',
            'changes': <Json>[],
          },
        for (var index = 0; index < (more ? 1 : 30); index++)
          {
            'key': more ? '1:0' : '2:$index',
            'actor': 'auth0|admin',
            'action': more ? 'create' : 'update',
            'type': 'identity.user',
            'entityId': 'auth0|scout',
            'timestamp': '2026-01-01T00:00:00Z',
            'label': 'Scout',
            'changes': [
              {'field': 'name', 'before': 'Old name', 'after': 'Scout'},
            ],
          },
      ],
    };
  }
}

void main() {
  testWidgets(
    'loads a linked record, opens details, paginates, and applies a filter',
    (tester) async {
      final transport = _AuditTransport();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            honeycombActionsProvider.overrideWithValue(transport),
            permissionCheckerProvider.overrideWithValue(
              const PermissionChecker(permissions: {PermissionKey.auditRead}),
            ),
          ],
          child: const MaterialApp(
            home: BearingsAppShellScope(
              isDesktop: true,
              child: AuditPage(
                entityType: 'identity.user',
                entityId: 'auth0|scout',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(transport.requests.single, {
        'type': 'identity.user',
        'entityId': 'auth0|scout',
      });
      await tester.tap(find.text('auth0|admin changed the user “Scout”').first);
      await tester.pumpAndSettle();
      expect(find.text('Old name'), findsOneWidget);
      expect(find.text('Name'), findsOneWidget);
      expect(find.text('Show raw JSON'), findsNothing);
      await tester.tap(find.text('Technical details'));
      await tester.pumpAndSettle();
      expect(find.text('Show raw JSON'), findsOneWidget);
      tester.state<NavigatorState>(find.byType(Navigator).first).pop();
      await tester.pumpAndSettle();
      transport.newEntry = true;
      await tester.pump(const Duration(seconds: 15));
      await tester.pumpAndSettle();
      expect(
        find.text('auth0|admin added the user “New user”'),
        findsOneWidget,
      );

      await tester.drag(find.byType(ListView), const Offset(0, -5000));
      await tester.pumpAndSettle();
      expect(transport.requests.last['before'], '2:0');
      expect(
        transport.requests
            .where((request) => request.containsKey('before'))
            .length,
        1,
      );

      await tester.drag(find.byType(ListView), const Offset(0, 8000));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Anyone'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('auth0|admin').last);
      await tester.pumpAndSettle();
      expect(transport.requests.last, {
        'actor': 'auth0|admin',
        'type': 'identity.user',
        'entityId': 'auth0|scout',
      });
    },
  );

  testWidgets('renders grouped picklist sessions with an entity-aware diff', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final transport = _PicklistTransport();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          honeycombActionsProvider.overrideWithValue(transport),
          permissionCheckerProvider.overrideWithValue(
            const PermissionChecker(permissions: {PermissionKey.auditRead}),
          ),
        ],
        child: const MaterialApp(
          home: BearingsAppShellScope(isDesktop: true, child: AuditPage()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.text('auth0|admin made 2 edits to the picklist “First pick”'),
      findsOneWidget,
    );
    expect(
      find.text('Added 1 team, removed 1 team, reordered 1 team'),
      findsOneWidget,
    );
    await tester.tap(
      find.text('auth0|admin made 2 edits to the picklist “First pick”'),
    );
    await tester.pumpAndSettle();

    expect(find.text('Added Team 9 at #3'), findsOneWidget);
    expect(find.text('Removed Team 1 (was #1)'), findsOneWidget);
    expect(find.text('Moved Team 3 from #3 to #1'), findsOneWidget);
    expect(find.text('Edit timeline (2)'), findsOneWidget);
    expect(find.textContaining('teamChanges'), findsNothing);
    expect(find.textContaining('list-1'), findsNothing);
  });
}

class _PicklistTransport extends WebSocketGroveTransport {
  _PicklistTransport()
    : super(uri: Uri.parse('ws://localhost'), accessToken: () async => '');

  @override
  Future<Json> audit(Json filters) async => {
    'entityTypes': ['strategy.picklist'],
    'entries': [
      {
        'key': '3:0',
        'timestamp': '2026-01-01T00:10:00Z',
        'actor': 'auth0|admin',
        'type': 'strategy.picklist',
        'entityId': 'list-1',
        'action': 'update',
        'label': 'First pick',
        'changes': [
          {
            'field': 'teams',
            'before': ['frc1', 'frc2', 'frc3'],
            'after': ['frc3', 'frc2', 'frc9'],
          },
        ],
        'picklist': {
          'before': ['frc1', 'frc2', 'frc3'],
          'after': ['frc3', 'frc2', 'frc9'],
          'added': ['frc9'],
          'removed': ['frc1'],
          'moved': [
            {'team': 'frc3', 'from': 3, 'to': 1},
          ],
        },
        'group': {
          'count': 2,
          'from': '2026-01-01T00:00:00Z',
          'until': '2026-01-01T00:10:00Z',
        },
        'edits': [
          {
            'key': '3:0',
            'timestamp': '2026-01-01T00:10:00Z',
            'actor': 'auth0|admin',
            'entityId': 'list-1',
            'fields': <String>[],
            'picklist': {
              'added': ['frc9'],
              'removed': <String>[],
              'moved': <Json>[],
            },
          },
          {
            'key': '2:0',
            'timestamp': '2026-01-01T00:00:00Z',
            'actor': 'auth0|admin',
            'entityId': 'list-1',
            'fields': <String>[],
            'picklist': {
              'added': <String>[],
              'removed': ['frc1'],
              'moved': <Json>[],
            },
          },
        ],
      },
    ],
  };
}
