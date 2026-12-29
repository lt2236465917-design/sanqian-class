import 'dart:convert';
import 'package:flutter/material.dart';
import '../../Components/ScheduleDesign.dart';
import '../../Models/CourseModel.dart';
import '../../Models/PersonalSchedule.dart';
import '../../Components/ScheduleDraftGuard.dart';
import '../../Utils/SavedCourseFacts.dart';
import '../../Models/ScreenshotSchedule.dart';
import 'AddCoursePresenter.dart';
import 'Widgets/CourseExtraFields.dart';
import 'Widgets/WeekNodeDialog.dart';
import 'Widgets/WeekTimeNodeDialog.dart';
import '../../Utils/ClassTimeUtil.dart';
import '../../Utils/CourseWeeks.dart';
import '../../Resources/Config.dart';
import '../../Resources/Constant.dart';

typedef SessionEditResult = ({DateTime original, DateTime? destination});

// Moving one meeting must never replace the series' weekday or week list.
class _EditDates {
  int weekday;
  Set<int> weeks;
  bool changed = false;

  _EditDates(this.weekday, this.weeks);
}

class EditCourseView extends StatefulWidget {
  final Course course;
  final CourseOccurrence? occurrence;
  const EditCourseView({super.key, required this.course, this.occurrence});
  @override
  State<EditCourseView> createState() => _EditCourseViewState();
}

class _EditCourseViewState extends State<EditCourseView> {
  late final TextEditingController _name, _teacher, _place, _note;
  late final TextEditingController _link, _examTime, _examRoom;
  List<TextEditingController> get _fields => [
    _name,
    _teacher,
    _place,
    _note,
    _link,
    _examTime,
    _examRoom,
  ];
  late final _EditDates _seriesDates;
  _EditDates? _sessionDates;
  late final int _lastWeek, _meetingCount;
  bool _single = false;
  _EditDates get _dates => _single ? _sessionDates! : _seriesDates;
  Set<int> get _weeks => _dates.weeks;
  int get _weekday => _dates.weekday;
  late int _start, _end;
  PersonalSchedule? _schedule;
  List<Map>? get _periods => _schedule?.periods;
  String? _startClock, _endClock;
  late final SavedCourseFacts _facts;
  bool _textEdited = false;
  bool _saving = false, _timeEdited = false;
  bool get _scheduleEdited => _timeEdited || _dates.changed;
  String? _error;
  SessionChange? get _change =>
      _single ? (source: widget.course, week: widget.occurrence!.week) : null;

  String _date(DateTime date) => '${date.year}年${date.month}月${date.day}日';

  @override
  void initState() {
    super.initState();
    final c = widget.course;
    _facts = SavedCourseFacts.fromCourse(c);
    _name = TextEditingController(text: c.name ?? '');
    _teacher = TextEditingController(text: _facts.teacher ?? '');
    _place = TextEditingController(text: _facts.classroom ?? '');
    _note = TextEditingController(text: c.info ?? '');
    _link = TextEditingController(text: c.link);
    _examTime = TextEditingController(text: c.testTime);
    _examRoom = TextEditingController(text: c.testLocation);
    final weeks = CourseWeeks.forCourse(c);
    _meetingCount = weeks.length;
    _lastWeek = weeks.isEmpty ? Config.DEFAULT_WEEK_NUM : weeks.last;
    _seriesDates = _EditDates((c.weekTime ?? 0).clamp(0, 7), weeks.toSet());
    final meeting = widget.occurrence;
    if (meeting != null &&
        c.id != null &&
        weeks.length > 1 &&
        weeks.contains(meeting.week)) {
      _sessionDates = _EditDates(_seriesDates.weekday, {meeting.week});
      _single = true;
    }
    _start = c.startTime ?? 0;
    _end = _start + (c.timeCount ?? 0);
    for (final field in _fields) {
      field.addListener(_checkFields);
    }
    _load();
  }

  void _checkFields() {
    final changed =
        _name.text != (widget.course.name ?? '') ||
        _teacher.text != (_facts.teacher ?? '') ||
        _place.text != (_facts.classroom ?? '') ||
        _note.text != (widget.course.info ?? '') ||
        _link.text != (widget.course.link ?? '') ||
        _examTime.text != (widget.course.testTime ?? '') ||
        _examRoom.text != (widget.course.testLocation ?? '');
    if (_textEdited != changed) setState(() => _textEdited = changed);
  }

  Future<void> _load() async {
    try {
      final schedule = await loadPersonalSchedule(
        tableId: widget.course.tableId,
      );
      if (!mounted) return;
      setState(() {
        final periods = schedule.periods;
        // Older minute selections could span several appended slots. Restore
        // their exact clocks only if the whole stored interval is valid.
        if (_schedule == null &&
            ClassTimeUtil.clockRange(periods, _start, _end - _start) != null &&
            periods
                .sublist(_start - 1, _end)
                .any((p) => p['manual_clock'] == true)) {
          _startClock = periods[_start - 1]['start'];
          _endClock = periods[_end - 1]['end'];
        }
        _schedule = schedule;
        _error = null;
      });
    } catch (_) {
      if (mounted) setState(() => _error = '暂时无法读取作息，可重试后编辑。');
    }
  }

  @override
  void dispose() {
    for (final c in _fields) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickClock() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final result = await showDialog<Map>(
      context: context,
      builder: (_) => WeekTimeNodeDialog(
        periods: _periods!,
        node: {
          'weekTime': _weekday - 1,
          'startTime': _start - 1,
          'endTime': _end - 1,
          'startClock': _startClock,
          'endClock': _endClock,
        },
      ),
    );
    if (!mounted || result == null) return;
    setState(() {
      _dates.weekday = result['weekTime'] + 1;
      _startClock = result['startClock'];
      _endClock = result['endClock'];
      _start = result['startTime'] + 1;
      _end = result['endTime'] + 1;
      _timeEdited = true;
      _error = null;
    });
  }

  void _selectWeeks(String mode) {
    setState(() {
      _dates.weeks = {
        for (var i = 1; i <= _lastWeek; i++)
          if (mode == '每周' ||
              (mode == '单周' && i.isOdd) ||
              (mode == '双周' && i.isEven))
            i,
      };
      _dates.changed = true;
    });
  }

  Future<void> _moveDate() async {
    final schedule = _schedule!;
    FocusManager.instance.primaryFocus?.unfocus();
    final initial = schedule.dateFor(_weeks.single, _weekday);
    final last = widget.course.importType == Constant.ADD_BY_IMPORT
        ? schedule.lastWeek
        : Config.MAX_WEEKS;
    final date = await showDatePicker(
      context: context,
      initialDate: initial,
      currentDate: ClassTimeUtil.schoolNow(),
      firstDate: schedule.firstMonday,
      lastDate: schedule.dateFor(last, DateTime.sunday),
      helpText: '选择这一次的上课日期',
    );
    if (date == null || !mounted || PersonalSchedule.sameDay(initial, date)) {
      return;
    }
    setState(() {
      _dates.weeks = {schedule.weekAt(date)};
      _dates.weekday = date.weekday;
      _dates.changed = true;
      _error = null;
    });
  }

  bool get _validTime {
    if (_startClock != null || _endClock != null) {
      return ClassTimeUtil.hasClockTimes([
        {'start': _startClock, 'end': _endClock},
      ]);
    }
    if (_start == 0 && _end == 0) return true;
    final periods = _periods!;
    if (_start < 1 || _end < _start || _end > periods.length) return false;
    if (_start == _end) return true;
    final range = periods.sublist(_start - 1, _end);
    if (range.any((p) => p['manual_clock'] == true)) return false;
    // A set of named periods can be kept without guessing real clock times.
    if (range.every(
      (p) => '${p['start'] ?? ''}'.isEmpty && '${p['end'] ?? ''}'.isEmpty,
    )) {
      return true;
    }
    return ClassTimeUtil.clockRange(periods, _start, _end - _start) != null;
  }

  void _finish({bool removed = false}) {
    if (!_single) {
      Navigator.pop(context, true);
      return;
    }
    final SessionEditResult result = (
      original: widget.occurrence!.date,
      destination: removed ? null : _schedule!.dateFor(_weeks.single, _weekday),
    );
    Navigator.pop(context, result);
  }

  Future<void> _save() async {
    if (_saving || _schedule == null) return;
    if (_name.text.trim().isEmpty) {
      setState(() => _error = '请填写课程名称');
      return;
    }
    if (_scheduleEdited && _weekday > 0 && (_weeks.isEmpty || !_validTime)) {
      setState(() => _error = '请选择上课周次和有效的起止时段，或把安排设为待定。');
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _saving = true;
      _error = null;
    });
    // Work on a detached copy. Cancel or a failed write never changes the home page.
    final course = Course.fromMap(widget.course.toMap());
    if (_single) {
      // This is a separate local row, not a second owner of the imported
      // source identity. Carry over recovered fields, including explicit clears.
      course.id = null;
      course.classroom ??= _facts.classroom;
      course.teacher ??= _facts.teacher;
      course.classNumber ??= _facts.courseCode;
      course.data = _facts.section == null
          ? null
          : jsonEncode({'local_section': _facts.section});
    }
    course.name = _name.text.trim();
    if (_teacher.text.trim() != (_facts.teacher ?? '')) {
      course.teacher = _teacher.text.trim();
    }
    if (_place.text.trim() != (_facts.classroom ?? '')) {
      course.classroom = _place.text.trim();
    }
    if (_note.text.trim() != (widget.course.info ?? '')) {
      course.info = _note.text.trim();
    }
    if (_link.text != (course.link ?? '')) course.link = _link.text.trim();
    if (_examTime.text != (course.testTime ?? '')) {
      course.testTime = _examTime.text.trim();
    }
    if (_examRoom.text != (course.testLocation ?? '')) {
      course.testLocation = _examRoom.text.trim();
    }
    course.weeks = widget.course.weeks;
    if (_scheduleEdited || _single) {
      course.weekTime = _weekday;
      course.weeks = jsonEncode(_weeks.toList()..sort());
      course.startTime = _weekday == 0 ? 0 : _start;
      course.timeCount = _weekday == 0 ? 0 : _end - _start;
    }
    try {
      final saved = await AddCoursePresenter.saveCourse(
        context,
        _schedule!,
        course,
        startClock: _scheduleEdited && _weekday > 0 ? _startClock : null,
        endClock: _scheduleEdited && _weekday > 0 ? _endClock : null,
        checkConflicts: _scheduleEdited,
        replace: _change,
      );
      if (!mounted) return;
      if (saved) {
        _finish();
      } else {
        setState(() => _saving = false);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = e is StateError && e.message == 'course_changed'
              ? '原安排已变化，请返回课表重新打开课程。'
              : '保存未完成，原课程仍保留。请重试。';
        });
      }
    }
  }

  Future<void> _delete() async {
    if (_saving || widget.course.id == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text(_single ? '取消这一次上课？' : '删除这条课程安排？'),
        content: Text(
          _single
              ? '只取消${_date(widget.occurrence!.date)}的“${widget.course.name}”，其他周次照常上课。'
              : '将删除“${widget.course.name ?? '未命名课程'}”的这条安排，同名课程的其他安排不受影响。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(_single ? '返回' : '取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(_single ? '确认取消' : '删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted || _saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final change = _change;
      if (change != null) {
        await CourseProvider().skipSession(change);
      } else {
        final deleted = await CourseProvider().delete(widget.course.id!);
        if (deleted != 1) throw StateError('course_missing');
      }
      if (mounted) _finish(removed: true);
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = '删除未完成，请重试。';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => ScheduleDraftGuard(
    changed:
        _textEdited ||
        _timeEdited ||
        _seriesDates.changed ||
        (_sessionDates?.changed ?? false),
    saving: _saving,
    child: Scaffold(
      appBar: AppBar(title: const Text('编辑课程')),
      body: SafeArea(
        child: ScheduleForm(
          action: _saving
              ? '正在保存…'
              : _single
              ? '保存本次调整'
              : '保存课程',
          onSubmit:
              _saving ||
                  _schedule == null ||
                  widget.course.id == null ||
                  (_single && !_textEdited && !_scheduleEdited)
              ? null
              : _save,
          error: _error,
          children: [
            if (_sessionDates != null) ...[
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                children: [
                  Text('修改范围', style: Theme.of(context).textTheme.titleMedium),
                  SegmentedButton<bool>(
                    showSelectedIcon: false,
                    segments: [
                      const ButtonSegment(value: true, label: Text('仅本次')),
                      ButtonSegment(
                        value: false,
                        label: Text('全部 $_meetingCount 次'),
                      ),
                    ],
                    selected: {_single},
                    onSelectionChanged: _saving
                        ? null
                        : (selection) {
                            FocusManager.instance.primaryFocus?.unfocus();
                            setState(() {
                              _single = selection.single;
                              if (_schedule != null) _error = null;
                            });
                          },
                  ),
                ],
              ),
              const SizedBox(height: 8),
            ],
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Text(
                _single
                    ? '仅调整${_date(widget.occurrence!.date)}这一次，其他周次不变。'
                    : '修改仅应用到这条安排的所选周次，其他同名课程不受影响。',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
            TextField(
              controller: _name,
              enabled: !_saving,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(
                labelText: '课程名称',
                prefixIcon: Icon(Icons.menu_book_outlined),
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _place,
              enabled: !_saving,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(
                labelText: '地点 · 可留空',
                prefixIcon: Icon(Icons.place_outlined),
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _teacher,
              enabled: !_saving,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(
                labelText: '教师 · 可留空',
                prefixIcon: Icon(Icons.person_outline_rounded),
              ),
            ),
            const ScheduleSection('上课安排', subtitle: '未确认的时间可以保持待定。'),
            if (_single)
              ScheduleActionTile(
                icon: Icons.event_outlined,
                title: '上课日期',
                subtitle: _schedule == null
                    ? _date(widget.occurrence!.date)
                    : '${_date(_schedule!.dateFor(_weeks.single, _weekday))} · ${Constant.WEEK_WITH_BIAS[_weekday]} · 第 ${_weeks.single} 周',
                onTap: _saving || _schedule == null ? null : _moveDate,
              )
            else
              DropdownButtonFormField<int>(
                key: ValueKey(_weekday),
                initialValue: _weekday,
                isExpanded: true,
                decoration: const InputDecoration(labelText: '星期'),
                items: [
                  for (var i = 0; i <= 7; i++)
                    DropdownMenuItem(
                      value: i,
                      child: Text(i == 0 ? '安排待定' : '星期${'一二三四五六日'[i - 1]}'),
                    ),
                ],
                onChanged: _saving
                    ? null
                    : (v) => setState(() {
                        _dates.weekday = v!;
                        _dates.changed = true;
                      }),
              ),
            if (_periods == null) ...[
              const SizedBox(height: 12),
              TextButton(onPressed: _load, child: const Text('重新读取作息')),
            ] else if (_weekday > 0) ...[
              const SizedBox(height: 14),
              if (_startClock != null)
                TextButton(
                  onPressed: _saving
                      ? null
                      : () => setState(() {
                          _startClock = _endClock = null;
                          _start = _end = 0;
                          _timeEdited = true;
                        }),
                  child: const Text('改用课表时段'),
                )
              else
                for (final isStart in [true, false])
                  Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: DropdownButtonFormField<int>(
                      isExpanded: true,
                      itemHeight: null,
                      initialValue:
                          (isStart ? _start : _end) >= 1 &&
                              (isStart ? _start : _end) <= _periods!.length
                          ? (isStart ? _start : _end)
                          : 0,
                      decoration: InputDecoration(
                        labelText: isStart ? '开始时段' : '结束时段',
                      ),
                      items: [
                        const DropdownMenuItem(value: 0, child: Text('时间待定')),
                        for (var i = 1; i <= _periods!.length; i++)
                          if (_periods![i - 1]['manual_clock'] != true ||
                              i == _start ||
                              i == _end)
                            DropdownMenuItem(
                              value: i,
                              child: Text(
                                ClassTimeUtil.clockRange(_periods!, i, 0) ??
                                    ClassTimeUtil.rangeLabel(_periods!, i, 0) ??
                                    '第 $i 节',
                              ),
                            ),
                      ],
                      onChanged: _saving
                          ? null
                          : (v) => setState(() {
                              if (isStart) {
                                _start = v!;
                              } else {
                                _end = v!;
                              }
                              _timeEdited = true;
                            }),
                    ),
                  ),
              OutlinedButton.icon(
                icon: const Icon(Icons.schedule_rounded),
                onPressed: _saving ? null : _pickClock,
                label: Text(
                  _startClock == null
                      ? '按分钟设置时间'
                      : '$_startClock–$_endClock · 调整',
                ),
              ),
              if (!_single) ...[
                const SizedBox(height: 12),
                ScheduleSection(
                  '上课周次',
                  subtitle: ScreenshotSchedule.formatWeeks(
                    _weeks.toList()..sort(),
                  ),
                ),
                Text(
                  '快速选择第 1–$_lastWeek 周',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                Wrap(
                  spacing: 6,
                  children: [
                    for (final mode in ['每周', '单周', '双周', '清空'])
                      TextButton(
                        onPressed: _saving ? null : () => _selectWeeks(mode),
                        child: Text(mode),
                      ),
                  ],
                ),
                ScheduleWeekChips(
                  count: _lastWeek > Config.MAX_WEEKS
                      ? _lastWeek
                      : Config.MAX_WEEKS,
                  selected: _weeks,
                  onChanged: _saving
                      ? null
                      : (next) => setState(() {
                          _dates.weeks = next;
                          _dates.changed = true;
                        }),
                ),
              ],
            ],
            const ScheduleSection('备注'),
            TextField(
              controller: _note,
              enabled: !_saving,
              minLines: 3,
              maxLines: 6,
              decoration: const InputDecoration(labelText: '备注 · 可留空'),
            ),
            const SizedBox(height: 12),
            CourseExtraFields(
              link: _link,
              examTime: _examTime,
              examRoom: _examRoom,
              enabled: !_saving,
            ),
            const SizedBox(height: 24),
            TextButton.icon(
              onPressed: _saving || widget.course.id == null ? null : _delete,
              style: TextButton.styleFrom(
                foregroundColor: Theme.of(context).colorScheme.error,
              ),
              icon: const Icon(Icons.delete_outline),
              label: Text(_single ? '取消本次上课' : '删除课程'),
            ),
          ],
        ),
      ),
    ),
  );
}
