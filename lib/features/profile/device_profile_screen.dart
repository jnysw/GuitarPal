import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/practice_design/studio.dart';
import 'account_providers.dart';
import 'data/device_profile.dart';
import 'widgets/account_avatar.dart';

class DeviceProfileScreen extends ConsumerStatefulWidget {
  const DeviceProfileScreen({super.key});
  @override
  ConsumerState<DeviceProfileScreen> createState() =>
      _DeviceProfileScreenState();
}

class _DeviceProfileScreenState extends ConsumerState<DeviceProfileScreen> {
  final _nickname = TextEditingController();
  Uint8List? _avatar;
  bool _saving = false, _initialized = false, _picking = false;
  String? _error;
  @override
  void dispose() {
    _nickname.dispose();
    super.dispose();
  }

  Future<void> _choose() async {
    if (_saving || _picking) return;
    final camera = await studioSheet<bool>(
      context,
      title: '更换头像',
      light: true,
      builder: (sheet) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListTile(
            leading: const Icon(Icons.photo_library_outlined),
            title: const Text('从相册选择'),
            onTap: () => Navigator.pop(sheet, true),
          ),
          ListTile(
            leading: const Icon(Icons.person_outline_rounded),
            title: const Text('使用默认头像'),
            onTap: () => Navigator.pop(sheet, false),
          ),
          const SizedBox(height: 12),
          StudioAction('取消', () => Navigator.pop(sheet), secondary: true),
        ],
      ),
    );
    if (!mounted || camera == null) return;
    if (!camera) {
      setState(() => _avatar = null);
      return;
    }
    setState(() {
      _picking = true;
      _error = null;
    });
    try {
      final bytes = await ref.read(accountAvatarPickerProvider)();
      if (mounted && bytes != null) setState(() => _avatar = bytes);
    } on Object catch (e) {
      if (mounted) {
        setState(
          () => _error = e is FormatException ? e.message : '无法读取图片，请重新选择',
        );
      }
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _save() async {
    if (_saving || _picking) return;
    final nickname = _nickname.text.trim();
    final error = DeviceProfile.validate(nickname);
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    setState(() => _saving = true);
    try {
      await ref
          .read(deviceProfileStoreProvider)
          .save(DeviceProfile(nickname: nickname, avatar: _avatar));
      if (!mounted) return;
      ref.invalidate(deviceProfileProvider);
      Navigator.pop(context);
    } on Object {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = '保存失败，请检查本机可用空间后重试';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(deviceProfileProvider);
    final value = profile.asData?.value;
    if (value != null && !_initialized) {
      _initialized = true;
      _nickname.text = value.nickname;
      _avatar = value.avatar;
    }
    return PopScope(
      canPop: !_saving,
      child: PracticePage(
        scene: PracticeScene.profile,
        dark: false,
        footer: StudioAction(
          _saving ? '正在保存…' : '保存修改',
          _saving || _picking || !_initialized ? null : _save,
          key: const Key('device_profile_save'),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const PracticeHeading('编辑资料'),
            const SizedBox(height: 30),
            if (!_initialized)
              StudioCard(
                light: true,
                child: profile.hasError
                    ? TextButton(
                        onPressed: () => ref.invalidate(deviceProfileProvider),
                        child: const Text('读取本机资料失败，点击重试'),
                      )
                    : const LinearProgressIndicator(),
              )
            else ...[
              Center(
                child: Semantics(
                  button: true,
                  label: '更换头像',
                  child: GestureDetector(
                    onTap: _choose,
                    child: Container(
                      padding: const EdgeInsets.all(4),
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        color: Color(0x66ffffff),
                      ),
                      child: AccountAvatar(preview: _avatar, radius: 52),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Center(
                child: PracticePill(
                  _picking ? '正在读取…' : '更换头像',
                  _picking ? null : _choose,
                  color: Studio.panel,
                  icon: Icons.camera_alt_outlined,
                ),
              ),
              const SizedBox(height: 28),
              StudioCard(
                light: true,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const StudioTitle('昵称', light: true),
                    const SizedBox(height: 10),
                    StudioField(
                      controller: _nickname,
                      fieldKey: const Key('device_nickname'),
                      hint: '你希望被怎样称呼？',
                      maxLength: 24,
                      light: true,
                      error: _error,
                      onChanged: (_) {
                        if (_error != null) setState(() => _error = null);
                      },
                    ),
                    Text(
                      '本机资料仅保存在这台设备。登录后将显示账号资料。',
                      style: practiceText(13, color: Studio.muted, height: 1.5),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
