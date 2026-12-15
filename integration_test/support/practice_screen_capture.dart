import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

/// Optional checkpoints for capturing native surfaces with adb screencap.
/// The default test run never waits for an external capture process.
Future<void> capturePracticeScreen(WidgetTester tester, String name) async {
  if (!const bool.fromEnvironment('PRACTICE_UI_QA')) return;
  await tester.pump(const Duration(milliseconds: 450));
  debugPrint('READY_SHOT $name');
  await tester.pump(const Duration(milliseconds: 850));
}
