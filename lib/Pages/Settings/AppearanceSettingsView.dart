import 'package:flutter/material.dart';

import '../../Components/ScheduleDesign.dart';
import '../../Components/ScheduleFeedbackNotice.dart';
import '../../Models/CourseModel.dart';
import '../../Models/PersonalSchedule.dart';
import '../../Resources/CourseCardBackground.dart';
import '../../Resources/DesignTokens.dart';
import '../../Utils/States/MainState.dart';
import '../Personal/Widgets/CourseCardSurface.dart';
import '../Personal/Widgets/ScheduleCourseCard.dart';

class AppearanceSettingsView extends StatelessWidget {
  const AppearanceSettingsView({super.key});
  static const modes = ['跟随系统', '浅色', '深色'];

  @override
  Widget build(BuildContext context) {
    final model = MainStateModel.of(context);
    final selected = model.themeModeIndex ?? 0;
    Future<void> setLaunch({bool? animation, bool? sound}) async {
      final saved = await model.changeLaunchSetting(
        animation: animation,
        sound: sound,
      );
      if (!saved && context.mounted) {
        ScheduleFeedbackNotice.show(context, '未能保存启动偏好，请重试。');
      }
    }

    return Scaffold(
      appBar: AppBar(title: const Text('显示外观')),
      body: SafeArea(
        child: ListView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.all(20),
          children: [
            const ScheduleIntro(
              icon: Icons.brightness_6_outlined,
              title: '主题与启动设置',
              description: '选择外观模式、日课表卡片背景和开屏动画与声音。',
            ),
            const ScheduleSection('外观模式'),
            for (var i = 0; i < modes.length; i++)
              ListTile(
                leading: Icon(
                  [
                    Icons.brightness_auto_outlined,
                    Icons.light_mode_outlined,
                    Icons.dark_mode_outlined,
                  ][i],
                ),
                contentPadding: const EdgeInsets.all(8),
                title: Text(modes[i]),
                trailing: selected == i
                    ? const Icon(Icons.check_rounded)
                    : null,
                selected: selected == i,
                onTap: model.savingMode
                    ? null
                    : () async {
                        final saved = await model.changeThemeMode(i);
                        if (!saved && context.mounted) {
                          ScheduleFeedbackNotice.show(context, '未能保存显示外观，请重试。');
                        }
                      },
              ),
            const ScheduleSection('日课表卡片背景'),
            const _CardBackgroundPicker(),
            const ScheduleSection('启动时'),
            SwitchListTile(
              contentPadding: const EdgeInsets.all(8),
              title: const Text('播放开屏动画'),
              subtitle: Text(
                MediaQuery.disableAnimationsOf(context)
                    ? '系统已开启减少动态效果，启动时会跳过动画。'
                    : '关闭后直接进入课表。从桌面小组件打开时始终跳过。',
              ),
              value: model.launchAnimation,
              onChanged: model.savingLaunch
                  ? null
                  : (value) => setLaunch(animation: value),
            ),
            if (model.launchAnimation)
              SwitchListTile(
                contentPadding: const EdgeInsets.all(8),
                title: const Text('播放动画声音'),
                subtitle: const Text('默认开启。在教室或自习室可关闭声音。'),
                value: model.launchSound,
                onChanged: model.savingLaunch
                    ? null
                    : (value) => setLaunch(sound: value),
              ),
          ],
        ),
      ),
    );
  }
}

class _CardBackgroundPicker extends StatelessWidget {
  const _CardBackgroundPicker();

  // An in-memory example keeps the preview available even on an empty timetable.
  static final _sample = CourseOccurrence(
    Course(0, '艺术概论', '[1]', 3, 1, 0, 0, classroom: '逸夫楼 108', teacher: '许老师'),
    DateTime(2026, 12, 30),
    1,
    '08:00–09:50',
    '08:00–09:50',
    null,
    null,
  );

  @override
  Widget build(BuildContext context) {
    final model = MainStateModel.of(context);
    final colors = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ExcludeSemantics(
          child: ScheduleCourseCard(
            item: _sample,
            now: DateTime(2026, 12, 29),
            featured: true,
            background: model.cardBackground,
            dateLabel: '明天 周三',
            onTap: null,
          ),
        ),
        const SizedBox(height: DesignTokens.spaceMd),
        LayoutBuilder(
          builder: (context, bounds) {
            const gap = DesignTokens.spaceSm;
            const styles = CourseCardBackground.values;
            final font = MediaQuery.textScalerOf(
              context,
            ).scale(DesignTokens.fontMeta);
            final fit = ((bounds.maxWidth + gap) / (font * 4 + 4 + gap))
                .floor();
            final columns = fit >= styles.length
                ? styles.length
                : fit.clamp(1, 3);
            final width = (bounds.maxWidth + gap) / columns - gap;
            return Wrap(
              spacing: gap,
              runSpacing: DesignTokens.spaceMd,
              children: [
                for (final style in styles)
                  SizedBox(
                    width: width,
                    child: _swatch(context, model, colors, style),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _swatch(
    BuildContext context,
    MainStateModel model,
    ColorScheme colors,
    CourseCardBackground style,
  ) {
    final selected = model.cardBackground == style;
    final radius = BorderRadius.circular(10);
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        borderRadius: radius,
        onTap: model.savingBackground
            ? null
            : () async {
                final saved = await model.changeCardBackground(style);
                if (!saved && context.mounted) {
                  ScheduleFeedbackNotice.show(context, '未能保存卡片背景，请重试。');
                }
              },
        child: Column(
          children: [
            Container(
              height: 40,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: radius,
              ),
              foregroundDecoration: BoxDecoration(
                borderRadius: radius,
                border: Border.all(
                  color: selected
                      ? colors.primary
                      : colors.outlineVariant.withValues(alpha: .55),
                  width: selected ? 2 : 1,
                ),
              ),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  TickerMode(enabled: false, child: CourseCardSurface(style)),
                  if (selected)
                    Center(
                      child: CircleAvatar(
                        radius: 10,
                        backgroundColor: colors.primary,
                        child: Icon(
                          Icons.check_rounded,
                          size: 15,
                          color: colors.onPrimary,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: DesignTokens.spaceXs),
            Text(
              style.label,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: DesignTokens.fontMeta,
                color: selected ? colors.primary : colors.onSurfaceVariant,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
