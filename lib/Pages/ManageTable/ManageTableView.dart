import '../../Components/ScheduleFeedbackNotice.dart';
import '../../Components/ScheduleDesign.dart';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../Models/CourseTableModel.dart';
import '../../Models/PersonalSchedule.dart';
import '../../Utils/ClassTimeUtil.dart';
import '../../Utils/ScheduleCalendarExporter.dart';
import '../../Utils/States/MainState.dart';
import '../../core/widget_data/utils/widget_refresh_helper.dart';
import 'Widgets/AddDialog.dart';

class ManageTableView extends StatefulWidget {
  const ManageTableView({super.key});
  @override
  State<ManageTableView> createState() => _ManageTableViewState();
}

class _ManageTableViewState extends State<ManageTableView> {
  final _provider = CourseTableProvider();
  late Future<List<Map<String, dynamic>>> _tables = _loadTables();
  Map<int, String> _tableNames = {};
  int? _selectedId, _selectingId;
  bool _busy = false;
  Future<PersonalSchedule>? _activeSchedule;
  String? _operationError;
  VoidCallback? _retry;
  bool get _locked => _busy || _selectingId != null;

  Future<List<Map<String, dynamic>>> _loadTables() async {
    final tables = await _provider.tableSummaries();
    _tableNames = {
      for (final table in tables)
        table['id'] as int: (table['name'] as String).trim(),
    };
    _selectedId =
        (await SharedPreferences.getInstance()).getInt('tableId') ?? 0;
    final id = _selectedId;
    if (id != null && tables.any((table) => table['id'] == id)) {
      _activeSchedule = loadPersonalSchedule(tableId: id);
    }
    return tables;
  }

  Future<bool> _rename(int id, String name) async {
    if (_locked) return false;
    setState(() {
      _busy = true;
      _operationError = null;
    });
    try {
      await _provider.rename(id, name);
      if (mounted) {
        // Block body: an arrow would return the Future and trip setState's debug assert.
        setState(() {
          _tables = _loadTables();
        });
        ScheduleFeedbackNotice.show(context, '课表名称已保存');
      }
      return true;
    } catch (_) {
      _error(() => _rename(id, name));
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _error(VoidCallback retry) {
    if (mounted) {
      setState(() {
        _operationError = '操作未完成，请重试。';
        _retry = retry;
      });
    }
  }

  Future<void> _select(int id) async {
    if (_locked || id == _selectedId) return;
    setState(() {
      _selectingId = id;
      _operationError = null;
    });
    try {
      await MainStateModel.of(context).changeclassTable(id);
      if (!mounted) return;
      setState(() {
        _selectedId = id;
        _activeSchedule = loadPersonalSchedule(tableId: id);
      });
    } catch (_) {
      _error(() => _select(id));
    } finally {
      if (mounted) setState(() => _selectingId = null);
    }
  }

  Future<void> _add() async {
    if (_locked) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _busy = true;
      _operationError = null;
    });
    int? createdId;
    try {
      final current = await loadPersonalSchedule();
      if (!mounted) return;
      final periods = CourseTable.portablePeriods(
        current.periods.where((slot) => slot['manual_clock'] != true).toList(),
      );
      final today = ClassTimeUtil.schoolNow();
      final thisMonday = DateTime(
        today.year,
        today.month,
        today.day - today.weekday + 1,
      );
      final first = current.firstMonday;
      final draft = await showDialog<NewTableDraft>(
        context: context,
        builder: (_) => AddDialog(
          monday:
              current.weekAt(today) > current.lastWeek ||
                  first.weekday != DateTime.monday
              ? thisMonday
              : first,
          hasPeriods: periods.isNotEmpty,
          existingNames: _tableNames.values.toSet(),
        ),
      );
      if (draft == null || !mounted) return;
      final table = await _provider.insert(
        CourseTable(
          draft.name,
          data: jsonEncode({
            'semester_start_monday': draft.monday
                .toIso8601String()
                .split('T')
                .first,
            if (draft.reusePeriods) 'class_time_list': periods,
          }),
        ),
      );
      createdId = table.id!;
      if (!mounted) return;
      await MainStateModel.of(context).changeclassTable(createdId);
      if (mounted) {
        setState(() {
          _selectedId = createdId;
          _tables = _loadTables();
        });
        ScheduleFeedbackNotice.show(context, '新课表已创建并切换');
      }
    } catch (_) {
      final id = createdId;
      if (id == null) {
        _error(_add);
      } else if (mounted) {
        // Retrying a selection failure must never insert a second table.
        setState(() {
          _tables = _loadTables();
          _operationError = '新课表已创建，切换未完成。';
          _retry = () => _select(id);
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _calibrate(PersonalSchedule schedule) async {
    if (_locked) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final old = schedule.firstMonday;
    final selected = await pickSemesterMonday(context, old);
    if (!mounted ||
        selected == null ||
        PersonalSchedule.sameDay(old, selected)) {
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        scrollable: true,
        title: const Text('调整学期起始日？'),
        content: Text(
          '“${schedule.name}”的第一周将从${semesterDate(selected)}开始。'
          '所有课程按原周次重新计算日期，其他课表不变。\n\n'
          '上课提醒会随之调整。如果手动导出过系统日历，请重新导出以更新日程。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('确认调整'),
          ),
        ],
      ),
    );
    if (confirmed != true ||
        !mounted ||
        _locked ||
        _selectedId != schedule.tableId) {
      return;
    }
    setState(() {
      _busy = true;
      _operationError = null;
    });
    try {
      await _provider.setSemesterStart(schedule.tableId, selected);
      if (mounted) {
        setState(() {
          _activeSchedule = loadPersonalSchedule(tableId: schedule.tableId);
        });
        ScheduleFeedbackNotice.show(context, '已更新第一周，课程日期已重新计算');
      }
      await WidgetRefreshHelper.refreshAfterCourseUpdated();
    } catch (_) {
      _error(() => _calibrate(schedule));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _semester() => FutureBuilder<PersonalSchedule>(
    key: ValueKey('start-$_selectedId'),
    future: _activeSchedule,
    builder: (context, state) {
      final schedule = state.data;
      if (state.hasError) {
        return TextButton(
          child: const Text('无法读取学期，点击重试'),
          onPressed: () => setState(() {
            _activeSchedule = loadPersonalSchedule(tableId: _selectedId);
          }),
        );
      }
      if (schedule == null || schedule.tableId != _selectedId) {
        return const SizedBox.shrink();
      }
      final week = schedule.weekAt(ClassTimeUtil.schoolNow());
      return Card(
        clipBehavior: Clip.antiAlias,
        child: ScheduleActionTile(
          icon: Icons.event_outlined,
          title: '第一周周一',
          subtitle:
              '${semesterDate(schedule.firstMonday)}\n${week < 1 ? '尚未开学' : '当前第 $week 周'} · 点击校准',
          onTap: _locked ? null : () => _calibrate(schedule),
        ),
      );
    },
  );

  Future<void> _delete(Map<String, dynamic> table) async {
    if (_locked || table['id'] == _selectedId) return;
    final prefs = await SharedPreferences.getInstance();
    if (!mounted || _locked || table['id'] == _selectedId) return;
    final exported = ScheduleCalendarExporter.hasExportRecord(
      prefs,
      table['id'] as int,
    );
    final message =
        '这份课表包含 ${table['arrangement_count']} 条课程安排，删除后无法恢复。当前使用的课表不受影响。';
    const exportWarning =
        '已导出的日程会留在系统日历中，删除课表后将无法从 App 撤销。'
        '如需一并移除，请先取消并切换到这份课表，在“设置 → 课表导入与导出”中选择“撤销系统日历中的课程”。';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('删除“${table['name']}”？'),
        scrollable: true,
        content: Text(exported ? '$message\n\n$exportWarning' : message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(exported ? '保留日程并删除课表' : '删除'),
          ),
        ],
      ),
    );
    if (confirmed != true ||
        !mounted ||
        _locked ||
        table['id'] == _selectedId) {
      return;
    }
    setState(() {
      _busy = true;
      _operationError = null;
    });
    try {
      await _provider.delete(table['id'] as int);
      if (mounted) {
        setState(() {
          _tables = _loadTables();
        });
      }
    } catch (_) {
      _error(() => _delete(table));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('管理学期课表'),
      actions: [
        IconButton(
          tooltip: '新增课表',
          icon: const Icon(Icons.add),
          onPressed: _locked ? null : _add,
        ),
      ],
    ),
    body: SafeArea(
      child: FutureBuilder<List<Map<String, dynamic>>>(
        future: _tables,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(
              child: TextButton(
                onPressed: () => setState(() {
                  _tables = _loadTables();
                }),
                child: const Text('读取失败，点击重试'),
              ),
            );
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          return ListView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.all(20),
            children: [
              SizedBox(
                height: 4,
                child: _locked ? const LinearProgressIndicator() : null,
              ),
              const ScheduleIntro(
                icon: Icons.calendar_month_outlined,
                eyebrow: '学期与课程',
                title: '选择当前课表',
                description: '点名称即可切换或改名。右上角可新增课表，学期日期可单独调整。',
              ),
              const SizedBox(height: 24),
              if (_operationError != null) ...[
                ScheduleInlineFeedback(
                  message: _operationError!,
                  actionLabel: '重试',
                  onAction: _locked ? null : _retry,
                ),
                const SizedBox(height: 12),
              ],
              for (final table in snapshot.data!)
                Padding(
                  key: ValueKey(table['id']),
                  padding: const EdgeInsets.only(bottom: 16),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: _TableNameField(
                          key: ValueKey(table['id']),
                          name: table['name'] as String,
                          count: table['arrangement_count'] as int,
                          nameTaken: (name) => _tableNames.entries.any(
                            (entry) =>
                                entry.key != table['id'] && entry.value == name,
                          ),
                          enabled:
                              !_busy &&
                              (_selectingId == null ||
                                  _selectingId == table['id']),
                          current: _selectedId == table['id'],
                          onSelect: () => _select(table['id'] as int),
                          onSave: (name) => _rename(table['id'] as int, name),
                        ),
                      ),
                      const SizedBox(width: 8),
                      if (_selectedId == table['id'])
                        SizedBox(
                          width: 48,
                          height: 48,
                          child: Semantics(
                            label: '当前课表',
                            child: Icon(
                              Icons.check_circle_rounded,
                              color: Theme.of(context).colorScheme.primary,
                            ),
                          ),
                        )
                      else
                        IconButton(
                          tooltip: '删除${table['name']}',
                          icon: const Icon(Icons.delete_outline),
                          onPressed: _locked ? null : () => _delete(table),
                        ),
                    ],
                  ),
                ),
              if (_activeSchedule != null) ...[
                const ScheduleSection('当前学期'),
                _semester(),
              ],
            ],
          );
        },
      ),
    ),
  );
}

class _TableNameField extends StatefulWidget {
  final String name;
  final int count;
  final bool Function(String) nameTaken;
  final bool enabled, current;
  final Future<bool> Function(String) onSave;
  final VoidCallback onSelect;
  const _TableNameField({
    super.key,
    required this.name,
    required this.count,
    required this.nameTaken,
    required this.enabled,
    required this.current,
    required this.onSave,
    required this.onSelect,
  });

  @override
  State<_TableNameField> createState() => _TableNameFieldState();
}

class _TableNameFieldState extends State<_TableNameField> {
  late final _controller = TextEditingController(text: widget.name);
  String? _error;
  bool get _changed => _controller.text.trim() != widget.name;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!widget.enabled || !_changed) return;
    final name = _controller.text.trim();
    if (name.isEmpty) {
      setState(() => _error = '课表名称不能为空');
      return;
    }
    if (widget.nameTaken(name)) {
      setState(() => _error = '已有同名课表，请换个名称');
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    if (await widget.onSave(name) && mounted) {
      setState(() => _controller.text = name);
    }
  }

  @override
  Widget build(BuildContext context) => TextField(
    controller: _controller,
    enabled: widget.enabled,
    textInputAction: TextInputAction.done,
    onTap: widget.onSelect,
    onSubmitted: (_) => _save(),
    onChanged: (_) => setState(() => _error = null),
    decoration: InputDecoration(
      labelText: widget.current ? '课表名称 · 当前课表' : '课表名称',
      helperText: widget.count == 0 ? '暂无课程' : '${widget.count} 条课程安排',
      errorMaxLines: 2,
      errorText: _error,
      suffixIcon: _changed
          ? TextButton(
              onPressed: widget.enabled ? _save : null,
              child: const Text('保存'),
            )
          : null,
    ),
  );
}
