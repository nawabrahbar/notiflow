import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:notification_handler/data/repositories/schedule_repository.dart';
import 'package:notification_handler/domain/models/global_vip.dart';
import 'package:notification_handler/platform/platform_factory.dart';
import 'package:notification_handler/presentation/screens/settings_screen.dart';
import 'package:notification_handler/presentation/theme/app_theme.dart';
import 'package:notification_handler/presentation/widgets/global_vip_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'new_screens_test.dart' show MockPlatformService, flushFontsAndSettle;

class _VipRepository extends ScheduleRepository {
  _VipRepository() : super(platformService: MockPlatformService());

  final List<GlobalVip> vips = [];
  bool fail = false;
  Completer<void>? gate;

  @override
  List<GlobalVip> get globalVips => List.unmodifiable(vips);

  void setConfigured() {
    vips.add(const GlobalVip(id: 'vip', name: 'Family'));
    notifyListeners();
  }

  Future<void> _wait() async {
    await gate?.future;
    if (fail) throw StateError('failed');
  }

  @override
  Future<void> saveGlobalVip(GlobalVip vip) async {
    await _wait();
    vips.removeWhere((item) => item.id == vip.id);
    vips.add(vip);
    notifyListeners();
  }

  @override
  Future<void> deleteGlobalVip(String id) async {
    await _wait();
    vips.removeWhere((vip) => vip.id == id);
    notifyListeners();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _VipRepository repository;

  setUp(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    repository = _VipRepository();
  });
  tearDown(() => repository.dispose());

  Future<void> open(
    WidgetTester tester, {
    Size size = const Size(390, 844),
    double scale = 1,
    bool dark = false,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () =>
                  showGlobalVipSheet(context, repository: repository),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await flushFontsAndSettle(tester);
  }

  Future<void> tapVisible(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await flushFontsAndSettle(tester);
  }

  Future<void> selectVipAction(
    WidgetTester tester,
    String id,
    String action,
  ) async {
    await tapVisible(tester, find.byKey(ValueKey('global-vip-actions-$id')));
    await tapVisible(tester, find.byKey(ValueKey('global-vip-$action-$id')));
  }

  testWidgets('standalone VIP editor cancels and retries a failed save', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showGlobalVipEditor(
                context,
                repository: repository,
                senderName: 'Dr. Sahibah ❤️',
              ),
              child: const Text('Open editor'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open editor'));
    await flushFontsAndSettle(tester);
    await tester.tap(find.text('Cancel'));
    await flushFontsAndSettle(tester);
    expect(repository.vips, isEmpty);
    expect(find.text('Open editor'), findsOneWidget);

    await tester.tap(find.text('Open editor'));
    await flushFontsAndSettle(tester);
    repository.fail = true;
    await tester.tap(find.byKey(const ValueKey('global-vip-save')));
    await flushFontsAndSettle(tester);
    expect(
      find.text('Could not save this VIP. Please try again.'),
      findsOneWidget,
    );
    expect(repository.vips, isEmpty);
    repository.fail = false;
    await tester.tap(find.byKey(const ValueKey('global-vip-save')));
    await flushFontsAndSettle(tester);
    expect(repository.vips.single.name, 'Dr. Sahibah ❤️');
    expect(find.text('Open editor'), findsOneWidget);
  });

  testWidgets('VIP rows show labeled aliases and separate actions', (
    tester,
  ) async {
    repository.vips.addAll([
      const GlobalVip(id: 'a', name: 'Alex', aliases: ['Al']),
      const GlobalVip(id: 'b', name: 'Sam', aliases: ['Sammy', 'S']),
      const GlobalVip(id: 'c', name: 'Family'),
    ]);
    await open(tester);
    expect(find.text('Alias: Al'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const ValueKey('global-vip-row-c')));
    await tester.pumpAndSettle();
    expect(find.text('Aliases: Sammy, S'), findsOneWidget);
    final first = find.byKey(const ValueKey('global-vip-row-a'));
    final second = find.byKey(const ValueKey('global-vip-row-b'));
    expect(tester.getSize(first).height, lessThanOrEqualTo(90));
    expect(tester.getRect(first).bottom, lessThan(tester.getRect(second).top));
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is Semantics &&
            widget.properties.label == 'Enable Alex as a VIP',
      ),
      findsOneWidget,
    );
    expect(tester.widget<Text>(find.text('Alex')).style!.fontSize, 15);
    expect(tester.widget<Text>(find.text('Alias: Al')).style!.fontSize, 13);
    expect(find.byTooltip('Actions for Alex'), findsOneWidget);
    expect(find.byKey(const ValueKey('global-vip-edit-a')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('long names remain available and compact switches are tappable', (
    tester,
  ) async {
    const name = 'A very long person or group name that does not fit';
    repository.vips.add(const GlobalVip(id: 'long', name: name));
    await open(tester);
    final title = find.text(name);
    await tester.ensureVisible(title);
    await tester.pumpAndSettle();
    final text = tester.widget<Text>(title);
    expect(text.maxLines, 1);
    expect(text.overflow, TextOverflow.ellipsis);
    expect(
      (tester.renderObject(title) as RenderParagraph).didExceedMaxLines,
      isTrue,
    );
    expect(find.byTooltip(name), findsOneWidget);
    final semantics = tester.ensureSemantics();
    expect(tester.getSemantics(title).label, name);
    semantics.dispose();
    await tester.longPress(title);
    await tester.pumpAndSettle();
    expect(find.text(name), findsNWidgets(2));
    final toggle = find.byKey(const ValueKey('global-vip-toggle-long'));
    expect(tester.getSize(toggle), const Size(48, 48));
    final icon = find.descendant(
      of: find.byKey(const ValueKey('global-vip-actions-long')),
      matching: find.byIcon(Icons.more_vert_rounded),
    );
    expect(tester.getSize(icon).height, 24);
    await tester.tapAt(tester.getTopLeft(toggle) + const Offset(4, 4));
    await flushFontsAndSettle(tester);
    expect(repository.vips.single.enabled, isFalse);
    await tester.tapAt(tester.getTopLeft(toggle) + const Offset(44, 44));
    await flushFontsAndSettle(tester);
    expect(repository.vips.single.enabled, isTrue);
    await selectVipAction(tester, 'long', 'edit');
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('global-vip-name')))
          .controller!
          .text,
      name,
    );
  });

  testWidgets('list footer places Close before Add VIP in one row', (
    tester,
  ) async {
    await open(tester);
    final close = find.widgetWithText(OutlinedButton, 'Close');
    final add = find.byKey(const ValueKey('global-vip-add'));
    await tester.ensureVisible(add);
    await tester.pumpAndSettle();
    final closeRect = tester.getRect(close);
    final addRect = tester.getRect(add);
    expect(closeRect.center.dy, addRect.center.dy);
    expect(closeRect.right, lessThan(addRect.left));
    expect(addRect.right, tester.getRect(find.byType(BottomSheet)).right - 20);
    await tester.tap(close);
    await flushFontsAndSettle(tester);
    expect(find.byKey(const ValueKey('global-vip-add')), findsNothing);
  });

  testWidgets('list footer wraps right-aligned on a narrow screen', (
    tester,
  ) async {
    await open(tester, size: const Size(240, 800), scale: 2);
    final close = find.widgetWithText(OutlinedButton, 'Close');
    final add = find.byKey(const ValueKey('global-vip-add'));
    await tester.ensureVisible(add);
    await tester.pumpAndSettle();
    final closeRect = tester.getRect(close);
    final addRect = tester.getRect(add);
    expect(closeRect.bottom, lessThanOrEqualTo(addRect.top));
    expect(closeRect.right, closeTo(addRect.right, .01));
    expect(tester.takeException(), isNull);
  });

  testWidgets('add, edit, toggle and delete with cancellation', (tester) async {
    await open(tester);
    expect(
      find.text('No VIP people or groups yet. Add one to get started.'),
      findsOneWidget,
    );
    expect(
      find.textContaining(
        'Names are not verified identities. Another person using the same name may match.',
      ),
      findsOneWidget,
    );
    await tapVisible(tester, find.byKey(const ValueKey('global-vip-add')));
    expect(find.text('Person or group name'), findsOneWidget);
    final name = tester.widget<TextField>(
      find.byKey(const ValueKey('global-vip-name')),
    );
    final aliases = tester.widget<TextField>(
      find.byKey(const ValueKey('global-vip-aliases')),
    );
    expect(name.style!.fontSize, 15);
    expect(aliases.style, name.style);
    expect(aliases.minLines, 2);
    expect(aliases.maxLines, 5);
    await tapVisible(tester, find.byKey(const ValueKey('global-vip-save')));
    expect(find.text('Enter a name.'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('global-vip-name')),
      ' Mom ',
    );
    await tester.enterText(
      find.byKey(const ValueKey('global-vip-aliases')),
      'Mum\n Mother ',
    );
    await tapVisible(tester, find.byKey(const ValueKey('global-vip-save')));
    expect(repository.vips.single.name, 'Mom');
    expect(repository.vips.single.aliases, ['Mum', 'Mother']);
    final id = repository.vips.single.id;

    await tapVisible(tester, find.byKey(ValueKey('global-vip-toggle-$id')));
    expect(repository.vips.single.enabled, isFalse);
    await selectVipAction(tester, id, 'edit');
    await tester.enterText(
      find.byKey(const ValueKey('global-vip-name')),
      'Changed',
    );
    await tapVisible(tester, find.text('Cancel'));
    expect(repository.vips.single.name, 'Mom');

    await selectVipAction(tester, id, 'edit');
    await tester.enterText(
      find.byKey(const ValueKey('global-vip-name')),
      'Mother',
    );
    await tapVisible(tester, find.byKey(const ValueKey('global-vip-save')));
    expect(repository.vips.single.id, id);
    expect(repository.vips.single.name, 'Mother');
    expect(repository.vips.single.enabled, isFalse);

    await selectVipAction(tester, id, 'delete');
    await tester.tap(find.text('Cancel').last);
    await flushFontsAndSettle(tester);
    expect(repository.vips, hasLength(1));
    await selectVipAction(tester, id, 'delete');
    await tester.tap(find.text('Delete').last);
    await flushFontsAndSettle(tester);
    expect(repository.vips, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a group name can be saved as a global VIP', (tester) async {
    await open(tester);
    await tapVisible(tester, find.byKey(const ValueKey('global-vip-add')));
    await tester.enterText(
      find.byKey(const ValueKey('global-vip-name')),
      'Family group',
    );
    await tapVisible(tester, find.byKey(const ValueKey('global-vip-save')));
    expect(repository.vips.single.name, 'Family group');
  });

  testWidgets('failure stays visible and save can be retried', (tester) async {
    await open(tester);
    await tapVisible(tester, find.byKey(const ValueKey('global-vip-add')));
    await tester.enterText(
      find.byKey(const ValueKey('global-vip-name')),
      'Alex',
    );
    repository.fail = true;
    await tapVisible(tester, find.byKey(const ValueKey('global-vip-save')));
    expect(find.byKey(const ValueKey('global-vip-error')), findsOneWidget);
    expect(repository.vips, isEmpty);
    repository.fail = false;
    await tapVisible(tester, find.byKey(const ValueKey('global-vip-save')));
    expect(repository.vips.single.name, 'Alex');
  });

  testWidgets('Back and barrier dismiss drafts without saving', (tester) async {
    await open(tester);
    await tapVisible(tester, find.byKey(const ValueKey('global-vip-add')));
    await tester.enterText(
      find.byKey(const ValueKey('global-vip-name')),
      'Draft',
    );
    await tester.binding.handlePopRoute();
    await flushFontsAndSettle(tester);
    expect(find.byKey(const ValueKey('global-vip-add')), findsOneWidget);
    expect(repository.vips, isEmpty);
    await tester.tapAt(const Offset(10, 10));
    await flushFontsAndSettle(tester);
    expect(find.byKey(const ValueKey('global-vip-add')), findsNothing);
    expect(repository.vips, isEmpty);
  });

  testWidgets('pending save cannot be dismissed or submitted twice', (
    tester,
  ) async {
    await open(tester);
    await tapVisible(tester, find.byKey(const ValueKey('global-vip-add')));
    await tester.enterText(
      find.byKey(const ValueKey('global-vip-name')),
      'Alex',
    );
    repository.gate = Completer<void>();
    await tester.ensureVisible(find.byKey(const ValueKey('global-vip-save')));
    await tester.tap(find.byKey(const ValueKey('global-vip-save')));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.byKey(const ValueKey('global-vip-save')), findsOneWidget);
    await tester.tapAt(const Offset(10, 10));
    await tester.pump();
    expect(find.byKey(const ValueKey('global-vip-save')), findsOneWidget);
    final handleCenter = tester.getCenter(
      find.byKey(const ValueKey('global-vip-handle')),
    );
    await tester.dragFrom(handleCenter, const Offset(0, 500));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byKey(const ValueKey('global-vip-save')), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.byKey(const ValueKey('global-vip-save')))
          .onPressed,
      isNull,
    );
    repository.gate!.complete();
    await flushFontsAndSettle(tester);
    expect(repository.vips, hasLength(1));
  });

  testWidgets('editor actions stay reachable above the keyboard', (
    tester,
  ) async {
    await open(tester);
    addTearDown(tester.view.resetViewInsets);
    await tapVisible(tester, find.byKey(const ValueKey('global-vip-add')));
    await tester.tap(find.byKey(const ValueKey('global-vip-name')));
    tester.view.viewInsets = const FakeViewPadding(bottom: 260);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('global-vip-name')),
      'Family',
    );
    final save = find.byKey(const ValueKey('global-vip-save'));
    await tester.ensureVisible(save);
    await tester.pumpAndSettle();
    expect(tester.getRect(save).bottom, lessThanOrEqualTo(844 - 260));
    await tester.tap(save);
    await flushFontsAndSettle(tester);
    expect(repository.vips.single.name, 'Family');
    expect(tester.takeException(), isNull);
  });

  testWidgets('Notifications settings opens the VIP sheet', (tester) async {
    SharedPreferences.setMockInitialValues({});
    PlatformFactory.mockPlatformService = MockPlatformService();
    const channel = MethodChannel('com.notificationhandler/bridge');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (_) async => null);
    addTearDown(() {
      PlatformFactory.mockPlatformService = null;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: SettingsScreen(
          repository: repository,
          initialCategory: SettingsCategory.notifications,
          openInitialCategory: true,
        ),
      ),
    );
    await flushFontsAndSettle(tester);
    await tapVisible(
      tester,
      find.byKey(const ValueKey('settings-global-vip-card')),
    );
    expect(
      find.text('No VIP people or groups yet. Add one to get started.'),
      findsOneWidget,
    );
  });

  for (final scenario in [
    (size: const Size(390, 844), dark: false, scale: 1.0),
    (size: const Size(360, 800), dark: true, scale: 2.0),
    (size: const Size(800, 1200), dark: false, scale: 1.3),
    (size: const Size(1024, 1100), dark: true, scale: 1.3),
  ]) {
    testWidgets('settings descriptions remain visible $scenario', (
      tester,
    ) async {
      tester.view.physicalSize = scenario.size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      SharedPreferences.setMockInitialValues({});
      PlatformFactory.mockPlatformService = MockPlatformService();
      const channel = MethodChannel('com.notificationhandler/bridge');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (_) async => null);
      addTearDown(() {
        PlatformFactory.mockPlatformService = null;
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
      });
      await tester.pumpWidget(
        MaterialApp(
          theme: scenario.dark ? AppTheme.darkTheme : AppTheme.lightTheme,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(scenario.scale)),
            child: child!,
          ),
          home: SettingsScreen(
            repository: repository,
            initialCategory: SettingsCategory.notifications,
            openInitialCategory: true,
          ),
        ),
      );
      await flushFontsAndSettle(tester);
      const vipDescription =
          'Let notifications from selected people and groups through, even during quiet time.';
      Future<void> scrollTo(Finder target, double delta) async {
        await tester.scrollUntilVisible(
          target,
          delta,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.pumpAndSettle();
      }

      await scrollTo(
        find.byKey(const ValueKey('settings-global-vip-card')),
        200,
      );
      expect(find.text(vipDescription), findsOneWidget);
      repository.setConfigured();
      await flushFontsAndSettle(tester);
      expect(
        find.byKey(const ValueKey('settings-signal-importance-card')),
        findsNothing,
      );
      await scrollTo(
        find.byKey(const ValueKey('settings-global-vip-card')),
        -200,
      );
      expect(find.text(vipDescription), findsOneWidget);
      expect(find.text('1 VIP'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  for (final scenario in [
    (size: const Size(390, 844), dark: false, scale: 1.0),
    (size: const Size(360, 800), dark: true, scale: 2.0),
    (size: const Size(240, 800), dark: false, scale: 2.0),
    (size: const Size(800, 1200), dark: false, scale: 1.3),
    (size: const Size(1024, 1100), dark: true, scale: 1.3),
  ]) {
    testWidgets('responsive sheet $scenario', (tester) async {
      repository.vips.add(
        GlobalVip(
          id: 'group',
          name: 'A very long group conversation name',
          aliases: ['Another long conversation name'],
        ),
      );
      await open(
        tester,
        size: scenario.size,
        dark: scenario.dark,
        scale: scenario.scale,
      );
      expect(
        tester.getSize(find.byType(BottomSheet)).height,
        lessThanOrEqualTo(scenario.size.height * .85),
      );
      final sheet = tester.getRect(find.byType(BottomSheet));
      final handle = tester.getRect(
        find.byKey(const ValueKey('global-vip-handle')),
      );
      final heading = tester.getRect(find.byIcon(Icons.star_outline_rounded));
      expect(handle.top - sheet.top, 12);
      expect(handle.height, 4);
      expect(handle.center.dx, sheet.center.dx);
      expect(heading.top - handle.bottom, greaterThanOrEqualTo(16));
      expect(
        tester.widget<BottomSheet>(find.byType(BottomSheet)).backgroundColor,
        scenario.dark
            ? AppTheme.darkSurfaceContainerHigh
            : AppTheme.lightSurfaceContainerLowest,
      );
      await tester.ensureVisible(
        find.byKey(const ValueKey('global-vip-actions-group')),
      );
      await tester.pumpAndSettle();
      if (scenario.size.width <= 360) {
        expect(
          tester
              .getRect(find.byKey(const ValueKey('global-vip-toggle-group')))
              .top,
          greaterThanOrEqualTo(
            tester
                .getRect(find.text('Alias: Another long conversation name'))
                .bottom,
          ),
        );
      }
      expect(tester.takeException(), isNull);
      final menu = find.byKey(const ValueKey('global-vip-actions-group'));
      expect(tester.getSize(menu), const Size.square(48));
      await tapVisible(tester, menu);
      expect(find.text('Move In'), findsNothing);
      final colors = Theme.of(tester.element(menu)).colorScheme;
      for (final entry in [
        (label: 'Edit', icon: Icons.edit_outlined, color: colors.onSurface),
        (
          label: 'Delete',
          icon: Icons.delete_outline_rounded,
          color: colors.error,
        ),
      ]) {
        final icon = find.byIcon(entry.icon);
        final label = find.text(entry.label);
        expect(tester.getRect(label).left - tester.getRect(icon).right, 12);
        expect(tester.widget<Icon>(icon).color, entry.color);
        expect(tester.widget<Text>(label).style?.color, entry.color);
      }
      await tapVisible(
        tester,
        find.byKey(const ValueKey('global-vip-edit-group')),
      );
      expect(find.text('Edit VIP'), findsOneWidget);
      await tapVisible(tester, find.text('Cancel'));
      await tapVisible(tester, find.byKey(const ValueKey('global-vip-add')));
      expect(find.byKey(const ValueKey('global-vip-handle')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tapVisible(tester, find.text('Cancel'));
      expect(
        repository.vips.single.name,
        'A very long group conversation name',
      );
      expect(tester.takeException(), isNull);
    });
  }
}
