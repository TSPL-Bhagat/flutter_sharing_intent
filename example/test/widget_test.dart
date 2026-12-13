import 'package:flutter/services.dart';
import 'package:flutter_sharing_intent_example/main.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('flutter_sharing_intent');
  const eventChannel = EventChannel('flutter_sharing_intent/events-sharing');

  setUp(() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    // Nothing was shared: native returns null for the initial sharing.
    messenger.setMockMethodCallHandler(channel, (call) async => null);
    messenger.setMockStreamHandler(
      eventChannel,
      MockStreamHandler.inline(onListen: (_, __) {}),
    );
  });

  tearDown(() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, null);
    messenger.setMockStreamHandler(eventChannel, null);
  });

  testWidgets('shows the sharing screen once nothing was shared',
      (WidgetTester tester) async {
    await tester.pumpWidget(const MyApp());
    await tester.pumpAndSettle();

    expect(find.textContaining('Sharing data'), findsOneWidget);
    expect(find.text('Share Logs'), findsOneWidget);
  });
}
