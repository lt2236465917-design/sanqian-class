import 'package:flutter/material.dart';

import '../../Components/ScheduleDesign.dart';
import '../../Components/ScheduleDraftGuard.dart';
import '../../Components/ScheduleFeedbackNotice.dart';
import '../../Models/PersonalSchedule.dart';
import '../../Models/ScreenshotSchedule.dart';
import '../../Resources/Config.dart';
import '../../Resources/Constant.dart';
import '../../Utils/ClassTimeUtil.dart';
import '../../Utils/CourseWeekSelection.dart';
import '../../Utils/ScheduleFeedback.dart';
import '../../generated/l10n.dart';
import 'AddCoursePresenter.dart';
import 'Widgets/CourseExtraFields.dart';
import 'Widgets/WeekNodeDialog.dart';
import 'Widgets/WeekTimeNodeDialog.dart';

class AddView extends StatefulWidget {
  /// A date provided by the monthly calendar starts as a single session.
  final DateTime? date;
  const AddView({super.key, this.date});

  @override
  State<AddView> createState() => _AddViewState();
}

class _AddViewState extends State<AddView> {
  final _name = TextEditingController();
  final _teacher = TextEditingController();
  final _room = TextEditingController();
  final _note = TextEditingController();
  final _link = TextEditingController();
  final _examTime = TextEditingController();
  final _examRoom = TextEditingController();
  final _nameFocus = FocusNode();
  bool _missingName = false, _saving = false, _changed = false;
  bool _showWeeks = false;
  String? _error;
  PersonalSchedule? _schedule;
  late Map _node;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final schedule = await loadPersonalSchedule();
      if (!mounted) return;
      if (schedule.tableId <= 0) throw StateError('missing_table');
      final day = widget.date ?? ClassTimeUtil.schoolNow();
      final week = schedule.weekAt(day);
      final once = widget.date != null && week >= 1 && week <= Config.MAX_WEEKS;
      setState(() {
        _node = {
          'weekTime': day.weekday - 1,
          'startTime': 0,
          'endTime': 0,
          'startWeek': once ? week - 1 : 0,
          'endWeek': once ? week - 1 : Config.MAX_WEEKS - 1,
          'weekType': Constant.FULL_WEEKS,
        };
        _schedule = schedule;
        _error = null;
      });
    } catch (_) {
      if (mounted) setState(() => _error = '暂时无法读取当前课表，请重新读取。');
    }
  }

  @override
  void dispose() {
    for (final field in [
      _name,
      _teacher,
      _room,
      _note,
      _link,
      _examTime,
      _examRoom,
    ]) {
      field.dispose();
    }
    _nameFocus.dispose();
    super.dispose();
  }

  String _periodSummary() {
    final periods = _schedule!.periods;
    final clock = _node['startClock'] == null
        ? ClassTimeUtil.clockRange(
            periods,
            _node['startTime'] + 1,
            _node['endTime'] - _node['startTime'],
          )
        : "${_node['startClock']}–${_node['endClock']}";
    final label = clock ?? ClassTimeUtil.rangeLabel(periods, 1, 0) ?? '选择具体时间';
    return '${Constant.WEEK_WITHOUT_BIAS[_node['weekTime']]}  $label';
  }

  Future<void> _pick(bool weeks) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final node = await showDialog<Map>(
      context: context,
      builder: (_) => weeks
          ? WeekNodeDialog(node: _node)
          : WeekTimeNodeDialog(node: _node, periods: _schedule!.periods),
    );
    if (node == null || !mounted) return;
    setState(() {
      _node = node;
      if (weeks) _showWeeks = false;
      _changed = true;
      _error = null;
    });
  }

  void _adjustWeeks(Set<int> weeks) {
    final ordered = weeks.toList()..sort();
    setState(() {
      _node = <String, dynamic>{
        ...Map<String, dynamic>.from(_node),
        'weekType': Constant.DEFINED_WEEKS,
        'definedWeeks': ordered,
        'startWeek': ordered.isEmpty ? 0 : ordered.first - 1,
        'endWeek': ordered.isEmpty ? Config.MAX_WEEKS - 1 : ordered.last - 1,
      };
      _changed = true;
      _error = null;
    });
  }

  String _weekSummary() {
    if (_node['weekType'] != Constant.DEFINED_WEEKS) {
      return CourseWeekSelection.summary(_node);
    }
    final selected = CourseWeekSelection.weeks(_node);
    if (selected.isEmpty) return '请至少选择一个上课周';
    return ScreenshotSchedule.formatWeeks(selected);
  }

  Future<void> _save() async {
    if (_saving) return;
    if (_name.text.trim().isEmpty) {
      setState(() => _missingName = true);
      _nameFocus.requestFocus();
      return;
    }
    if (CourseWeekSelection.weeks(_node).isEmpty ||
        (_schedule!.periods.isEmpty && _node['startClock'] == null)) {
      setState(() => _error = '请先选择上课周次和上课时间。');
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final saved = await AddCoursePresenter().addCourse(
        context,
        _schedule!,
        _name.text.trim(),
        _teacher.text.trim(),
        _note.text.trim(),
        {..._node, 'classroom': _room.text},
        link: _link.text.trim(),
        testTime: _examTime.text.trim(),
        testLocation: _examRoom.text.trim(),
      );
      if (mounted && saved) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = ScheduleFeedback.message(
            error,
            fallback: '课程未保存，填写的内容已保留，请重试。',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _field(
    TextEditingController controller,
    String label,
    IconData icon, {
    bool notes = false,
  }) {
    final isName = controller == _name;
    return TextField(
      controller: controller,
      enabled: !_saving,
      focusNode: isName ? _nameFocus : null,
      textInputAction: notes ? TextInputAction.newline : TextInputAction.next,
      keyboardType: notes ? TextInputType.multiline : TextInputType.text,
      minLines: notes ? 2 : 1,
      maxLines: notes ? 5 : 1,
      onChanged: (text) {
        if (!_changed || (isName && _missingName)) {
          setState(() {
            _changed = true;
            if (isName && text.trim().isNotEmpty) _missingName = false;
          });
        }
      },
      decoration: InputDecoration(
        prefixIcon: Icon(icon),
        labelText: isName ? label : '$label · 可留空',
        errorText: isName && _missingName
            ? S.of(context).class_name_empty
            : null,
      ),
    );
  }

  Widget _picker(
    String label,
    String value,
    IconData icon, {
    bool weeks = false,
  }) => Semantics(
    button: true,
    child: InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: _saving ? null : () => _pick(weeks),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          enabled: !_saving,
          prefixIcon: Icon(icon),
          suffixIcon: const Icon(Icons.expand_more_rounded),
        ),
        child: Text(value, style: Theme.of(context).textTheme.bodyLarge),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final strings = S.of(context);
    final schedule = _schedule;
    return ScheduleDraftGuard(
      changed: _changed,
      saving: _saving,
      child: Scaffold(
        appBar: AppBar(title: const Text('手动添加课程')),
        body: SafeArea(
          child: schedule == null
              ? Center(
                  child: _error == null
                      ? const CircularProgressIndicator.adaptive()
                      : Padding(
                          padding: const EdgeInsets.all(20),
                          child: ScheduleInlineFeedback(
                            message: _error!,
                            actionLabel: '重新读取',
                            onAction: _load,
                          ),
                        ),
                )
              : ScheduleForm(
                  action: _saving
                      ? '正在保存…'
                      : _error != null
                      ? '重试保存'
                      : strings.add_class,
                  onSubmit: _saving ? null : _save,
                  error: _error,
                  children: [
                    const ScheduleIntro(
                      icon: Icons.add_rounded,
                      eyebrow: '手动添加课程',
                      title: '课程信息',
                      description: '补充课程名称与教师，再选择上课安排。',
                    ),
                    const SizedBox(height: scheduleTitleContentGap),
                    _field(_name, strings.class_name, Icons.menu_book_outlined),
                    const SizedBox(height: 16),
                    _picker(
                      '上课时间',
                      _periodSummary(),
                      Icons.access_time_rounded,
                    ),
                    const SizedBox(height: 16),
                    _picker(
                      '上课周',
                      _weekSummary(),
                      Icons.calendar_month_outlined,
                      weeks: true,
                    ),
                    Row(
                      children: [
                        Expanded(child: _datePreview(schedule)),
                        TextButton(
                          onPressed: _saving
                              ? null
                              : () {
                                  FocusManager.instance.primaryFocus?.unfocus();
                                  setState(() => _showWeeks = !_showWeeks);
                                },
                          child: Text(_showWeeks ? '收起周次' : '逐周调整'),
                        ),
                      ],
                    ),
                    if (_showWeeks) ...[
                      Wrap(
                        spacing: 8,
                        children: [
                          TextButton(
                            onPressed: _saving ? null : () => _adjustWeeks({}),
                            child: const Text('清空周次'),
                          ),
                          TextButton(
                            onPressed: _saving
                                ? null
                                : () => _adjustWeeks({
                                    for (var i = 1; i <= Config.MAX_WEEKS; i++)
                                      i,
                                  }),
                            child: const Text('全选'),
                          ),
                        ],
                      ),
                      ScheduleWeekChips(
                        selected: CourseWeekSelection.weeks(_node).toSet(),
                        onChanged: _saving ? null : _adjustWeeks,
                      ),
                    ],
                    const SizedBox(height: 16),
                    _field(_room, strings.class_room, Icons.place_outlined),
                    const SizedBox(height: 16),
                    _field(
                      _teacher,
                      strings.class_teacher,
                      Icons.person_outline_rounded,
                    ),
                    const SizedBox(height: 16),
                    _field(
                      _note,
                      strings.class_info,
                      Icons.notes_rounded,
                      notes: true,
                    ),
                    const SizedBox(height: 12),
                    CourseExtraFields(
                      link: _link,
                      examTime: _examTime,
                      examRoom: _examRoom,
                      enabled: !_saving,
                      onChanged: () {
                        if (!_changed) setState(() => _changed = true);
                      },
                    ),
                  ],
                ),
        ),
      ),
    );
  }

  Widget _datePreview(PersonalSchedule schedule) {
    final weeks = CourseWeekSelection.weeks(_node);
    if (weeks.isEmpty) return const SizedBox.shrink();
    String date(int week) {
      final day = schedule.dateFor(week, _node['weekTime'] + 1);
      return '${day.year}/${day.month}/${day.day}';
    }

    final range = weeks.length == 1
        ? '仅 ${date(weeks.single)} 上课'
        : '${date(weeks.first)} 至 ${date(weeks.last)}，共 ${weeks.length} 次';
    return Text(
      '${schedule.name} · $range',
      style: Theme.of(context).textTheme.bodySmall,
    );
  }
}
