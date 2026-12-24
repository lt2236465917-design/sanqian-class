import 'dart:async';
import 'dart:convert';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../Components/ScheduleDesign.dart';
import '../../Components/ScheduleFeedbackNotice.dart';
import '../../Models/CourseModel.dart';
import '../../Models/PersonalSchedule.dart';
import '../../Models/ScreenshotSchedule.dart';
import '../../Models/WidgetLaunchTarget.dart';
import '../../Utils/ClassTimeUtil.dart';
import '../../Utils/CourseWeeks.dart';
import '../../Utils/SavedCourseFacts.dart';
import '../../Utils/ScheduleDerivedDataService.dart';
import '../../Utils/ScheduleImportService.dart';
import '../Settings/SettingsView.dart';
import '../Import/SchoolAccountView.dart';
import '../Import/PhotoScheduleImportView.dart';
import '../AddCourse/EditCourseView.dart';
import 'Widgets/FloatingScheduleNavigation.dart';
import 'Widgets/ScheduleCourseCard.dart';
import 'CourseSearchView.dart';
import '../AddCourse/AddCourseView.dart';
import '../ManageTable/ManageTableView.dart';
import '../Share/ShareView.dart';
import '../../Resources/Config.dart';
import '../../Utils/ScheduleFeedback.dart';
import 'Widgets/WeekScheduleDetailPage.dart';

enum _ScheduleTab { today, week, month }

class PersonalHomeView extends StatefulWidget {
  final Future<PersonalSchedule> Function()? loader;
  final DateTime Function()? clock;
  final ValueNotifier<WidgetLaunchTarget?>? widgetTarget;
  const PersonalHomeView({
    super.key,
    this.loader,
    this.clock,
    this.widgetTarget,
  });

  @override
  State<PersonalHomeView> createState() => _PersonalHomeViewState();
}

class _PersonalHomeViewState extends State<PersonalHomeView>
    with WidgetsBindingObserver {
  PersonalSchedule? _schedule;
  Object? _error;
  late DateTime _now;
  late DateTime _weekDay;
  late DateTime _monthDay;
  _ScheduleTab _tab = _ScheduleTab.today;
  Timer? _timer;
  final _scrolls = List.generate(3, (_) => ScrollController());
  int _request = 0;
  double _horizontalTravel = 0;
  final _visited = {_ScheduleTab.today};

  DateTime get _clock => (widget.clock ?? ClassTimeUtil.schoolNow)();
  ColorScheme get _colors => Theme.of(context).colorScheme;
  static const _weekdays = ['一', '二', '三', '四', '五', '六', '日'];
  String _date(DateTime date) => '${date.month}月${date.day}日';
  String _shortDate(DateTime date) => '${date.month}/${date.day}';

  @override
  void initState() {
    super.initState();
    _now = _clock;
    _weekDay = _monthDay = PersonalSchedule.day(_now);
    WidgetsBinding.instance.addObserver(this);
    widget.widgetTarget?.addListener(_targetChanged);
    _load();
    _scheduleTick();
  }

  void _scheduleTick() {
    _timer?.cancel();
    final now = _clock;
    // Anchor the status changes to the clock, not to the second of launch.
    final elapsed = Duration(
      seconds: now.second,
      milliseconds: now.millisecond,
      microseconds: now.microsecond,
    );
    _timer = Timer(const Duration(minutes: 1) - elapsed, () {
      if (!mounted) return;
      _tick();
      _scheduleTick();
    });
  }

  void _targetChanged() {
    // A widget can reopen the app from a nested page where the user just
    // switched tables or saved a course. Wait for the active database snapshot.
    if (mounted && widget.widgetTarget?.value != null) unawaited(_load());
  }

  void _consumeWidgetTarget() {
    final target = widget.widgetTarget?.value;
    if (target == null || !mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || widget.widgetTarget?.value != target) return;
      final schedule = _schedule;
      if (schedule == null || _error != null) return;
      widget.widgetTarget?.value = null;
      final date = target.date ?? PersonalSchedule.day(_clock);
      setState(() {
        _tab = PersonalSchedule.sameDay(date, _clock)
            ? _ScheduleTab.today
            : _ScheduleTab.month;
        _visited.add(_tab);
        _monthDay = date;
        _toTop(_tab);
      });
      if (target.occurrence == null) return;
      final matches = schedule
          .onDay(date)
          .where(
            (item) =>
                '${schedule.tableId}.${item.course.id}.${item.week}' ==
                    target.occurrence &&
                item.course.id == target.courseId,
          );
      if (matches.isEmpty || target.tableId != schedule.tableId) {
        ScheduleFeedbackNotice.show(context, '这条课程安排已变化，请查看当前课表。');
        return;
      }
      _details(matches.first.course, schedule, occurrence: matches.first);
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _toTop(_ScheduleTab tab, {bool animate = false}) {
    final controller = _scrolls[tab.index];
    if (!controller.hasClients || controller.offset <= 0) return;
    if (animate && !MediaQuery.disableAnimationsOf(context)) {
      controller.animateTo(
        0,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
    } else {
      controller.jumpTo(0);
    }
  }

  void _selectTab(int index) {
    final next = _ScheduleTab.values[index];
    if (next == _tab) {
      _toTop(next, animate: true);
      return;
    }
    setState(() {
      _visited.add(next);
      _tab = next;
    });
  }

  void _tick() {
    final now = _clock;
    if (!mounted) return;
    setState(() {
      if (!PersonalSchedule.sameDay(now, _now)) {
        final schedule = _schedule;
        if (schedule != null &&
            schedule.weekAt(_weekDay) == schedule.weekAt(_now)) {
          _weekDay = PersonalSchedule.day(now);
        }
        if (PersonalSchedule.sameDay(_monthDay, _now)) {
          _monthDay = PersonalSchedule.day(now);
        }
      }
      _now = now;
    });
  }

  Future<void> _load({bool forceSync = false}) async {
    final request = ++_request;
    try {
      final data = await (widget.loader ?? loadPersonalSchedule)();
      if (!mounted || request != _request) return;
      setState(() {
        if (_schedule != null && _schedule!.tableId != data.tableId) {
          _weekDay = _monthDay = PersonalSchedule.day(_clock);
          for (final tab in _ScheduleTab.values) {
            _toTop(tab);
          }
        }
        _schedule = data;
        _now = _clock;
        _error = null;
      });
      _consumeWidgetTarget();
      // Widget and reminder failures stay on their settings pages.
      if (widget.loader == null) {
        unawaited(
          ScheduleDerivedDataService.syncInBackground(data, force: forceSync),
        );
      }
    } catch (error) {
      if (mounted && request == _request) setState(() => _error = error);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _tick();
      _scheduleTick();
      _load();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      _timer?.cancel();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.widgetTarget?.removeListener(_targetChanged);
    _timer?.cancel();
    for (final scroll in _scrolls) {
      scroll.dispose();
    }
    super.dispose();
  }

  Future<void> _open(Widget page, {String? success}) async {
    final saved = await Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => page));
    if (!mounted) return;
    if (saved != true &&
        saved is! SessionEditResult &&
        (page is AddView || page is EditCourseView)) {
      return;
    }
    await _load();
    if (!mounted || _error != null) return;
    if (saved is SessionEditResult &&
        page is EditCourseView &&
        page.course.tableId == _schedule?.tableId) {
      final date = saved.destination;
      if (date == null) {
        ScheduleFeedback.success(context, '已取消${_date(saved.original)}这次课');
      } else if (PersonalSchedule.sameDay(date, saved.original)) {
        ScheduleFeedback.success(context, '已更新${_date(date)}这次课');
      } else {
        setState(() {
          if (_tab == _ScheduleTab.month) _monthDay = date;
          if (_tab == _ScheduleTab.week) _weekDay = date;
        });
        if (_tab != _ScheduleTab.today) _toTop(_tab);
        ScheduleFeedback.success(
          context,
          '已调至${_date(date)} 周${_weekdays[date.weekday - 1]}',
        );
      }
    } else if (saved == true && success != null) {
      ScheduleFeedback.success(context, success);
    }
  }

  Future<void> _search(
    PersonalSchedule schedule, {
    bool pendingOnly = false,
  }) async {
    final selected = await Navigator.of(context).push<CourseSearchSelection>(
      MaterialPageRoute(
        builder: (_) => CourseSearchView(
          schedule: schedule,
          now: _clock,
          pendingOnly: pendingOnly,
        ),
      ),
    );
    if (selected == null || !mounted) return;
    final course = selected.course;
    final current = _schedule;
    if (current == null || current.tableId != schedule.tableId) return;
    final row = current.courses
        .where(
          (c) =>
              identical(c, course) || (course.id != null && c.id == course.id),
        )
        .firstOrNull;
    if (row == null) {
      ScheduleFeedbackNotice.show(context, '这条课程安排已变化，请重新搜索。');
      return;
    }
    final date = selected.date;
    final occurrence = date == null
        ? null
        : current.onDay(date).where((item) => item.course == row).firstOrNull;
    if (date != null && occurrence == null) {
      ScheduleFeedbackNotice.show(context, '这条课程安排已变化，请重新搜索。');
      return;
    }
    _details(row, current, occurrence: occurrence);
  }

  Future<void> _addCourse({DateTime? date}) =>
      _open(AddView(date: date), success: '课程已添加到当前课表');

  Future<void> _showActions(PersonalSchedule schedule) async {
    final canUseDate =
        _tab == _ScheduleTab.month &&
        schedule.weekAt(_monthDay) >= 1 &&
        schedule.weekAt(_monthDay) <= Config.MAX_WEEKS;
    final action = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (sheet) => SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                schedule.name,
                style: Theme.of(context).textTheme.titleMedium,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              ScheduleActionTile(
                icon: Icons.add_rounded,
                title: '手动添加课程',
                subtitle: canUseDate
                    ? '默认添加到${_date(_monthDay)}，可调整周次'
                    : '设置上课时间、周次和教室',
                onTap: () => Navigator.pop(sheet, 'new'),
              ),
              ScheduleActionTile(
                icon: Icons.file_download_outlined,
                title: '导入课表',
                subtitle: '课程截图、学校账号或同学分享的课表',
                onTap: () => Navigator.pop(sheet, 'import'),
              ),
              ScheduleActionTile(
                icon: Icons.calendar_month_outlined,
                title: '管理学期课表',
                subtitle: '切换课表或校准第一周',
                onTap: () => Navigator.pop(sheet, 'manage'),
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted) return;
    if (action == 'new') await _addCourse(date: canUseDate ? _monthDay : null);
    if (action == 'import') await _chooseImport();
    if (action == 'manage') await _open(const ManageTableView());
  }

  Future<void> _chooseImport() async {
    final page = await showModalBottomSheet<Widget>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        top: false,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text(
                  '选择导入方式',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
                ),
              ),
              ScheduleActionTile(
                icon: Icons.photo_library_outlined,
                title: '图片导入',
                subtitle: '选择课表截图，使用自己的 DeepSeek Key 识别',
                onTap: () => Navigator.pop(
                  sheetContext,
                  const PhotoScheduleImportView(),
                ),
              ),
              ScheduleActionTile(
                icon: Icons.qr_code_scanner_rounded,
                title: '同学分享的课表',
                subtitle: '扫码、选择二维码图片或粘贴分享串，无需联网',
                onTap: () => Navigator.pop(
                  sheetContext,
                  const ShareView(startWithImport: true),
                ),
              ),
              ScheduleActionTile(
                icon: Icons.school_outlined,
                title: '账号导入',
                subtitle: '登录中国艺术研究院，读取后核对课表',
                onTap: () =>
                    Navigator.pop(sheetContext, const SchoolAccountView()),
              ),
              const SizedBox(height: 16),
            ],
          ),
        ),
      ),
    );
    if (page != null && mounted) await _open(page, success: '课表已保存');
  }

  @override
  Widget build(BuildContext context) {
    final schedule = _schedule;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: Theme.of(context).brightness == Brightness.dark
          ? SystemUiOverlayStyle.light
          : SystemUiOverlayStyle.dark,
      child: Scaffold(
        extendBody: true,
        bottomNavigationBar: FloatingScheduleNavigation(
          selectedIndex: _tab.index,
          onSelected: _selectTab,
        ),
        body: SafeArea(
          bottom: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: Column(
                children: [
                  scheduleGridScaling(_header(schedule)),
                  Expanded(child: _body(schedule)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _header(PersonalSchedule? schedule) {
    final title = switch (_tab) {
      _ScheduleTab.today => '日课表',
      _ScheduleTab.week => '周课表',
      _ScheduleTab.month => '月课表',
    };
    final todayCount = schedule?.onDay(_now).length ?? 0;
    final dayTab = _tab == _ScheduleTab.today;
    final week = schedule?.weekAt(_now) ?? 0;
    final compact = MediaQuery.sizeOf(context).height < 480;
    final shortDay =
        MediaQuery.sizeOf(context).width < 360 &&
        MediaQuery.textScalerOf(context).scale(15) > 18;
    final weekday = '${shortDay ? '周' : '星期'}${_weekdays[_now.weekday - 1]}';
    return Padding(
      key: const ValueKey('schedule-header'),
      padding: EdgeInsets.fromLTRB(22, compact ? 0 : 10, 16, compact ? 0 : 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: compact ? 22 : 27,
                      fontWeight: FontWeight.w700,
                      color: _colors.onSurface,
                    ),
                  ),
                ),
              ),
              if (schedule != null && _error == null) ...[
                if (schedule.courses.isNotEmpty)
                  IconButton(
                    tooltip: '搜索课程',
                    onPressed: () => _search(schedule),
                    icon: const Icon(Icons.search_rounded),
                  ),
                IconButton(
                  tooltip: '添加与导入',
                  onPressed: () => _showActions(schedule),
                  icon: const Icon(Icons.add_rounded),
                ),
              ],
              IconButton(
                tooltip: '设置',
                onPressed: () => _open(const SettingsView()),
                icon: const Icon(Icons.settings_outlined),
              ),
            ],
          ),
          if (!compact)
            Padding(
              padding: const EdgeInsets.only(right: 6, top: 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      dayTab
                          ? '${_date(_now)} · $weekday'
                          : schedule?.name ?? '三千上课',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        height: 1.4,
                        color: _colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                  if (schedule != null && _error == null)
                    Visibility(
                      visible: dayTab,
                      maintainSize: true,
                      maintainAnimation: true,
                      maintainState: true,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: _colors.primaryContainer.withValues(
                            alpha: .76,
                          ),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (dayTab &&
                                week >= 1 &&
                                week <= schedule.lastWeek &&
                                MediaQuery.sizeOf(context).width >= 370 &&
                                MediaQuery.textScalerOf(context).scale(13) <=
                                    16) ...[
                              Text(
                                '第$week周',
                                style: TextStyle(
                                  fontSize: 13,
                                  color: _colors.primary,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                height: 12,
                                width: 1,
                                color: _colors.primary.withValues(alpha: .3),
                              ),
                              const SizedBox(width: 8),
                            ],
                            Text(
                              '$todayCount 节课',
                              style: TextStyle(
                                fontSize: 13,
                                color: _colors.primary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _body(PersonalSchedule? schedule) {
    if (_error != null) {
      return _page(_tab, [
        _empty('课表暂时未能读取', '再试一次，已保存的课程不会丢失。', Icons.refresh_rounded),
        TextButton(onPressed: () => _load(), child: const Text('重新读取')),
      ]);
    }
    if (schedule == null) {
      return const Center(child: CircularProgressIndicator());
    }
    if (schedule.courses.isEmpty) {
      return _page(_tab, [
        _startCard(schedule),
        const SizedBox(height: 20),
        FilledButton.icon(
          onPressed: _chooseImport,
          icon: const Icon(Icons.file_download_outlined),
          label: const Text('导入我的课表'),
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: _addCourse,
          icon: const Icon(Icons.add_rounded),
          label: const Text('手动添加课程'),
        ),
        const SizedBox(height: 8),
        TextButton(
          onPressed: () => _open(const ManageTableView()),
          child: const Text('管理学期课表'),
        ),
      ]);
    }
    return IndexedStack(
      index: _tab.index,
      children: [
        _page(_ScheduleTab.today, _todayContent(schedule)),
        if (_visited.contains(_ScheduleTab.week))
          _swipePage(
            _ScheduleTab.week,
            _weekOverviewContent(schedule),
            (delta) => _changeWeek(schedule, schedule.weekAt(_weekDay) + delta),
          )
        else
          const SizedBox.shrink(),
        if (_visited.contains(_ScheduleTab.month))
          _swipePage(_ScheduleTab.month, _monthContent(schedule), _changeMonth)
        else
          const SizedBox.shrink(),
      ],
    );
  }

  Widget _startCard(PersonalSchedule schedule) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 30),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(26),
      gradient: LinearGradient(
        colors: [_colors.primaryContainer, _colors.surface],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ),
    ),
    child: Column(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(22),
          child: Image.asset(
            'res/personal-icon.png',
            width: 80,
            height: 80,
            cacheWidth: 240,
            excludeFromSemantics: true,
          ),
        ),
        const SizedBox(height: 18),
        Text(
          '从这一学期开始',
          style: Theme.of(context).textTheme.titleLarge,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 8),
        Text(
          '“${schedule.name}”还没有课程。\n导入已有课表，或先添加一节课。',
          textAlign: TextAlign.center,
          style: TextStyle(color: _colors.onSurfaceVariant, height: 1.6),
        ),
      ],
    ),
  );

  Widget _swipePage(
    _ScheduleTab tab,
    List<Widget> children,
    ValueChanged<int> move,
  ) => GestureDetector(
    excludeFromSemantics: true,
    onHorizontalDragStart: (_) => _horizontalTravel = 0,
    onHorizontalDragUpdate: (event) => _horizontalTravel += event.delta.dx,
    onHorizontalDragEnd: (event) {
      final velocity = event.primaryVelocity ?? 0;
      if (_horizontalTravel.abs() < 58 && velocity.abs() < 420) return;
      final direction = velocity.abs() >= 420 ? velocity : _horizontalTravel;
      move(direction < 0 ? 1 : -1);
      _toTop(tab);
    },
    child: _page(tab, children),
  );

  Widget _page(_ScheduleTab tab, List<Widget> children) => Builder(
    builder: (pageContext) => RefreshIndicator(
      onRefresh: () => _load(forceSync: true),
      child: ListView(
        key: PageStorageKey('schedule-${tab.name}'),
        controller: _scrolls[tab.index],
        physics: const AlwaysScrollableScrollPhysics(),
        // Scaffold includes the floating bar in this padding when extendBody is on.
        padding: EdgeInsets.fromLTRB(
          22,
          scheduleTitleContentGap,
          22,
          24 + MediaQuery.paddingOf(pageContext).bottom,
        ),
        children: children,
      ),
    ),
  );

  List<Widget> _todayContent(PersonalSchedule schedule) {
    final courses = schedule.onDay(_now);
    final next = schedule.nextConfirmed(_now);
    final finished = courses
        .where((item) => item.end?.isAfter(_now) == false)
        .toList();
    final upcoming = courses
        .where((item) => item.end?.isAfter(_now) != false)
        .toList();
    final done = courses.isNotEmpty && upcoming.isEmpty;
    final later = next != null && !PersonalSchedule.sameDay(next.date, _now);
    final tomorrow = DateTime(_now.year, _now.month, _now.day + 1);
    return [
      if (courses.isEmpty || done)
        Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Row(
            children: [
              Icon(
                done
                    ? Icons.check_circle_outline_rounded
                    : Icons.local_florist_outlined,
                color: _colors.primary,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  done ? '今日课程已完成' : '今天没有课',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
            ],
          ),
        ),
      if (upcoming.isNotEmpty)
        ..._agenda(schedule, upcoming, highlightNext: true),
      if (later) ...[
        ScheduleCourseCard(
          key: const ValueKey('next-confirmed-course'),
          item: next,
          now: _now,
          featured: true,
          conflict: schedule.overlaps(next),
          dateLabel:
              "${PersonalSchedule.sameDay(next.date, tomorrow) ? '明天' : _date(next.date)} 周${_weekdays[next.date.weekday - 1]}",
          onTap: () => _details(next.course, schedule, occurrence: next),
        ),
        const SizedBox(height: 16),
      ] else if (upcoming.isEmpty) ...[
        Card(
          child: ScheduleActionTile(
            icon: Icons.calendar_month_outlined,
            title: schedule.pending.isNotEmpty ? '查看待安排课程' : '查看学期安排',
            subtitle: schedule.pending.isNotEmpty
                ? '还有课程需要补充周次或上课时间'
                : '暂时没有已确定时间的后续课程',
            onTap: schedule.pending.isNotEmpty
                ? () => _search(schedule, pendingOnly: true)
                : () => _selectTab(_ScheduleTab.month.index),
          ),
        ),
        const SizedBox(height: 16),
      ],
      if (finished.isNotEmpty) ...[
        if (!done || later) ...[
          _sectionHeading('今天已上完 · ${finished.length} 节'),
          const SizedBox(height: 10),
        ],
        ..._agenda(schedule, finished),
      ],
    ];
  }

  Widget _weekNavigation(PersonalSchedule schedule) {
    final week = schedule.weekAt(_weekDay);
    final monday = schedule.dateFor(week, 1);
    final sunday = schedule.dateFor(week, 7);
    return _rangeNavigation(
      title: week < 1 ? '开学前' : '第 $week 周',
      subtitle: '${_shortDate(monday)} — ${_shortDate(sunday)}',
      previousLabel: '上一周',
      nextLabel: '下一周',
      chooseLabel: '选择周次',
      choose: () => _pickWeek(schedule),
      previous: () => _changeWeek(schedule, week - 1),
      next: () => _changeWeek(schedule, week + 1),
    );
  }

  List<Widget> _weekOverviewContent(PersonalSchedule schedule) {
    final week = schedule.weekAt(_weekDay);
    return [
      _weekNavigation(schedule),
      const SizedBox(height: 16),
      _weekDistribution(schedule, week),
      const SizedBox(height: 18),
      ..._agenda(
        schedule,
        schedule.inWeek(week),
        groupByDay: true,
        firstDayAction: _returnButton('本周', () {
          _changeWeek(schedule, schedule.weekAt(_clock));
          _toTop(_ScheduleTab.week, animate: true);
        }),
        emptyTitle: '这一周暂无课程',
        emptySubtitle: '可以切换周次，看看接下来的安排。',
      ),
      if (schedule.pending.isNotEmpty) ...[
        const SizedBox(height: 4),
        _pendingCourses(schedule),
      ],
    ];
  }

  Widget _weekDistribution(PersonalSchedule schedule, int week) {
    final occurrences = schedule.inWeek(week);
    final rows = [
      '上午',
      '下午',
      '晚上',
      if (occurrences.any((item) => _dayPart(item) == '其他时段')) '其他时段',
    ];
    final today = schedule.weekAt(_now) == week ? _now.weekday : 0;
    final distribution = <(int, String), List<CourseOccurrence>>{};
    for (final item in occurrences) {
      (distribution[(item.date.weekday, _dayPart(item))] ??= []).add(item);
    }
    final children = <TableRow>[
      TableRow(
        children: [
          const SizedBox.shrink(),
          for (final (i, weekday) in _weekdays.indexed)
            Container(
              alignment: Alignment.center,
              margin: const EdgeInsets.fromLTRB(1, 0, 1, 6),
              padding: const EdgeInsets.symmetric(vertical: 4),
              decoration: BoxDecoration(
                color: today == i + 1 ? _colors.primaryContainer : null,
                borderRadius: BorderRadius.circular(8),
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  '周$weekday',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: today == i + 1
                        ? _colors.primary
                        : _colors.onSurfaceVariant,
                  ),
                ),
              ),
            ),
        ],
      ),
      for (final row in rows)
        TableRow(
          children: [
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Center(
                child: Text(
                  row,
                  style: TextStyle(
                    fontSize: 10,
                    color: _colors.onSurfaceVariant,
                  ),
                ),
              ),
            ),
            for (var weekday = 1; weekday <= 7; weekday++)
              _miniScheduleCell(distribution[(weekday, row)] ?? const []),
          ],
        ),
    ];

    return Semantics(
      identifier: 'week-overview-open-detail',
      button: true,
      label: '本周分布，${occurrences.length} 节课，查看完整周表',
      onTap: () => unawaited(_openWeekDetail(schedule)),
      excludeSemantics: true,
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => unawaited(_openWeekDetail(schedule)),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 14, 12, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    const Text(
                      '本周分布',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      '${occurrences.length} 节 · 完整周表  ›',
                      style: TextStyle(fontSize: 13, color: _colors.primary),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                scheduleGridScaling(
                  Table(
                    columnWidths: const {0: FixedColumnWidth(32)},
                    defaultVerticalAlignment: TableCellVerticalAlignment.middle,
                    children: children,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _miniScheduleCell(List<CourseOccurrence> courses) {
    final height = (MediaQuery.textScalerOf(context).scale(11) * 2.8 + 12)
        .clamp(46.0, 62.0);
    if (courses.isEmpty) {
      return Container(
        height: height,
        margin: const EdgeInsets.all(1),
        decoration: BoxDecoration(
          color: _colors.surfaceContainerHighest.withValues(alpha: .42),
          borderRadius: BorderRadius.circular(5),
        ),
      );
    }
    final ordered = courses;
    // This overview shows distinct courses in a day part, not individual periods.
    final seen = <String>{};
    final distinct = ordered.where((item) {
      final course = item.course;
      final name = (course.name ?? '').trim();
      if (name.isEmpty) return true;
      return seen.add(
        jsonEncode([
          course.courseId,
          name,
          (course.classNumber ?? '').trim(),
          (course.teacher ?? '').trim(),
        ]),
      );
    }).toList();
    final visible = distinct.length <= 2 ? distinct : distinct.take(1).toList();
    final overflow = distinct.length - visible.length;
    final chips = <Widget>[
      for (final course in visible)
        _miniCourseChip(course, maxLines: distinct.length == 1 ? 2 : 1),
      if (overflow > 0) _miniOverflowChip(overflow),
    ];
    return Container(
      height: height,
      margin: const EdgeInsets.all(1),
      child: Column(
        children: [
          for (var index = 0; index < chips.length; index++) ...[
            if (index > 0) const SizedBox(height: 2),
            Expanded(child: chips[index]),
          ],
        ],
      ),
    );
  }

  Widget _miniCourseChip(CourseOccurrence item, {required int maxLines}) {
    final color = _miniCourseColor(item);
    return Container(
      width: double.infinity,
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .16),
        borderRadius: BorderRadius.circular(5),
      ),
      child: Text(
        _compactCourseName(item.course.name),
        maxLines: maxLines,
        overflow: TextOverflow.ellipsis,
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 11,
          height: 1.1,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }

  Widget _miniOverflowChip(int count) => Container(
    width: double.infinity,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: _colors.surfaceContainerHighest.withValues(alpha: .72),
      borderRadius: BorderRadius.circular(5),
    ),
    child: Text(
      '+$count 门',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: 10,
        fontWeight: FontWeight.w600,
        color: _colors.onSurfaceVariant,
      ),
    ),
  );

  String _dayPart(CourseOccurrence item) {
    final hour = item.start?.hour;
    if (hour == null) {
      for (final part in ['上午', '下午', '晚上']) {
        if (item.period.startsWith(part)) return part;
      }
      if (item.period == '早上' || item.period == '早晨' || item.period == '早自习') {
        return '上午';
      }
      if (item.period == '晚间' || item.period == '晚自习') return '晚上';
      return '其他时段';
    }
    if (hour < 12) return '上午';
    if (hour < 18) return '下午';
    return '晚上';
  }

  String _compactCourseName(String? name) {
    final value = (name ?? '未命名课程').trim();
    if (value.characters.length <= 8) return value;
    return '${value.characters.take(7)}…';
  }

  Color _miniCourseColor(CourseOccurrence item) => courseAccent(_colors, item);

  Future<void> _openWeekDetail(PersonalSchedule schedule) =>
      Navigator.of(context).push<void>(
        CupertinoPageRoute<void>(
          builder: (_) => StatefulBuilder(
            builder: (detailContext, refreshDetail) {
              final current = _schedule ?? schedule;
              return WeekScheduleDetailPage(
                schedule: current,
                week: current.weekAt(_weekDay),
                now: _clock,
                colorForCourse: _miniCourseColor,
                onWeekChanged: (week) {
                  _changeWeek(current, week);
                  refreshDetail(() {});
                },
                onCourseTap: (course) => _details(
                  course,
                  current,
                  occurrence: current
                      .inWeek(current.weekAt(_weekDay))
                      .where((item) => item.course == course)
                      .firstOrNull,
                  onChanged: () {
                    if (detailContext.mounted) refreshDetail(() {});
                  },
                ),
              );
            },
          ),
        ),
      );

  void _changeWeek(PersonalSchedule schedule, int week) {
    if (schedule.weekAt(_weekDay) == week) return;
    setState(() => _weekDay = schedule.dateFor(week, 1));
    unawaited(HapticFeedback.selectionClick().catchError((Object _) {}));
  }

  Future<void> _pickWeek(PersonalSchedule schedule) async {
    final current = schedule.weekAt(_now);
    final selected = schedule.weekAt(_weekDay);
    final activeWeek = GlobalKey();
    final anchor = selected.clamp(1, schedule.lastWeek);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final row = activeWeek.currentContext;
      if (row != null && row.mounted) {
        Scrollable.ensureVisible(row, alignment: .4);
      }
    });
    final week = await showModalBottomSheet<int>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (sheet) => SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheet).height * .72,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '选择周次',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                    TextButton(
                      onPressed: () => Navigator.pop(sheet, current),
                      child: const Text('回本周'),
                    ),
                  ],
                ),
              ),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                  child: Column(
                    children: List.generate(schedule.lastWeek, (index) {
                      final number = index + 1;
                      final count = schedule.inWeek(number).length;
                      final start = schedule.dateFor(number, 1);
                      final end = schedule.dateFor(number, 7);
                      return ListTile(
                        key: number == anchor ? activeWeek : null,
                        title: Text(
                          '第 $number 周${number == current ? ' · 本周' : ''}',
                        ),
                        subtitle: Text(
                          '${_shortDate(start)} – ${_shortDate(end)}',
                        ),
                        trailing: Text(count == 0 ? '无课' : '$count 节课'),
                        selected: selected == number,
                        selectedTileColor: _colors.primaryContainer.withValues(
                          alpha: .5,
                        ),
                        onTap: () => Navigator.pop(sheet, number),
                      );
                    }),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (mounted && week != null) _changeWeek(schedule, week);
  }

  Future<void> _pickDate() async {
    final date = await showDatePicker(
      context: context,
      initialDate: _monthDay,
      currentDate: _clock,
      firstDate: DateTime(_monthDay.year - 50),
      lastDate: DateTime(_monthDay.year + 50, 12, 31),
      helpText: '查看哪天的课',
    );
    if (date != null && mounted) setState(() => _monthDay = date);
  }

  Widget _rangeNavigation({
    required String title,
    required String subtitle,
    required String previousLabel,
    required String nextLabel,
    required String chooseLabel,
    required VoidCallback choose,
    required VoidCallback previous,
    required VoidCallback next,
  }) => scheduleGridScaling(
    Row(
      children: [
        IconButton.filledTonal(
          tooltip: previousLabel,
          onPressed: previous,
          style: IconButton.styleFrom(backgroundColor: _colors.surface),
          icon: const Icon(Icons.chevron_left_rounded),
        ),
        Expanded(
          child: Semantics(
            button: true,
            label: '$chooseLabel，$title，$subtitle',
            onTap: choose,
            excludeSemantics: true,
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: choose,
              child: Column(
                children: [
                  AnimatedSwitcher(
                    duration:
                        MediaQuery.disableAnimationsOf(context) ||
                            MediaQuery.accessibleNavigationOf(context)
                        ? Duration.zero
                        : const Duration(milliseconds: 160),
                    child: Padding(
                      key: ValueKey(title),
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        alignment: WrapAlignment.center,
                        children: [
                          const SizedBox(width: 18),
                          Text(
                            title,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 18,
                              height: 1.4,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Icon(
                            Icons.expand_more_rounded,
                            color: _colors.primary,
                            size: 18,
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.5,
                      color: _colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        IconButton.filledTonal(
          tooltip: nextLabel,
          onPressed: next,
          style: IconButton.styleFrom(backgroundColor: _colors.surface),
          icon: const Icon(Icons.chevron_right_rounded),
        ),
      ],
    ),
  );

  Widget _returnButton(String label, VoidCallback onPressed) => OutlinedButton(
    onPressed: onPressed,
    style: OutlinedButton.styleFrom(
      minimumSize: const Size(60, 32),
      tapTargetSize: MaterialTapTargetSize.padded,
      padding: const EdgeInsets.symmetric(horizontal: 13),
      backgroundColor: _colors.surface.withValues(alpha: .7),
      side: BorderSide(color: _colors.primary.withValues(alpha: .4)),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
    ),
    child: Text(label),
  );

  Widget _sectionHeading(String title, {Widget? action}) => Row(
    children: [
      Expanded(
        child: Text(
          title,
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
            color: _colors.onSurfaceVariant,
          ),
        ),
      ),
      if (action != null) ...[const SizedBox(width: 12), action],
    ],
  );

  void _changeMonth(int delta) => setState(() {
    _monthDay = DateTime(_monthDay.year, _monthDay.month + delta, 1);
  });

  List<Widget> _monthContent(PersonalSchedule schedule) {
    final first = DateTime(_monthDay.year, _monthDay.month, 1);
    final last = DateTime(first.year, first.month + 1, 0);
    final coursesByDay = {
      for (var day = 1; day <= last.day; day++)
        day: schedule.onDay(DateTime(first.year, first.month, day)),
    };
    final count = coursesByDay.values.fold<int>(
      0,
      (sum, day) => sum + day.length,
    );
    final offset = first.weekday - 1;
    final rows = (offset + last.day + 6) ~/ 7;
    return [
      _rangeNavigation(
        title: '${first.year}年${first.month}月',
        subtitle: '上课次数 · $count 次',
        previousLabel: '上个月',
        nextLabel: '下个月',
        chooseLabel: '跳转到日期',
        choose: _pickDate,
        previous: () => _changeMonth(-1),
        next: () => _changeMonth(1),
      ),
      const SizedBox(height: 16),
      scheduleGridScaling(
        Column(
          children: [
            Row(
              children: [
                for (final weekday in _weekdays)
                  Expanded(
                    child: Center(
                      child: Text(
                        weekday,
                        style: TextStyle(
                          fontSize: 12,
                          color: _colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            for (var row = 0; row < rows; row++)
              Row(
                children: [
                  for (var column = 0; column < 7; column++)
                    Expanded(
                      child: Builder(
                        builder: (context) {
                          final day = row * 7 + column - offset + 1;
                          if (day < 1 || day > last.day) {
                            return const SizedBox();
                          }
                          final date = DateTime(first.year, first.month, day);
                          return _monthCell(
                            date,
                            coursesByDay[day]?.length ?? 0,
                          );
                        },
                      ),
                    ),
                ],
              ),
          ],
        ),
      ),
      const SizedBox(height: 16),
      _sectionHeading(
        '${_date(_monthDay)} · 星期${_weekdays[_monthDay.weekday - 1]}',
        action: _returnButton('本月', () {
          setState(() => _monthDay = PersonalSchedule.day(_clock));
          _toTop(_ScheduleTab.month, animate: true);
        }),
      ),
      const SizedBox(height: 14),
      ..._agenda(
        schedule,
        coursesByDay[_monthDay.day] ?? [],
        emptyTitle: '这一天没有课',
        emptySubtitle: '选择其他日期，看看当天的安排。',
      ),
      if (schedule.weekAt(_monthDay) >= 1 &&
          schedule.weekAt(_monthDay) <= Config.MAX_WEEKS)
        TextButton.icon(
          onPressed: () => _addCourse(date: _monthDay),
          icon: const Icon(Icons.add_rounded),
          label: Text('为${_date(_monthDay)}添加课程'),
        ),
    ];
  }

  Widget _monthCell(DateTime date, int count) {
    final selected = PersonalSchedule.sameDay(date, _monthDay);
    final today = PersonalSchedule.sameDay(date, _now);
    final color = selected ? _colors.onPrimary : _colors.onSurface;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 3),
      child: Semantics(
        button: true,
        selected: selected,
        onTap: () => setState(() => _monthDay = date),
        label:
            '${date.year}年${_date(date)} 星期${_weekdays[date.weekday - 1]}${today ? ' 今天' : ''}，上课次数 $count 次',
        child: ExcludeSemantics(
          child: Material(
            color: selected
                ? _colors.primary
                : today
                ? _colors.primaryContainer
                : Colors.transparent,
            borderRadius: BorderRadius.circular(14),
            child: InkWell(
              key: ValueKey('month-day-${date.year}-${date.month}-${date.day}'),
              borderRadius: BorderRadius.circular(14),
              onTap: () => setState(() => _monthDay = date),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Column(
                  children: [
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        '${date.day}',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: selected || today
                              ? FontWeight.w700
                              : FontWeight.w400,
                          color: color,
                        ),
                      ),
                    ),
                    const SizedBox(height: 5),
                    SizedBox(
                      height: 4,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          for (var n = 0; n < count && n < 3; n++)
                            Container(
                              width: 4,
                              height: 4,
                              margin: const EdgeInsets.symmetric(horizontal: 1),
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: selected ? color : _colors.primary,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _pendingCourses(PersonalSchedule schedule) => Card(
    child: ExpansionTile(
      key: PageStorageKey('pending-${schedule.tableId}'),
      shape: const Border(),
      collapsedShape: const Border(),
      leading: Icon(Icons.more_time_rounded, color: _colors.primary),
      title: Text(
        '${schedule.pendingCourseCount} 门课程待安排',
        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
      ),
      children: [
        for (final course in schedule.pending)
          ListTile(
            title: Text(course.name ?? '未命名课程'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => _details(course, schedule),
          ),
      ],
    ),
  );

  List<Widget> _agenda(
    PersonalSchedule schedule,
    List<CourseOccurrence> courses, {
    String emptyTitle = '',
    String emptySubtitle = '',
    bool groupByDay = false,
    bool highlightNext = false,
    Widget? firstDayAction,
  }) {
    if (courses.isEmpty) {
      return [
        if (firstDayAction != null)
          _sectionHeading('课程安排', action: firstDayAction),
        _empty(emptyTitle, emptySubtitle, Icons.local_florist_outlined),
      ];
    }
    final result = <Widget>[];
    final next = highlightNext ? schedule.nextConfirmed(_now) : null;
    DateTime? lastDate;
    for (final occurrence in courses) {
      if (groupByDay && lastDate != occurrence.date) {
        result.add(
          Padding(
            padding: const EdgeInsets.only(top: 6, bottom: 12),
            child: _sectionHeading(
              '${_date(occurrence.date)}  周${_weekdays[occurrence.date.weekday - 1]}',
              action: lastDate == null ? firstDayAction : null,
            ),
          ),
        );
        lastDate = occurrence.date;
      }
      result.add(
        ScheduleCourseCard(
          item: occurrence,
          now: _now,
          featured:
              highlightNext &&
              (identical(next, occurrence) || occurrence.isOngoing(_now)),
          conflict: schedule.overlaps(occurrence),
          onTap: () =>
              _details(occurrence.course, schedule, occurrence: occurrence),
        ),
      );
      result.add(const SizedBox(height: 12));
    }
    return result;
  }

  Widget _empty(String title, String subtitle, IconData icon) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 22, horizontal: 12),
    child: Column(
      children: [
        Icon(icon, size: 34, color: _colors.primary),
        const SizedBox(height: 14),
        Text(
          title,
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 7),
        Text(
          subtitle,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 14,
            color: _colors.onSurfaceVariant,
            height: 1.6,
          ),
        ),
      ],
    ),
  );

  String _courseInfo(Course course) {
    final info = (course.info ?? '').trim();
    final code = (course.classNumber ?? '').trim();
    String? source;
    try {
      final data = jsonDecode(course.data ?? '{}');
      final metadata = data is Map
          ? data[ScheduleImportService.rowMetadataKey]
          : null;
      final key = metadata is Map ? metadata['source_key'] : null;
      final parts = key is String ? jsonDecode(key) : null;
      if (parts is List && parts.isNotEmpty) {
        source = switch (parts.first) {
          'school-portal' => '学校课表',
          'photos' => '课表截图',
          _ => null,
        };
      }
    } on FormatException {
      // Older courses can have unstructured data; keep their original notes.
    }
    return [
      if (code.isNotEmpty && !info.contains('课程代码：')) '课程代码：$code',
      if (source != null && !info.contains('来源：')) '来源：$source',
      if (info.isNotEmpty) info,
    ].join('\n');
  }

  void _details(
    Course course,
    PersonalSchedule schedule, {
    VoidCallback? onChanged,
    CourseOccurrence? occurrence,
  }) {
    final facts = SavedCourseFacts.fromCourse(course);
    final info = _courseInfo(course);
    final period = ClassTimeUtil.rangeLabel(
      schedule.periods,
      course.startTime ?? 0,
      course.timeCount ?? 0,
    );
    final clock = ClassTimeUtil.clockRange(
      schedule.periods,
      course.startTime ?? 0,
      course.timeCount ?? 0,
    );
    final scheduled = (course.weekTime ?? 0) > 0 && (course.weekTime ?? 0) <= 7;
    final weeks = CourseWeeks.forCourse(course);
    final meetings = schedule.occurrences.where(
      (item) => item.course == course,
    );
    final nearest =
        occurrence ??
        meetings
            .where(
              (item) =>
                  item.end?.isAfter(_now) ??
                  !item.date.isBefore(PersonalSchedule.day(_now)),
            )
            .firstOrNull ??
        meetings.lastOrNull;
    final conflicts = nearest == null
        ? const <CourseOccurrence>[]
        : schedule.conflictsFor(nearest).toList();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => LayoutBuilder(
        builder: (context, constraints) => ConstrainedBox(
          constraints: BoxConstraints(maxHeight: constraints.maxHeight * .94),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
            child: SafeArea(
              top: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '课程详情',
                          style: TextStyle(
                            color: _colors.onSurfaceVariant,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      TextButton.icon(
                        onPressed: () async {
                          Navigator.pop(context);
                          await _open(EditCourseView(course: course));
                          onChanged?.call();
                        },
                        icon: const Icon(Icons.edit_outlined, size: 18),
                        label: const Text('编辑'),
                      ),
                      IconButton(
                        tooltip: '关闭详情',
                        onPressed: () => Navigator.pop(context),
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ],
                  ),
                  Text(
                    course.name ?? '未命名课程',
                    style: const TextStyle(
                      fontSize: 25,
                      fontWeight: FontWeight.w700,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 16),
                  if (nearest != null) ...[
                    Wrap(
                      spacing: 10,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (onChanged != null)
                          Text('${_date(nearest.date)} · 第 ${nearest.week} 周')
                        else
                          ActionChip(
                            avatar: const Icon(
                              Icons.calendar_month_outlined,
                              size: 18,
                            ),
                            label: Text(
                              '${_date(nearest.date)} · 第 ${nearest.week} 周  ›',
                            ),
                            tooltip: '在月课表查看当日课程',
                            onPressed: () {
                              Navigator.pop(context);
                              _selectTab(_ScheduleTab.month.index);
                              setState(() => _monthDay = nearest.date);
                              _toTop(_ScheduleTab.month);
                            },
                          ),
                        if (weeks.length > 1 && course.id != null)
                          ActionChip(
                            avatar: const Icon(
                              Icons.edit_calendar_outlined,
                              size: 18,
                            ),
                            label: const Text('只改这一次'),
                            tooltip: '调整或取消${_date(nearest.date)}这次课',
                            onPressed: () async {
                              Navigator.pop(context);
                              await _open(
                                EditCourseView(
                                  course: course,
                                  occurrence: nearest,
                                ),
                              );
                              onChanged?.call();
                            },
                          ),
                      ],
                    ),
                    const SizedBox(height: 14),
                  ],
                  _detailLine(
                    Icons.schedule_rounded,
                    scheduled
                        ? '周${_weekdays[course.weekTime! - 1]} · ${courseTimeLabel(period, clock, separator: '\n')}'
                        : '时间待定',
                  ),
                  _detailLine(
                    Icons.place_outlined,
                    facts.classroomLabel,
                    copyLabel: facts.classroom != null ? '上课地点' : null,
                  ),
                  if ((course.link ?? '').trim().isNotEmpty)
                    _detailLine(
                      Icons.link_rounded,
                      course.link!.trim(),
                      copyLabel: '网课链接或会议号',
                      prefix: '网课',
                    ),
                  if (conflicts.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: ScheduleNotice(
                        '当天时间重叠的课程\n${conflicts.map((c) => "${c.clockRange}  ${c.course.name ?? '未命名课程'}").join('\n')}',
                        error: true,
                      ),
                    ),
                  _detailLine(Icons.person_outline_rounded, facts.teacherLabel),
                  if ((facts.section ?? '').isNotEmpty)
                    _detailLine(Icons.groups_outlined, '教学班：${facts.section}'),
                  if ((facts.courseCode ?? '').isNotEmpty &&
                      !info.contains(facts.courseCode!))
                    _detailLine(Icons.tag_outlined, '课程代码：${facts.courseCode}'),
                  _detailLine(
                    Icons.date_range_outlined,
                    ScreenshotSchedule.formatWeeks(weeks),
                  ),
                  if ((course.testTime ?? '').trim().isNotEmpty)
                    _detailLine(
                      Icons.event_outlined,
                      course.testTime!.trim(),
                      prefix: '考试时间',
                    ),
                  if ((course.testLocation ?? '').trim().isNotEmpty)
                    _detailLine(
                      Icons.pin_drop_outlined,
                      course.testLocation!.trim(),
                      prefix: '考试地点',
                      copyLabel: '考试地点',
                    ),
                  if (info.isNotEmpty) ...[
                    const Divider(height: 16),
                    Text(
                      info,
                      style: TextStyle(
                        height: 1.7,
                        fontSize: 13,
                        color: _colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _detailLine(
    IconData icon,
    String text, {
    String? copyLabel,
    String? prefix,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 18),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 21, color: _colors.primary),
        const SizedBox(width: 13),
        Expanded(
          child: Text(
            prefix == null ? text : '$prefix · $text',
            style: const TextStyle(fontSize: 16, height: 1.5),
          ),
        ),
        if (copyLabel != null) _CopyValueButton(value: text, label: copyLabel),
      ],
    ),
  );
}

class _CopyValueButton extends StatefulWidget {
  final String value, label;
  const _CopyValueButton({required this.value, required this.label});

  @override
  State<_CopyValueButton> createState() => _CopyValueButtonState();
}

class _CopyValueButtonState extends State<_CopyValueButton> {
  bool? _copied;
  Timer? _timer;

  Future<void> _copy() async {
    var copied = true;
    try {
      await Clipboard.setData(ClipboardData(text: widget.value));
    } catch (_) {
      copied = false;
    }
    if (!mounted) return;
    setState(() => _copied = copied);
    _timer?.cancel();
    _timer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _copied = null);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      child: _copied == null
          ? IconButton(
              tooltip: '复制${widget.label}',
              icon: const Icon(Icons.copy_rounded, size: 18),
              onPressed: _copy,
            )
          : TextButton.icon(
              onPressed: _copy,
              icon: Icon(
                _copied! ? Icons.check_rounded : Icons.refresh_rounded,
                size: 18,
              ),
              label: Text(_copied! ? '已复制' : '重试'),
            ),
    );
  }
}
