import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:guitar_pal/features/profile/data/device_profile.dart';

void main() {
  test(
    'guest name and avatar are saved together and can be removed independently',
    () async {
      final path = await Directory.systemTemp.createTemp('guest-profile-');
      addTearDown(() => path.delete(recursive: true));
      final store = DeviceProfileStore(directory: () async => path);
      expect((await store.load()).avatar, isNull);
      final bytes = Uint8List.fromList([0, 1, 255]);
      await store.save(DeviceProfile(nickname: '   🎸练习生   ', avatar: bytes));
      final result = await store.load();
      expect(result.nickname, '🎸练习生');
      expect(result.avatar, orderedEquals(bytes));
      await expectLater(
        store.save(const DeviceProfile(nickname: '')),
        throwsFormatException,
      );
      expect((await store.load()).nickname, result.nickname);
      await store.save(const DeviceProfile(nickname: '新名字'));
      expect((await store.load()).avatar, isNull);
      expect((await path.list().toList()).length, 1);
    },
  );
  test('nickname limit counts code points and prevents hidden line breaks', () {
    expect(DeviceProfile.validate('🎸' * 24), isNull);
    expect(DeviceProfile.validate('🎸' * 25), isNotNull);
    expect(DeviceProfile.validate('曲\n目'), isNotNull);
    expect(DeviceProfile.validate('  '), isNotNull);
  });
}
