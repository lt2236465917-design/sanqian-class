import '../../Components/ScheduleFeedbackNotice.dart';
import '../../Components/ScheduleDesign.dart';
import 'package:flutter/material.dart';

import '../../Models/PersonalSchedule.dart';
import '../../Models/CourseTableModel.dart';
import '../../Utils/QrScheduleImporter.dart';
import '../../Utils/ScheduleCalendarExporter.dart';
import '../../Utils/States/MainState.dart';
import 'QRShareView.dart';
import 'QRScanView.dart';

class ShareView extends StatefulWidget {
  final bool startWithImport;
  const ShareView({super.key, this.startWithImport = false});
  @override
  State<ShareView> createState() => _ShareViewState();
}

class _ShareViewState extends State<ShareView> {
  @override
  void initState() {
    super.initState();
    if (widget.startWithImport) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _run(_importFromQr);
      });
    }
  }

  bool _busy = false;
  String? _error;
  bool _permissionDenied = false;
  Future<void> Function()? _activeOperation, _failedOperation;

  void _showError(String message, {bool permissionDenied = false}) {
    if (!mounted) return;
    setState(() {
      _error = message;
      _permissionDenied = permissionDenied;
      _failedOperation = _activeOperation;
    });
  }

  Future<void> _openSettings() async {
    try {
      final opened = await ScheduleCalendarExporter.settingsChannel
          .invokeMethod<bool>('openAppSettings');
      if (opened == false && mounted) {
        setState(() => _error = '暂时无法打开系统设置，请手动前往设置中允许日历访问。');
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = '暂时无法打开系统设置，请手动前往设置中允许日历访问。');
      }
    }
  }

  Widget _feedbackFor(Future<void> Function() operation) {
    if (_error == null || _failedOperation != operation) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: ScheduleInlineFeedback(
        message: _error!,
        actionLabel: _permissionDenied ? '去设置' : '重试',
        onAction: _busy
            ? null
            : _permissionDenied
            ? _openSettings
            : () => _run(operation),
      ),
    );
  }

  void _message(String text) {
    if (mounted) {
      ScheduleFeedbackNotice.show(context, text);
    }
  }

  Future<void> _run(Future<void> Function() operation) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
      _activeOperation = operation;
    });
    try {
      await operation();
    } catch (_) {
      _showError('操作未完成，请重试。原有课表已保留。');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope<Object?>(
    canPop: !_busy,
    child: Scaffold(
      appBar: AppBar(
        title: scheduleTaskTitle('课表导入与导出', busy: _busy, pending: '正在处理课表…'),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            const ScheduleIntro(
              icon: Icons.ios_share_rounded,
              eyebrow: '与其他设备连接',
              title: '把课表带过去',
              description: '使用二维码分享课程，或把已确认的安排导出到系统日历。',
            ),
            const SizedBox(height: 20),
            ScheduleActionTile(
              icon: Icons.qr_code_rounded,
              title: '导出当前课表',
              subtitle: '生成二维码，或复制完整分享串',
              onTap: _busy ? null : () => _run(_exportClassTable),
            ),
            _feedbackFor(_exportClassTable),
            ScheduleActionTile(
              icon: Icons.qr_code_scanner_rounded,
              title: '导入课表',
              subtitle: '扫码、选择二维码图片或粘贴分享串',
              onTap: _busy ? null : () => _run(_importFromQr),
            ),
            _feedbackFor(_importFromQr),
            ScheduleActionTile(
              icon: Icons.event_available_outlined,
              title: '导出到系统日历',
              subtitle: '按课表日期导出。再次导出会更新课程，并移除已经不在课表里的日程',
              onTap: _busy ? null : () => _run(_exportToSystemCalendar),
            ),
            _feedbackFor(_exportToSystemCalendar),
            ScheduleActionTile(
              icon: Icons.event_busy_outlined,
              title: '撤销系统日历中的课程',
              subtitle: '删除本应用导出的课程日程，不影响你自己添加的日程',
              onTap: _busy ? null : () => _run(_revokeCalendarExport),
            ),
            _feedbackFor(_revokeCalendarExport),
          ],
        ),
      ),
    ),
  );

  Future<void> _exportClassTable() async {
    final schedule = await loadPersonalSchedule();
    if (!mounted) return;
    if (schedule.courses.isEmpty) {
      _showError('当前课表还没有课程，请先导入或添加课程。');
      return;
    }
    await Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => QRShareView(schedule: schedule)));
  }

  Future<void> _importFromQr() async {
    final model = MainStateModel.of(context);
    final payload = await Navigator.of(context).push<Map<String, dynamic>>(
      MaterialPageRoute(builder: (_) => const QRScanView()),
    );
    if (!mounted) return;
    if (payload == null) {
      if (widget.startWithImport) Navigator.pop(context);
      return;
    }
    final QrScheduleImporter preview;
    try {
      preview = QrScheduleImporter.preview(payload);
    } on FormatException {
      _showError('分享的课程、周次或作息不完整。请让对方重新导出课表。');
      return;
    }
    final names = preview.courseNames.toList();
    final tables = await CourseTableProvider().getAllCourseTable();
    if (!mounted) return;
    final existing = {for (final table in tables) '${table['name']}'.trim()};
    var name = preview.name;
    for (var copy = 2; existing.contains(name); copy++) {
      name = '${preview.name}（$copy）';
    }
    final form = GlobalKey<FormState>();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: const Text('导入这份课表？'),
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Form(
              key: form,
              child: TextFormField(
                initialValue: name,
                textInputAction: TextInputAction.done,
                autovalidateMode: AutovalidateMode.onUserInteraction,
                decoration: InputDecoration(
                  labelText: '保存为',
                  helperText: existing.contains(preview.name)
                      ? '已有同名课表，已为新课表加上序号。'
                      : null,
                  helperMaxLines: 2,
                ),
                validator: (value) {
                  if (value == null || value.trim().isEmpty) return '请填写课表名称';
                  if (existing.contains(value.trim())) return '已有同名课表，请换个名称';
                  return null;
                },
                onSaved: (value) => name = value!.trim(),
              ),
            ),
            const SizedBox(height: 14),
            Text('${names.length} 门课 · ${preview.count} 条课程安排'),
            Text(
              preview.firstMonday == null
                  ? '未指定第一周，导入后可在管理学期课表中校准。'
                  : '第一周从 ${preview.firstMonday} 开始',
            ),
            const Divider(height: 28),
            for (final name in names.take(5))
              Padding(
                padding: const EdgeInsets.only(bottom: 5),
                child: Text(name, maxLines: 2, overflow: TextOverflow.ellipsis),
              ),
            if (names.length > 5) Text('另有 ${names.length - 5} 门课'),
            const SizedBox(height: 12),
            const Text('将新增并切换到这份课表，原有课表会保留。'),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () {
              if (form.currentState?.validate() != true) return;
              form.currentState!.save();
              Navigator.pop(context, true);
            },
            child: const Text('导入'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (confirmed != true) {
      if (widget.startWithImport) Navigator.pop(context);
      return;
    }
    final id = await preview.save(asName: name);
    try {
      await model.changeclassTable(id);
    } catch (_) {
      // Do not offer to re-import an already committed table.
      _message('课表已保存。请在“管理学期课表”中切换到$name。');
      return;
    }
    if (!mounted) return;
    if (widget.startWithImport) {
      Navigator.pop(context, true);
    } else {
      _message('已导入并切换到 $name，返回首页即可查看。');
    }
  }

  Future<bool> _confirmDuplicateRemoval(int count) async {
    if (!mounted) return false;
    final remove = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('发现重复的课程日程'),
        scrollable: true,
        content: Text(
          '同一日历里还有 $count 条副本，课程标记、时间、地点和备注均与已导出的日程相同。已排除带独立提醒或参会人的副本。是否移除这 $count 条？',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('保留副本'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: Text('移除 $count 条副本'),
          ),
        ],
      ),
    );
    return remove == true;
  }

  ScheduleCalendarExporter get _exporter => ScheduleCalendarExporter(
    confirmDuplicateRemoval: _confirmDuplicateRemoval,
  );

  Future<void> _revokeCalendarExport() async {
    final schedule = await loadPersonalSchedule();
    if (!mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('撤销系统日历中的课程'),
        scrollable: true,
        content: Text('仅移除从“${schedule.name}”导出的课程日程。上课提醒和你自己添加的日程会保留。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('撤销'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      final count = await _exporter.revoke(schedule);
      _message(count == 0 ? '当前课表没有可撤销的导出日程。' : '已从系统日历移除 $count 次课程。');
    } on CalendarExportException catch (error) {
      _showError(error.message, permissionDenied: error.permissionDenied);
    }
  }

  Future<void> _exportToSystemCalendar() async {
    final schedule = await loadPersonalSchedule();
    final entries = ScheduleCalendarExporter.exportable(schedule);
    if (!mounted) return;
    if (entries.isEmpty) {
      _showError('没有可导出的课程，请先填写上课日期和起止时间。');
      return;
    }
    final skipped =
        schedule.pending.length + schedule.occurrences.length - entries.length;
    final hasNotes = entries.any(
      (item) => (item.course.info ?? '').trim().isNotEmpty,
    );
    var includeNotes = false;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('导出到系统日历'),
        scrollable: true,
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '将“${schedule.name}”的 ${entries.length} 次课程写入独立日历，包含时间、教师和地点。'
              '${skipped > 0 ? '\n$skipped 条时间待定的安排会跳过。' : ''}'
              '\n再次导出会更新已有日程，移除课表中已取消的课程。',
            ),
            if (hasNotes)
              StatefulBuilder(
                builder: (context, refresh) => SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('附带课程备注'),
                  subtitle: const Text('日历可能同步到其他设备。关闭时，导出的课程不保留备注。'),
                  value: includeNotes,
                  onChanged: (value) => refresh(() => includeNotes = value),
                ),
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('确认导出'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      final count = await _exporter.export(
        schedule,
        includeNotes: includeNotes,
      );
      _message('系统日历中已同步 $count 次课程。');
    } on CalendarExportException catch (error) {
      _showError(
        '${error.savedCount > 0 ? '已写入 ${error.savedCount} 次课程。\n' : ''}${error.message}',
        permissionDenied: error.permissionDenied,
      );
    }
  }
}
