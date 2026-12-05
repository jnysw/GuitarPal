import 'package:flutter_test/flutter_test.dart';
import 'package:guitar_pal/media/playback/loop_controller.dart';

void main() {
  test('validates loop ranges', () {
    expect(
      () => LoopRange(
        start: const Duration(seconds: 4),
        end: const Duration(seconds: 4),
      ),
      throwsArgumentError,
    );
  });

  test('seeks to A near B and counts completed loops', () {
    final controller = LoopController(
      tolerance: const Duration(milliseconds: 150),
    )..setStart(const Duration(seconds: 2));
    expect(controller.setEnd(const Duration(seconds: 5)), isTrue);
    expect(controller.setEnabled(true), isTrue);

    expect(
      controller.seekTargetFor(
        const Duration(milliseconds: 4800),
        isAdvancing: true,
      ),
      isNull,
    );
    expect(
      controller.seekTargetFor(
        const Duration(milliseconds: 4860),
        isAdvancing: true,
      ),
      const Duration(seconds: 2),
    );
    expect(controller.completedLoops, 1);
  });

  test('counts an end crossing once until playback returns below B', () {
    final controller =
        LoopController(tolerance: const Duration(milliseconds: 150))..setRange(
          LoopRange(
            start: const Duration(seconds: 2),
            end: const Duration(seconds: 5),
          ),
        );

    controller.seekTargetFor(const Duration(seconds: 2), isAdvancing: true);
    expect(
      controller.seekTargetFor(
        const Duration(milliseconds: 4900),
        isAdvancing: true,
      ),
      const Duration(seconds: 2),
    );
    expect(
      controller.seekTargetFor(
        const Duration(milliseconds: 4950),
        isAdvancing: true,
      ),
      isNull,
    );
    expect(controller.completedLoops, 1);
    expect(controller.totalCompletedLoops, 1);

    expect(
      controller.seekTargetFor(const Duration(seconds: 2), isAdvancing: true),
      isNull,
    );
    expect(
      controller.seekTargetFor(const Duration(seconds: 5), isAdvancing: true),
      const Duration(seconds: 2),
    );
    expect(controller.completedLoops, 2);
    expect(controller.totalCompletedLoops, 2);
  });

  test('total loop count survives switching ranges', () {
    final controller = LoopController()
      ..setRange(
        LoopRange(
          start: const Duration(seconds: 1),
          end: const Duration(seconds: 2),
        ),
      )
      ..seekTargetFor(const Duration(seconds: 1), isAdvancing: true)
      ..seekTargetFor(const Duration(seconds: 2), isAdvancing: true)
      ..setRange(
        LoopRange(
          start: const Duration(seconds: 3),
          end: const Duration(seconds: 4),
        ),
      )
      ..seekTargetFor(const Duration(seconds: 3), isAdvancing: true)
      ..seekTargetFor(const Duration(seconds: 4), isAdvancing: true);

    expect(controller.completedLoops, 1);
    expect(controller.totalCompletedLoops, 2);
  });

  test('rejects B before A and disables incomplete ranges', () {
    final controller = LoopController()..setStart(const Duration(seconds: 8));

    expect(controller.setEnd(const Duration(seconds: 6)), isFalse);
    expect(controller.setEnabled(true), isFalse);
    expect(controller.enabled, isFalse);
  });

  test('ignores a delayed manual seek across B until playback restarts', () {
    const a = Duration(seconds: 2);
    const b = Duration(seconds: 4);
    final controller = LoopController()..setRange(LoopRange(start: a, end: b));

    controller.seekTargetFor(a, isAdvancing: true);
    controller.onManualSeek(const Duration(seconds: 5));
    // A pending seek may still receive an old position from before B.
    controller.seekTargetFor(const Duration(seconds: 3), isAdvancing: true);
    expect(controller.seekTargetFor(b, isAdvancing: true), a);
    expect(controller.totalCompletedLoops, 0);

    controller.seekTargetFor(a, isAdvancing: true);
    expect(controller.seekTargetFor(b, isAdvancing: true), a);
    expect(controller.totalCompletedLoops, 1);
  });

  test('pausing within the range keeps playback progress before B', () {
    const a = Duration(seconds: 2);
    const b = Duration(seconds: 4);
    const middle = Duration(seconds: 3);
    final controller = LoopController()..setRange(LoopRange(start: a, end: b));

    controller.seekTargetFor(middle, isAdvancing: true);
    expect(controller.seekTargetFor(middle, isAdvancing: false), isNull);
    expect(controller.totalCompletedLoops, 0);
    expect(controller.seekTargetFor(b, isAdvancing: true), a);
    expect(controller.totalCompletedLoops, 1);
  });
}
