import 'package:flutter/material.dart';

import '../../Components/ScheduleDesign.dart';
import '../../Components/ScheduleFeedbackNotice.dart';
import '../../Utils/States/MainState.dart';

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
              eyebrow: '外观与启动',
              title: '让课表适应周围光线',
              description: '课表可以跟随系统，也可以固定为浅色或深色。开屏动画和声音由你选择。',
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
