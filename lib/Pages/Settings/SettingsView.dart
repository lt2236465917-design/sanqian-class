import 'dart:async';

import 'package:flutter/material.dart';
import '../../Components/ScheduleDesign.dart';
import '../../core/widget_data/utils/widget_refresh_helper.dart';

import '../../Utils/States/MainState.dart';
import '../../Utils/ScheduleFeedback.dart';
import '../About/AboutView.dart';
import '../AddCourse/AddCourseView.dart';
import '../Import/SchoolAccountView.dart';
import '../Import/PhotoScheduleImportView.dart';
import 'DeepSeekSettingsView.dart';
import 'ReminderSettingsView.dart';
import '../ManageTable/ManageTableView.dart';
import '../Share/ShareView.dart';
import 'AppearanceSettingsView.dart';
import 'WidgetSettingsView.dart';

class SettingsView extends StatelessWidget {
  const SettingsView({super.key});

  @override
  Widget build(BuildContext context) {
    Future<void> open(Widget page, {String? successMessage}) async {
      final saved = await Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (_) => page));
      if (saved == true && page is AddView) {
        unawaited(WidgetRefreshHelper.refreshAfterCourseAdded());
      }
      if (saved == true && successMessage != null && context.mounted) {
        ScheduleFeedback.success(context, successMessage);
      }
    }

    Widget tile(
      IconData icon,
      String title,
      String subtitle,
      VoidCallback action,
    ) => ScheduleActionTile(
      icon: icon,
      title: title,
      subtitle: subtitle,
      onTap: action,
    );
    final model = MainStateModel.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('设置')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
          children: [
            const ScheduleSection('我的课表'),
            Card(
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  tile(
                    Icons.calendar_month_outlined,
                    '管理学期课表',
                    '切换课表、校准开学周或创建新学期',
                    () => open(
                      const ManageTableView(),
                      successMessage: '已切换课表，返回首页即可查看。',
                    ),
                  ),
                  const Divider(height: 1, indent: 18, endIndent: 18),
                  tile(
                    Icons.add_rounded,
                    '手动添加课程',
                    '补充课程、教师和上课安排',
                    () => open(
                      const AddView(),
                      successMessage: '课程已保存到当前课表，返回首页即可查看。',
                    ),
                  ),
                  const Divider(height: 1, indent: 18, endIndent: 18),
                  tile(
                    Icons.document_scanner_outlined,
                    '课程截图导入课表',
                    '从一张或多张截图识别，先核对再保存',
                    () => open(
                      const PhotoScheduleImportView(),
                      successMessage: '课表已保存，返回首页即可查看。',
                    ),
                  ),
                  const Divider(height: 1, indent: 18, endIndent: 18),
                  tile(
                    Icons.school_outlined,
                    '学校账号导入课表',
                    '登录账号后AI识别课表录入',
                    () => open(
                      const SchoolAccountView(),
                      successMessage: '课表已保存，返回首页即可查看。',
                    ),
                  ),
                  const Divider(height: 1, indent: 18, endIndent: 18),
                  tile(
                    Icons.ios_share_rounded,
                    '课表导入与导出',
                    '二维码分享、导入及系统日历',
                    () => open(const ShareView()),
                  ),
                ],
              ),
            ),
            const ScheduleSection('使用偏好'),
            Card(
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  tile(
                    Icons.key_outlined,
                    'AI 设置',
                    '管理本机的 DeepSeek API Key',
                    () => open(const DeepSeekSettingsView()),
                  ),
                  const Divider(height: 1, indent: 18, endIndent: 18),
                  tile(
                    Icons.notifications_outlined,
                    '上课提醒',
                    '提前 15 分钟、3 小时或 24 小时',
                    () => open(const ReminderSettingsView()),
                  ),
                  ...[
                    const Divider(height: 1, indent: 18, endIndent: 18),
                    tile(
                      Icons.widgets_outlined,
                      '桌面小组件',
                      '查看支持的尺寸、添加方式与同步状态',
                      () => open(const WidgetSettingsView()),
                    ),
                  ],
                  const Divider(height: 1, indent: 18, endIndent: 18),
                  tile(
                    Icons.brightness_6_outlined,
                    '显示外观',
                    '${AppearanceSettingsView.modes[model.themeModeIndex ?? 0]} · 卡片背景 · 开屏动画与声音',
                    () => open(const AppearanceSettingsView()),
                  ),
                  const Divider(height: 1, indent: 18, endIndent: 18),
                  tile(
                    Icons.auto_stories_outlined,
                    '关于三千上课',
                    '备案号、开源来源与许可证',
                    () => open(const AboutView()),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
