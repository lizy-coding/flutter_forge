import 'package:material_ui/material_ui.dart';
import 'package:flutter_forge_app/modules/platform/system_notification/module_entry.dart';
import 'package:flutter_forge_app/modules/platform/system_notification/notification_session.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forge_notification_bridge/forge_notification_bridge.dart';

class FakeNotificationPlatform extends ForgeNotificationPlatform {
  NotificationCapabilities capabilities = const NotificationCapabilities(
    postingSupported: true,
    permissionQuerySupported: true,
    permissionRequestSupported: true,
    cancelSupported: true,
  );
  NotificationPermissionState state = NotificationPermissionState.notDetermined;
  ForgeNotificationOutcome<PostedNotification> postOutcome =
      ForgeNotificationOutcome.available(const PostedNotification(id: 'n-1'));
  final postedContent = <NotificationContent>[];
  final cancelledIds = <String>[];

  @override
  Future<NotificationCapabilities> queryCapabilities() async => capabilities;

  @override
  Future<ForgeNotificationOutcome<NotificationPermissionState>>
  queryPermissionState() async => ForgeNotificationOutcome.available(state);

  @override
  Future<ForgeNotificationOutcome<NotificationPermissionState>>
  requestPermission() async {
    state = NotificationPermissionState.granted;
    return ForgeNotificationOutcome.available(state);
  }

  @override
  Future<ForgeNotificationOutcome<PostedNotification>> post(
    NotificationContent content,
  ) async {
    postedContent.add(content);
    return postOutcome;
  }

  @override
  Future<ForgeNotificationOutcome<bool>> cancel(String id) async {
    cancelledIds.add(id);
    return ForgeNotificationOutcome.available(true);
  }
}

ForgeNotifications fakeBridge(FakeNotificationPlatform platform) =>
    ForgeNotifications(platform: platform);

class _FlakyNotifications extends FakeNotificationPlatform {
  bool queryThrows = false;
  bool postThrows = false;

  @override
  Future<NotificationCapabilities> queryCapabilities() async {
    if (queryThrows) throw StateError('private-adapter-data');
    return super.queryCapabilities();
  }

  @override
  Future<ForgeNotificationOutcome<PostedNotification>> post(
    NotificationContent content,
  ) async {
    if (postThrows) throw StateError('private-adapter-data');
    return super.post(content);
  }
}

void main() {
  test(
    'T2-08 revoked or absent capability cannot reuse an old grant',
    () async {
      final fake = FakeNotificationPlatform()
        ..state = NotificationPermissionState.granted;
      final s = NotificationSession(fakeBridge(fake));
      addTearDown(s.dispose);
      await s.initialize();
      await s.post('allowed', 'local');
      expect(fake.postedContent, hasLength(1));
      fake.state = NotificationPermissionState.denied;
      await s.initialize();
      await s.post('denied', 'local');
      expect(s.permissionText, contains('已拒绝'));
      expect(fake.postedContent, hasLength(1));
      await s.cancel('n-1');
      expect(fake.cancelledIds, ['n-1']);
      fake.capabilities = const NotificationCapabilities.none();
      await s.initialize();
      expect(s.permissionState, isNull);
      expect(s.permissionText, contains('不支持'));
      await s.post('unsupported', 'local');
      await s.cancel('n-1');
      expect(fake.postedContent, hasLength(1));
      expect(fake.cancelledIds, ['n-1']);
    },
  );

  testWidgets(
    'T2-08 failed capability probe degrades and recovers only on explicit retry',
    (tester) async {
      final fake = _FlakyNotifications()..queryThrows = true;
      await tester.pumpWidget(
        MaterialApp(
          home: SystemNotificationEntry(notifications: fakeBridge(fake)),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.textContaining('能力查询失败'), findsOneWidget);
      final post = find.ancestor(
        of: find.text('投递通知'),
        matching: find.byWidgetPredicate((w) => w is FilledButton),
      );
      expect(tester.widget<FilledButton>(post).onPressed, isNull);
      fake.queryThrows = false;
      fake.state = NotificationPermissionState.granted;
      await tester.ensureVisible(find.text('重新查询'));
      await tester.tap(find.text('重新查询'));
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(post).onPressed, isNotNull);
      expect(fake.postedContent, isEmpty);
      expect(find.textContaining('已授权'), findsWidgets);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  test(
    'T2-08 a throwing post has unknown delivery and never retries by itself',
    () async {
      final fake = _FlakyNotifications()..postThrows = true;
      final session = NotificationSession(fakeBridge(fake));
      addTearDown(session.dispose);
      await session.initialize();
      await session.post('test', 'body');
      expect(session.loading, isFalse);
      expect(session.logs.last, contains('投递结果未知'));
      expect(session.logs.join(), isNot(contains('private-adapter-data')));
      fake.postThrows = false;
      await session.initialize();
      expect(fake.postedContent, isEmpty);
      await session.post('manual retry', 'body');
      expect(fake.postedContent.single.title, 'manual retry');
    },
  );
  testWidgets('key operation works at 360dp with large text', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 800);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final platform = FakeNotificationPlatform();
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(1.5)),
          child: child!,
        ),
        home: SystemNotificationEntry(notifications: fakeBridge(platform)),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(find.text('投递通知'));
    await tester.tap(find.text('投递通知'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(platform.postedContent, hasLength(1));
  });

  group(NotificationSession, () {
    test('initialize reads capability and permission facts', () async {
      final platform = FakeNotificationPlatform();
      final session = NotificationSession(fakeBridge(platform));

      await session.initialize();

      expect(
        session.permissionState,
        NotificationPermissionState.notDetermined,
      );
      expect(session.permissionText, contains('未决定'));
      expect(session.permissionStateName, 'notDetermined');
    });

    test('requestPermission refreshes the stored state', () async {
      final platform = FakeNotificationPlatform();
      final session = NotificationSession(fakeBridge(platform));
      await session.initialize();

      await session.requestPermission();

      expect(session.permissionState, NotificationPermissionState.granted);
      expect(session.logs.single, contains('granted'));
    });

    test('post records the delivered id', () async {
      final platform = FakeNotificationPlatform();
      final session = NotificationSession(fakeBridge(platform));

      await session.post('教学通知', '正文');

      expect(platform.postedContent.single.title, '教学通知');
      expect(session.logs.single, contains('系统已受理通知'));
      expect(session.logs.single, contains('n-1'));
    });

    test('a denied post surfaces its reason code', () async {
      final platform = FakeNotificationPlatform()
        ..postOutcome = ForgeNotificationOutcome.state(
          NotificationStatus.permissionDenied,
          'post_notifications_denied',
          '系统未授予通知权限',
        );
      final session = NotificationSession(fakeBridge(platform));

      await session.post('教学通知', '正文');

      expect(session.logs.single, contains('permissionDenied'));
      expect(session.logs.single, contains('post_notifications_denied'));
    });

    test('cancel forwards the identifier', () async {
      final platform = FakeNotificationPlatform();
      final session = NotificationSession(fakeBridge(platform));

      await session.cancel('n-1');

      expect(platform.cancelledIds, ['n-1']);
      expect(session.logs.single, contains('系统已受理撤回请求'));
    });
  });

  testWidgets('entry renders permission state and delivers a post', (
    tester,
  ) async {
    final platform = FakeNotificationPlatform();
    await tester.pumpWidget(
      MaterialApp(
        home: SystemNotificationEntry(notifications: fakeBridge(platform)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('未决定'), findsWidgets);
    expect(find.textContaining('notDetermined'), findsWidgets);

    await tester.tap(find.text('投递通知'));
    await tester.pumpAndSettle();

    expect(find.textContaining('系统已受理通知'), findsOneWidget);
    expect(platform.postedContent, hasLength(1));
  });

  testWidgets('entry hides the request button when the platform cannot ask', (
    tester,
  ) async {
    final platform = FakeNotificationPlatform()
      ..capabilities = const NotificationCapabilities(
        postingSupported: true,
        permissionQuerySupported: true,
        permissionRequestSupported: false,
        cancelSupported: true,
      );
    await tester.pumpWidget(
      MaterialApp(
        home: SystemNotificationEntry(notifications: fakeBridge(platform)),
      ),
    );
    await tester.pumpAndSettle();

    final requestButton = tester.widget<OutlinedButton>(
      find.ancestor(
        of: find.text('请求授权'),
        matching: find.byType(OutlinedButton),
      ),
    );
    expect(requestButton.onPressed, isNull);
  });
}
