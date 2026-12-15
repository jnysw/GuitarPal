import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/practice_design/studio.dart';
import '../player/widgets/precise_playback_speed_control.dart';
import 'app_settings_providers.dart';
import 'domain/app_settings.dart';

class AppSettingsScreen extends ConsumerStatefulWidget {
  const AppSettingsScreen({super.key});
  @override
  ConsumerState<AppSettingsScreen> createState() => _AppSettingsState();
}

class _AppSettingsState extends ConsumerState<AppSettingsScreen> {
  AppSettings? _draft;
  bool _busy = false;
  String? _notice;

  Future<void> _save() async {
    if (_busy) return;
    final settings = _draft;
    if (settings != null) {
      setState(() {
        _busy = true;
        _notice = null;
      });
      try {
        await ref.read(appSettingsControllerProvider).saveSettings(settings);
      } on Object {
        if (!mounted) return;
        setState(() {
          _busy = false;
          _notice = '保存失败，偏好已保留，请重试';
        });
        return;
      }
      if (!mounted) return;
      setState(() {
        _busy = false;
        _draft = null;
      });
    }
    if (Navigator.of(context).canPop()) {
      Navigator.pop(context);
    } else {
      setState(() => _notice = '应用设置已保存');
    }
  }

  @override
  Widget build(BuildContext context) {
    final result = ref.watch(appSettingsProvider);
    final value = _draft ?? result.asData?.value ?? AppSettings.defaults;
    return PopScope(
      canPop: !_busy,
      child: PracticePage(
        scene: PracticeScene.profile,
        dark: false,
        footer: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_notice != null && (_draft == null || _notice != '应用设置已保存'))
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    _notice!,
                    style: practiceText(14, color: Studio.muted),
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            StudioAction(
              _busy ? '保存中…' : '保存设置',
              _busy || !result.hasValue ? null : _save,
              key: const Key('settings_save'),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const PracticeHeading('应用设置'),
            const SizedBox(height: 22),
            if (result.hasError)
              StudioAction('重新读取设置', () => ref.invalidate(appSettingsProvider))
            else ...[
              StudioCard(
                light: true,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const StudioTitle(
                      '主题模式',
                      light: true,
                      subtitle: '用于通用页面。练习和舞台保留专属配色。',
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        for (final (i, item)
                            in AppThemePreference.values.indexed) ...[
                          if (i > 0) const SizedBox(width: 8),
                          Expanded(
                            child: PracticePill(
                              ['跟随系统', '浅色', '深色'][i],
                              _busy
                                  ? null
                                  : () => setState(
                                      () => _draft = value.copyWith(
                                        themePreference: item,
                                      ),
                                    ),
                              color: value.themePreference == item
                                  ? PracticeColors.violet
                                  : PracticeColors.mist,
                              foreground: value.themePreference == item
                                  ? Colors.white
                                  : PracticeColors.ink,
                              padding: 7,
                              height: 44,
                              border: Colors.transparent,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              StudioCard(
                light: true,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const StudioTitle(
                      '默认练习倍速',
                      light: true,
                      subtitle: '打开整曲时使用。已保存片段优先使用自己的倍速。',
                    ),
                    const SizedBox(height: 10),
                    PrecisePlaybackSpeedControl(
                      key: const Key('settings_default_speed'),
                      enabled: !_busy,
                      label: '点数字精确输入',
                      value: value.defaultPlaybackSpeed,
                      onChanged: (speed) => setState(
                        () => _draft = value.copyWith(
                          defaultPlaybackSpeed: speed,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              StudioAction(
                '恢复默认设置',
                _busy
                    ? null
                    : () => setState(() => _draft = AppSettings.defaults),
                secondary: true,
                icon: Icons.restore_rounded,
                key: const Key('settings_restore_defaults'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
