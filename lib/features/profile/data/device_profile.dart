import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

class DeviceProfile {
  const DeviceProfile({this.nickname = 'MelPal 练习生', this.avatar});
  final String nickname;
  final Uint8List? avatar;

  static String? validate(String input) {
    final text = input.trim();
    if (text.isEmpty) return '请输入昵称';
    if (text.runes.length > 24) return '昵称最多 24 个字符';
    if (RegExp(r'[\x00-\x1f\x7f]').hasMatch(text)) return '昵称不能包含换行或控制字符';
    return null;
  }
}

/// Guest profile only. This file never writes to an authenticated account.
/// Use a single atomic rename so cancelling/interrupting an edit doesn't
/// restore an avatar from one revision with a name from another.
class DeviceProfileStore {
  const DeviceProfileStore({this.directory = getApplicationSupportDirectory});
  final Future<Directory> Function() directory;
  Future<File> _file() async =>
      File('${(await directory()).path}/device_profile.json');

  Future<DeviceProfile> load() async {
    final file = await _file();
    if (!await file.exists()) return const DeviceProfile();
    final data = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
    final name = data['name'] as String;
    final encoded = data['avatar'] as String?;
    if (DeviceProfile.validate(name) != null) {
      throw const FormatException('本机资料读取失败');
    }
    return DeviceProfile(
      nickname: name,
      avatar: encoded == null ? null : base64Decode(encoded),
    );
  }

  Future<void> save(DeviceProfile profile) async {
    final error = DeviceProfile.validate(profile.nickname);
    if (error != null) throw FormatException(error);
    final file = await _file();
    await file.parent.create(recursive: true);
    final temporary = File('${file.path}.new');
    try {
      await temporary.writeAsString(
        jsonEncode({
          'name': profile.nickname.trim(),
          if (profile.avatar != null) 'avatar': base64Encode(profile.avatar!),
        }),
        flush: true,
      );
      await temporary.rename(file.path);
    } finally {
      if (await temporary.exists()) await temporary.delete();
    }
  }
}

final deviceProfileStoreProvider = Provider<DeviceProfileStore>(
  (ref) => const DeviceProfileStore(),
);
final deviceProfileProvider = FutureProvider<DeviceProfile>((ref) async {
  return ref.watch(deviceProfileStoreProvider).load();
}, retry: (_, _) => null);
