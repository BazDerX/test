import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_application_1/main.dart';
import 'package:flutter_application_1/screens/home_screen.dart';
import 'package:flutter_application_1/screens/welcome_screen.dart';
import 'package:flutter_application_1/services/auth_service.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  testWidgets('Logout requires confirmation and clears the route stack', (
    tester,
  ) async {
    final auth = AuthService.instance;
    await tester.pumpWidget(const SanaaApp());
    final login = auth.login('sar@example.mn', 'Sanaa123');
    await tester.pump(const Duration(seconds: 1));
    await login;
    await auth.updateProfile('Саруул', 'sar@example.mn', '99112233');
    Navigator.of(tester.element(find.byType(WelcomeScreen))).pushNamed('/home');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Профайл'));
    await tester.pumpAndSettle();
    final logout = find.widgetWithText(FilledButton, 'Гарах');
    await tester.ensureVisible(logout);
    await tester.tap(logout);
    await tester.pumpAndSettle();
    expect(find.text('Гарах уу?'), findsOneWidget);
    await tester.tap(find.text('Болих'));
    await tester.pumpAndSettle();
    expect(auth.displayName, 'Саруул');
    await tester.tap(logout);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Гарах'));
    await tester.pumpAndSettle();
    expect(auth.displayName, 'Хэрэглэгч');
    expect(auth.email, isEmpty);
    expect(auth.phone, isEmpty);
    final welcome = find.byType(WelcomeScreen);
    expect(welcome, findsOneWidget);
    expect(Navigator.canPop(tester.element(welcome)), isFalse);
    expect(find.byType(HomeScreen, skipOffstage: false), findsNothing);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('sanaa.profile.sar%40example.mn.name'), 'Саруул');
  });
  testWidgets(
    'Furnish tab opens native AR directly and preserves the photo route',
    (tester) async {
      const channel = MethodChannel('sanaa/furniture_ar');
      final calls = <MethodCall>[];
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      await tester.pumpWidget(
        MaterialApp(
          home: const HomeScreen(),
          routes: {
            '/room-design': (_) => const Scaffold(body: Text('AI photo route')),
          },
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Тохижуулах').last);
      await tester.pumpAndSettle();

      final ar = find.widgetWithText(FilledButton, 'AR');
      await tester.ensureVisible(ar);
      await tester.tap(ar);
      await tester.pumpAndSettle();
      expect(calls.single.method, 'open');
      expect(calls.single.arguments, containsPair('models', isNotEmpty));
      expect(find.text('AI photo route'), findsNothing);

      final photo = find.widgetWithText(FilledButton, 'Зургаар тохижуулах');
      await tester.ensureVisible(photo);
      await tester.tap(photo);
      await tester.pumpAndSettle();
      expect(find.text('AI photo route'), findsOneWidget);
      expect(calls, hasLength(1));
    },
    variant: const TargetPlatformVariant({TargetPlatform.android}),
  );
  testWidgets('Registration validates, accepts terms and greets the user', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const SanaaApp());
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Эхлэх'));
    await tester.tap(find.text('Эхлэх'));
    await tester.pumpAndSettle();
    final submit = find.widgetWithText(FilledButton, 'Бүртгүүлэх');
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(find.text('Үйлчилгээний нөхцөлийг зөвшөөрнө үү.'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField).at(0), 'Саруул');
    await tester.enterText(
      find.byType(TextFormField).at(1),
      'saruul@example.mn',
    );
    await tester.enterText(find.byType(TextFormField).at(2), 'Sanaa123');
    await tester.enterText(find.byType(TextFormField).at(3), 'Sanaa123');
    await tester.pump();
    await tester.ensureVisible(find.byTooltip('Нууц үг харуулах'));
    await tester.tap(find.byTooltip('Нууц үг харуулах'));
    await tester.pump();
    expect(
      tester.widget<TextField>(find.byType(TextField).last).obscureText,
      isFalse,
    );
    await tester.ensureVisible(find.byType(Checkbox));
    await tester.tap(find.byType(Checkbox));
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 1));
    expect(find.text('Сайн уу, Саруул 👋'), findsOneWidget);
    await tester.tap(find.text('Тавилга'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Хадгалах').first);
    await tester.pump();
    expect(find.byTooltip('Хадгалснаас хасах'), findsOneWidget);
    await tester.tap(find.text('Профайл'));
    await tester.pumpAndSettle();
    expect(find.text('Хадгалсан тавилга: 1'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Mock login reaches home', (tester) async {
    await tester.pumpWidget(const SanaaApp());
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Нэвтрэх'));
    await tester.tap(find.text('Нэвтрэх'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, '99112233');
    await tester.enterText(find.byType(TextFormField).last, 'demo');
    final submit = find.widgetWithText(FilledButton, 'Нэвтрэх');
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle(const Duration(seconds: 1));
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Registration fits a small viewport with keyboard', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const SanaaApp());
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Эхлэх'));
    await tester.tap(find.text('Эхлэх'));
    await tester.pumpAndSettle();
    tester.view.viewInsets = const FakeViewPadding(bottom: 260);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Бүртгүүлэх'));
    expect(tester.takeException(), isNull);
  });
}
