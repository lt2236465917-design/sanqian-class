import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import '../../Components/ScheduleDesign.dart';
import '../../Components/ScheduleDraftGuard.dart';
import '../../Utils/States/MainState.dart';
import '../../Models/CourseTableModel.dart';
import '../../Models/ScheduleImportDraft.dart';
import '../../Models/ScheduleImportPresentation.dart';
import '../../Utils/ScheduleImportService.dart';
import '../../Utils/ScheduleDerivedDataService.dart';
import '../../Utils/ScheduleFeedback.dart';
import '../Personal/Widgets/ScheduleStatusBadge.dart';
import 'Widgets/RecognitionProgress.dart';
import 'Widgets/ImportSourceImages.dart';

enum _ImportStage {
  idle,
  recognizing,
  recheckingPhotos,
  reviewingAI,
  comparing,
  confirming,
  saving,
}

enum _ReviewFilter { all, time, location }

/// Keep the source index when filtering so an edit always targets the
/// arrangement the student opened. Filters never affect the saved draft.
class _ReviewEntry {
  final int index;
  final String name;
  final String summary;
  final List<String> timeGaps;
  final bool missingLocation;
  late final String keywords = '$name $summary'.toLowerCase();

  _ReviewEntry(
    this.index,
    this.name,
    this.summary,
    this.timeGaps,
    this.missingLocation,
  );

  factory _ReviewEntry.fromCourse(int index, Map<String, dynamic> value) {
    final course = ScheduleImportCourseDraft.fromJson(value);
    final meetings = course.meetings;
    return _ReviewEntry(
      index,
      course.name,
      ScheduleImportPresentation.courseSummary(value),
      [
        if (meetings.isEmpty) '缺上课安排',
        if (meetings.any((m) => m.weekday == null)) '缺星期',
        if (meetings.any((m) => m.weeks?.isNotEmpty != true)) '缺周次',
        if (meetings.any((m) => !m.hasClock)) '缺钟点',
      ],
      meetings.any((m) => (m.location ?? '').trim().isEmpty),
    );
  }
}

/// Input adapters produce draft fields; this is the only route that commits them.
class ImportReviewView extends StatefulWidget {
  final List<Map<String, dynamic>> courses;
  final String source;
  final String? accountLocalId;
  final String? timetableText;
  final List<String> warnings;
  final List<String> imagePaths;
  final List<String> expectedCourseNames;
  const ImportReviewView({
    super.key,
    required this.courses,
    required this.source,
    this.accountLocalId,
    this.timetableText,
    this.warnings = const [],
    this.imagePaths = const [],
    this.expectedCourseNames = const [],
  });
  @override
  State<ImportReviewView> createState() => _ImportReviewViewState();
}

class _ImportReviewViewState extends State<ImportReviewView> {
  final _school = TextEditingController(text: '中国艺术研究院');
  final _term = TextEditingController();
  DateTime? _draftMonday, _savedMonday;
  DateTime? get _monday => _savedMonday ?? _draftMonday;
  bool get _canChooseMonday => !_busy && _savedMonday == null;
  final _search = TextEditingController();
  _ReviewFilter _filter = _ReviewFilter.all;
  late List<Map<String, dynamic>> _courses;
  late List<_ReviewEntry> _entries;
  bool _coursesEdited = false;
  bool _committed = false;
  List<Map> _tables = [];
  int? _target;
  _ImportStage _stage = _ImportStage.idle;
  bool get _busy => _stage != _ImportStage.idle;
  bool get _recognizing =>
      _stage == _ImportStage.recognizing ||
      _stage == _ImportStage.recheckingPhotos;
  bool _portalAICompleted = false;
  List<Map<String, dynamic>>? _beforeAI;
  bool _loadingTables = true;
  bool _tablesFailed = false;
  bool _schoolEdited = false, _termEdited = false, _mondayEdited = false;
  String? _metadataNote;
  bool _triedSave = false;
  late ScheduleRecognitionPreparation _preparation;
  List<String> get _reviewWarnings => {
    ..._preparation.warnings,
    if (_beforeAI != null)
      ...scheduleRecognitionReplacementWarnings(_beforeAI!, _courses),
  }.toList();
  bool _ocrAttempted = false;
  bool get _offersOCR =>
      _preparation.shouldOfferOCR &&
      widget.imagePaths.isNotEmpty &&
      !_ocrAttempted;
  bool get _needsPortalAI =>
      widget.source == 'school-portal' && !_portalAICompleted;
  int _recognitionTicket = 0;
  String? _error;
  bool get _hasPortalText => (widget.timetableText ?? '').trim().isNotEmpty;
  @override
  void initState() {
    super.initState();
    _preparation = prepareScheduleRecognition(
      widget.courses,
      source: widget.source,
      expectedCourseNames: widget.courses.isEmpty
          ? const []
          : widget.expectedCourseNames,
    );
    _loadCourses();
    _loadTables();
  }

  void _loadCourses() {
    _courses = _copyCourses(_preparation.courses);
    _entries = [
      for (final (i, course) in _courses.indexed)
        _ReviewEntry.fromCourse(i, course),
    ];
  }

  void _clearFilters() {
    _search.clear();
    _filter = _ReviewFilter.all;
  }

  Future<void> _loadTables() async {
    setState(() {
      _loadingTables = true;
      if (_tablesFailed) _error = null;
      _tablesFailed = false;
    });
    try {
      final provider = CourseTableProvider();
      final tables = await provider.getAllCourseTable();
      final loaded = await Future.wait(
        tables.map((row) async {
          final table = await provider.getCourseTable(row['id'] as int);
          Map metadata = {};
          try {
            final decoded = jsonDecode(table?.data ?? '{}');
            if (decoded is Map) metadata = decoded;
          } catch (_) {
            // A legacy table can have no import metadata. Do not invent it.
          }
          return <String, dynamic>{
            ...Map<String, dynamic>.from(row),
            'metadata': metadata,
          };
        }),
      );
      if (!mounted) return;
      setState(() {
        _tables = loaded;
        _applySavedContext();
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _tablesFailed = true;
          _error = '暂时无法读取已有课表，请重试；已填写的内容保留。';
        });
      }
    } finally {
      if (mounted) setState(() => _loadingTables = false);
    }
  }

  List<dynamic>? _sourceKey(Map table) {
    try {
      final value = jsonDecode(
        table['metadata']['import_source_key'] as String,
      );
      return value is List && value.length == 5 ? value : null;
    } catch (_) {
      return null;
    }
  }

  void _applySavedContext() {
    final matches = _tables.where((table) {
      if (_target != null) return table['id'] == _target;
      final key = _sourceKey(table);
      return key != null &&
          key[0] == widget.source &&
          key[1] == 'school-timetable' &&
          key[2] == widget.accountLocalId &&
          (!_schoolEdited || key[3] == _school.text.trim()) &&
          (!_termEdited || key[4] == _term.text.trim());
    }).toList();
    if (!_schoolEdited) _school.text = '中国艺术研究院';
    if (!_termEdited) _term.clear();
    _savedMonday = null;
    _metadataNote = matches.length > 1 ? '存在多个已保存学期，请填写学期或选择已有课表。' : null;
    if (matches.length != 1) return;
    final table = matches.single;
    final key = _sourceKey(table);
    if (key != null &&
        (key[0] != widget.source ||
            key[1] != 'school-timetable' ||
            key[2] != widget.accountLocalId ||
            (_schoolEdited && key[3] != _school.text.trim()) ||
            (_termEdited && key[4] != _term.text.trim()))) {
      _metadataNote = '所选课表的来源、账号或学期不同，请检查填写内容或保存位置。';
      return;
    }
    // Malformed source metadata must not be treated as an unowned legacy table.
    if (key == null && table['metadata']['import_source_key'] != null) return;
    if (key != null) {
      if (!_schoolEdited && key[3] is String) {
        _school.text = key[3];
      }
      if (!_termEdited && key[4] is String) {
        _term.text = key[4];
      }
    }
    final raw = table['metadata']['semester_start_monday'];
    final monday = raw is String ? DateTime.tryParse(raw) : null;
    if (monday != null &&
        monday.weekday == DateTime.monday &&
        raw == monday.toIso8601String().split('T').first) {
      _savedMonday = monday;
    }
  }

  List<Map<String, dynamic>> _copyCourses(List<Map<String, dynamic>> courses) =>
      (jsonDecode(jsonEncode(courses)) as List)
          .map((course) => Map<String, dynamic>.from(course))
          .toList();

  @override
  void dispose() {
    _recognitionTicket++;
    if (_recognizing) {
      unawaited(
        ScheduleDerivedDataService.channel
            .invokeMethod<void>('cancelRecognition')
            .catchError((Object _) {}),
      );
    }
    _school.dispose();
    _term.dispose();
    _search.dispose();
    super.dispose();
  }

  Future<void> _selectFirstMonday() async {
    if (!_canChooseMonday) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final day = await showDatePicker(
      context: context,
      initialDate: _monday,
      selectableDayPredicate: (day) => day.weekday == DateTime.monday,
      helpText: '选择学期第一周的周一',
      firstDate: DateTime(2020),
      lastDate: DateTime(2040, 12, 31),
    );
    if (day != null && mounted) {
      setState(() {
        _draftMonday = day;
        _mondayEdited = true;
        _error = null;
      });
    }
  }

  Future<void> _edit(int index) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final result = await Navigator.of(context).push<Map<String, dynamic>>(
      MaterialPageRoute(
        builder: (_) => _CourseEditor(
          course: _courses[index],
          imagePaths: widget.imagePaths,
        ),
      ),
    );
    if (result != null && mounted) {
      setState(() {
        _courses[index] = result;
        _preparation = prepareScheduleRecognition(
          _courses,
          source: widget.source,
          expectedCourseNames: _courses.isEmpty
              ? const []
              : widget.expectedCourseNames,
        );
        _coursesEdited = true;
        _loadCourses();
      });
    }
  }

  Future<void> _assist({bool withOCR = false}) async {
    if (_busy || (withOCR && !_offersOCR)) return;
    final recheck = !withOCR && _portalAICompleted;
    final accepted = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        scrollable: true,
        title: Text(
          withOCR || recheck
              ? 'AI 复核课表'
              : _hasPortalText
              ? 'AI 识别网页课表'
              : 'AI 辅助核对',
        ),
        content: Text(
          withOCR
              ? '如果发现有课程没有写上，可以把原课表图片和本机识别出的文字发给 DeepSeek 再检查一次，可能再次消耗账户余额。文字识别也可能出错。'
              : recheck
              ? '将再次把网页课表原文发给 DeepSeek，只对照第一次识别结果。可能消耗账户余额。不会发送账号、密码或网页会话。'
              : _hasPortalText
              ? '将网页中读取到的原始课表单元格发送到 DeepSeek，包含尚未解析出的课程行，可能消耗账户余额。不会发送账号、密码或网页会话。识别后仍需核对和确认保存。'
              : '将当前课程名称、教师和课表安排发送到 DeepSeek，可能消耗账户余额。不会发送账号、密码或网页会话。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(withOCR || recheck ? '发送并复核' : '发送并整理'),
          ),
        ],
      ),
    );
    if (accepted != true || !mounted) return;
    final ticket = ++_recognitionTicket;
    setState(() {
      _stage = withOCR
          ? _ImportStage.recheckingPhotos
          : _ImportStage.recognizing;
      _error = null;
      if (withOCR) _ocrAttempted = true;
    });
    try {
      final Map<String, dynamic>? result;
      if (withOCR) {
        result = await ScheduleDerivedDataService.channel
            .invokeMapMethod<String, dynamic>('recognizePhotosWithOCR', {
              'paths': widget.imagePaths,
            });
      } else {
        final text = _hasPortalText
            ? widget.timetableText!
            : _courses
                  .map(
                    (c) =>
                        '课程名称：${c['name']}\n教师：${c['teacher'] ?? ''}\n课程编码：${c['courseCode'] ?? ''}\n${_summary(c)}',
                  )
                  .join('\n\n');
        result = await ScheduleDerivedDataService.channel
            .invokeMapMethod<String, dynamic>('recognizeText', {'text': text});
      }
      if (!mounted || ticket != _recognitionTicket) return;
      setState(() => _stage = _ImportStage.reviewingAI);
      final candidates = (result?['courses'] as List? ?? [])
          .map((c) => Map<String, dynamic>.from(c))
          .toList();
      if (candidates.isEmpty) {
        throw const FormatException('AI 未返回可用课程，当前核对内容已保留');
      }
      for (final course in candidates) {
        if (ScheduleImportCourseDraft.fromJson(course).validate().isNotEmpty) {
          throw const FormatException('AI 返回的课程字段不完整或有误，当前核对内容已保留');
        }
        // StandardMessageCodec leaves nested dictionaries as Object? maps.
        // Convert their keys instead of casting the native map's type.
        final raw = Map<String, dynamic>.from(
          course['raw'] as Map? ?? const {},
        );
        course['raw'] = {
          ...raw,
          'recognition': withOCR ? 'deepseek-ocr-review' : 'deepseek',
          'sourceLine': course['sourceLine'] ?? raw['sourceLine'],
        };
      }
      final prepared = prepareScheduleRecognition(
        preserveReviewedFields(
          _courses,
          prepareScheduleRecognition(
            candidates,
            source: widget.source,
            expectedCourseNames: widget.expectedCourseNames,
          ).courses,
        ),
        source: widget.source,
        expectedCourseNames: widget.expectedCourseNames,
      );
      final changes = scheduleRecognitionReplacementWarnings(
        _courses,
        prepared.courses,
      );
      final reviewed = prepared.courses;
      // A follow-up must not silently replace corrections or drop meetings.
      if (_courses.isNotEmpty) {
        final useResult = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: Text(
              withOCR
                  ? '复核结果'
                  : recheck
                  ? '复核差异'
                  : '核对 AI 识别结果',
            ),
            content: withOCR || recheck
                ? _recheckDifferenceContent(reviewed)
                : SizedBox(
                    width: 420,
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('采用后将替换当前核对内容，包括手动修改；正式课表需确认保存后才会改变。'),
                          if (prepared.warnings.isNotEmpty ||
                              changes.isNotEmpty) ...[
                            const SizedBox(height: 12),
                            for (final warning in [
                              ...prepared.warnings,
                              ...changes,
                            ])
                              Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: Text(warning),
                              ),
                          ],
                          const SizedBox(height: 12),
                          ..._aiChanges(reviewed),
                          _draftSummaryGroup('当前核对内容', _courses),
                          _draftSummaryGroup(
                            'AI 返回内容',
                            reviewed,
                            expanded: true,
                          ),
                        ],
                      ),
                    ),
                  ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(c, false),
                child: Text(withOCR ? '取消' : '保留当前内容'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(c, true),
                child: Text(
                  withOCR
                      ? '采用'
                      : recheck
                      ? '采用复核结果'
                      : '采用并继续核对',
                ),
              ),
            ],
          ),
        );
        if (useResult != true || !mounted || ticket != _recognitionTicket) {
          return;
        }
      }
      setState(() {
        _beforeAI = _copyCourses(_courses);
        _preparation = prepared;
        _clearFilters();
        _loadCourses();
        if (!withOCR) _portalAICompleted = true;
      });
      ScheduleFeedback.success(context, 'AI 结果已采用，请继续核对');
    } catch (e) {
      if (mounted && ticket == _recognitionTicket) {
        setState(
          () => _error = ScheduleFeedback.message(
            e,
            fallback: 'AI 识别失败，当前核对内容已保留；请检查网络或 Key 后重试。',
          ),
        );
      }
    } finally {
      if (mounted && ticket == _recognitionTicket) {
        setState(() => _stage = _ImportStage.idle);
      }
    }
  }

  String _recognitionCourseKey(Map<String, dynamic> course) {
    final stable = '${course['stableId'] ?? ''}'.trim();
    if (stable.isNotEmpty) return 'stable:$stable';
    final code = '${course['courseCode'] ?? ''}'.trim();
    return jsonEncode([
      code.isEmpty ? 'name' : 'code',
      code.isEmpty ? '${course['name'] ?? ''}'.trim() : code,
      course['section'],
    ]);
  }

  String _fieldText(String key, dynamic raw) {
    if (raw == null || raw == '' || raw is List && raw.isEmpty) return '待定';
    if (key == 'startMinute' || key == 'endMinute') return _clock(raw);
    if (key == 'weeks' && raw is List) {
      final weeks = List<int>.from(raw)..sort();
      return weeks.join('、');
    }
    return '$raw';
  }

  String _recheckName(Map course) => '${course['name'] ?? ''}'
      .replaceAll(RegExp(r'\s+'), '')
      .replaceAll('（', '(')
      .replaceAll('）', ')')
      .replaceFirst(RegExp(r'[-－]\d+$'), '')
      .toLowerCase();

  String _recheckSection(Map course) {
    final explicit = '${course['section'] ?? ''}'.trim();
    return explicit.isNotEmpty
        ? explicit
        : RegExp(
                r'[-－](\d+)$',
              ).firstMatch('${course['name'] ?? ''}'.trim())?.group(1) ??
              '';
  }

  bool _recheckSameCourse(Map before, Map after) {
    var sharedId = false;
    for (final field in ['stableId', 'courseCode']) {
      final left = '${before[field] ?? ''}'.trim().toLowerCase();
      final right = '${after[field] ?? ''}'.trim().toLowerCase();
      if (left.isNotEmpty && right.isNotEmpty) {
        if (left != right) return false;
        sharedId = true;
      }
    }
    final leftSection = _recheckSection(before);
    final rightSection = _recheckSection(after);
    if (leftSection.isNotEmpty &&
        rightSection.isNotEmpty &&
        leftSection != rightSection) {
      return false;
    }
    return sharedId || _recheckName(before) == _recheckName(after);
  }

  // Summarize draft differences with course names and user-facing categories.
  String _recheckDifferenceSummary(List<Map<String, dynamic>> candidates) {
    const courseFields = {
      'name': '课程名称',
      'teacher': '教师',
      'courseCode': '课程编码',
      'section': '教学班',
      'pendingReason': '待定说明',
    };
    const meetingFields = {
      'weekday': '上课时间、日期',
      'weeks': '上课时间、日期',
      'startMinute': '上课时间、日期',
      'endMinute': '上课时间、日期',
      'location': '教室',
      'periodIndex': '上课时间、日期',
      'periodCount': '上课时间、日期',
    };
    final paired = <Map<String, dynamic>>{};
    final changedFields = <String>{};
    final added = <Map<String, dynamic>>[];
    final changed = <Map<String, dynamic>>[];
    for (final candidate in candidates) {
      final candidateKey = _recognitionCourseKey(candidate);
      var matches = _courses
          .where((course) => _recognitionCourseKey(course) == candidateKey)
          .toList();
      final sameKeyCount = candidates
          .where((course) => _recognitionCourseKey(course) == candidateKey)
          .length;
      if (matches.isEmpty && sameKeyCount == 1) {
        // Reserve exact matches, then allow only a unique compatible course.
        // Recognition can add a code or move a class number into the name.
        matches = _courses.where((course) {
          return !paired.contains(course) &&
              _recheckSameCourse(course, candidate) &&
              !candidates.any(
                (item) =>
                    _recognitionCourseKey(item) ==
                    _recognitionCourseKey(course),
              );
        }).toList();
        if (matches.length == 1 &&
            candidates
                    .where((item) => _recheckSameCourse(matches.single, item))
                    .length !=
                1) {
          matches = [];
        }
      }
      if (matches.length != 1 ||
          sameKeyCount != 1 ||
          paired.contains(matches.single)) {
        added.add(candidate);
        continue;
      }
      final before = matches.single;
      paired.add(before);
      final fields = <String>{};
      void addFields(Map left, Map right, Map<String, String> labels) {
        for (final item in labels.entries) {
          String value(Map course) => switch (item.key) {
            'name' => _recheckName(course),
            'section' => _recheckSection(course),
            _ => _fieldText(item.key, course[item.key]),
          };
          final oldValue = value(left);
          final newValue = value(right);
          if (oldValue != newValue) {
            fields.add(item.value);
          }
        }
      }

      addFields(before, candidate, courseFields);
      // Splitting the same weeks into separate rows is not a schedule change.
      List<Map> expandedMeetings(Map course) => [
        for (final meeting in List<Map>.from(course['meetings'] ?? []))
          if ((meeting['weeks'] as List?)?.isNotEmpty ?? false)
            for (final week in meeting['weeks'])
              {
                ...meeting,
                'weeks': [week],
              }
          else
            meeting,
      ];
      final oldMeetings = expandedMeetings(before);
      final newMeetings = expandedMeetings(candidate);
      String meetingKey(Map meeting) => ScheduleImportMeetingDraft.fromJson(
        Map<String, dynamic>.from(meeting),
      ).meetingKey;
      final oldKeys = oldMeetings.map(meetingKey).toSet();
      final newKeys = newMeetings.map(meetingKey).toSet();
      if (oldKeys.length != newKeys.length || !oldKeys.containsAll(newKeys)) {
        final arrangementFields = <String>{};
        for (final item in meetingFields.entries) {
          Set<String> values(List<Map> meetings) => meetings
              .map((meeting) => _fieldText(item.key, meeting[item.key]))
              .toSet();
          final oldValues = values(oldMeetings);
          final newValues = values(newMeetings);
          if (oldValues.length != newValues.length ||
              !oldValues.containsAll(newValues)) {
            arrangementFields.add(item.value);
          }
        }
        fields.addAll(arrangementFields.isEmpty ? {'上课安排'} : arrangementFields);
      }
      if (fields.isNotEmpty) {
        changed.add(candidate);
        changedFields.addAll(fields);
      }
    }
    final removed = _courses
        .where((course) => !paired.contains(course))
        .toList();
    String names(List<Map<String, dynamic>> courses) {
      final labels = courses.take(2).map((course) => '《${course['name']}》');
      return '${labels.join('、')}${courses.length > 2 ? '等 ${courses.length} 门课程' : ''}';
    }

    final parts = [
      if (added.isNotEmpty) '新增${names(added)}',
      if (removed.isNotEmpty) '未保留${names(removed)}',
      if (changed.isNotEmpty) '${names(changed)}的${changedFields.join('、')}有调整',
    ];
    return parts.isEmpty ? '' : '${parts.join('；')}。';
  }

  Widget _recheckDifferenceContent(List<Map<String, dynamic>> reviewed) {
    final summary = _recheckDifferenceSummary(reviewed);
    return SizedBox(
      width: 420,
      child: SingleChildScrollView(
        child: Text(summary.isEmpty ? '本次复核未发现课程安排变化。' : summary),
      ),
    );
  }

  List<Widget> _aiChanges(List<Map<String, dynamic>> candidates) {
    String key(Map<String, dynamic> course) => _recognitionCourseKey(course);

    final paired = <Map<String, dynamic>>{};
    final changes = <Widget>[];
    for (final candidate in candidates) {
      final matches = _courses.where((c) => key(c) == key(candidate)).toList();
      if (matches.length != 1 ||
          candidates.where((c) => key(c) == key(candidate)).length != 1) {
        changes.add(Text('新增或未匹配：${candidate['name']}'));
        continue;
      }
      final before = matches.single;
      paired.add(before);
      final fields = _fieldChanges(before, candidate, const {
        'name': '课程名称',
        'teacher': '教师',
        'courseCode': '课程编码',
        'section': '教学班',
        'pendingReason': '待定说明',
      });
      final oldMeetings = List<Map>.from(before['meetings'] ?? []);
      final newMeetings = List<Map>.from(candidate['meetings'] ?? []);
      if (oldMeetings.length == 1 && newMeetings.length == 1) {
        fields.addAll(
          _fieldChanges(oldMeetings.single, newMeetings.single, const {
            'weekday': '星期',
            'weeks': '周次',
            'startMinute': '开始时间',
            'endMinute': '结束时间',
            'location': '教室',
            'periodIndex': '开始节次',
            'periodCount': '节次跨度',
          }),
        );
      } else {
        String meetingKey(Map meeting) => ScheduleImportMeetingDraft.fromJson(
          Map<String, dynamic>.from(meeting),
        ).meetingKey;
        // Multiple arrangements have no safe positional pairing. Show additions
        // and removals instead of implying that two unrelated rows are the same.
        for (final meeting in oldMeetings) {
          if (!newMeetings.any((m) => meetingKey(m) == meetingKey(meeting))) {
            fields.add(
              Text(
                '原安排未包含：${_summary({
                  'meetings': [meeting],
                })}',
              ),
            );
          }
        }
        for (final meeting in newMeetings) {
          if (!oldMeetings.any((m) => meetingKey(m) == meetingKey(meeting))) {
            fields.add(
              Text(
                'AI 新增安排：${_summary({
                  'meetings': [meeting],
                })}',
              ),
            );
          }
        }
      }
      if (fields.isNotEmpty) {
        changes.add(
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: Text('字段变化 · ${candidate['name']}'),
            initiallyExpanded: true,
            expandedCrossAxisAlignment: CrossAxisAlignment.start,
            children: fields,
          ),
        );
      }
    }
    for (final course in _courses.where((c) => !paired.contains(c))) {
      changes.add(Text('AI 结果未匹配：${course['name']}'));
    }
    return [
      const Text('字段对照', style: TextStyle(fontWeight: FontWeight.w600)),
      const Text('按唯一课程编码或同名课程对照，未匹配项请结合完整内容核对。'),
      if (changes.isEmpty) const Text('未发现课程字段变化。') else ...changes,
      const SizedBox(height: 12),
    ];
  }

  List<Widget> _fieldChanges(
    Map before,
    Map after,
    Map<String, String> labels,
  ) {
    return [
      for (final label in labels.entries)
        if (_fieldText(label.key, before[label.key]) !=
            _fieldText(label.key, after[label.key]))
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(
              '${label.value}\n原：${_fieldText(label.key, before[label.key])}\nAI：${_fieldText(label.key, after[label.key])}',
            ),
          ),
    ];
  }

  Widget _draftSummaryGroup(
    String title,
    List<Map<String, dynamic>> courses, {
    bool expanded = false,
  }) => ExpansionTile(
    title: Text(title),
    tilePadding: EdgeInsets.zero,
    initiallyExpanded: expanded,
    expandedCrossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final course in courses)
        Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${course['name']}',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              if ('${course['teacher'] ?? ''}'.isNotEmpty)
                Text('教师：${course['teacher']}'),
              Text(_summary(course)),
            ],
          ),
        ),
    ],
  );

  Future<void> _cancelRecognition() async {
    final ticket = ++_recognitionTicket;
    try {
      await ScheduleDerivedDataService.channel.invokeMethod(
        'cancelRecognition',
      );
    } catch (_) {
      // The ticket also invalidates a late reply if the native channel closes.
    } finally {
      if (mounted && ticket == _recognitionTicket) {
        setState(() {
          _error =
              _stage == _ImportStage.recheckingPhotos ||
                  _portalAICompleted ||
                  !_hasPortalText
              ? '已取消复核，当前核对内容已保留'
              : '已取消识别，当前核对内容已保留';
          _stage = _ImportStage.idle;
        });
      }
    }
  }

  Future<Map<String, int>?> _chooseBindings(ScheduleImportDiff diff) async {
    final selected = <String, int>{};
    return showDialog<Map<String, int>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: const Text('关联已有课程'),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    '若这些是内置课表中的同一安排，请明确选择对应项。关联会保留原课程 ID 和本地修改。未关联的歧义项保持冲突，不会猜测覆盖。',
                  ),
                  for (final detail in diff.details.where(
                    (d) => d['incoming'] != null,
                  ))
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${detail['name']} · ${_fieldsDescription(detail['incoming'])}',
                          ),
                          DropdownButtonFormField<int>(
                            isExpanded: true,
                            itemHeight: null,
                            initialValue: 0,
                            items: [
                              const DropdownMenuItem(
                                value: 0,
                                child: Text('不关联'),
                              ),
                              for (final row in diff.legacyCandidates)
                                DropdownMenuItem(
                                  value: row['id'] as int,
                                  child: Text(
                                    '${row['name']} · ${_fieldsDescription(row)}',
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                            ],
                            onChanged: (id) => update(() {
                              if (id == null || id == 0) {
                                selected.remove(detail['key']);
                              } else {
                                selected[detail['key'] as String] = id;
                              }
                            }),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('返回核对'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, selected),
              child: const Text('继续查看变化'),
            ),
          ],
        ),
      ),
    );
  }

  String _fieldsDescription(dynamic fields) {
    if (fields == null) return '此次来源中已移除';
    if (fields is List) {
      return fields.isEmpty
          ? '无匹配安排'
          : fields.map(_fieldsDescription).join('；');
    }
    if (fields is! Map) return '';
    final day = fields['week_time'];
    return '${day == null || day == 0 ? '安排待定' : '星期 $day'} · 周次 ${fields['weeks'] ?? '待定'}'
        ' · ${fields['start_time'] == null || fields['start_time'] == 0 ? '钟点待定' : '第 ${fields['start_time']}–${(fields['start_time'] as int) + (fields['time_count'] as int? ?? 0)} 时段'}'
        ' · ${fields['classroom'] ?? '教室待定'} · ${fields['teacher'] ?? '教师待定'}';
  }

  Future<void> _save() async {
    if (_needsPortalAI ||
        _busy ||
        _loadingTables ||
        _courses.isEmpty ||
        _committed) {
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    final model = MainStateModel.of(context);
    setState(() {
      _stage = _ImportStage.comparing;
      _triedSave = true;
      _error = null;
    });
    try {
      if (_school.text.trim().isEmpty || _term.text.trim().isEmpty) {
        throw const FormatException('请填写学校和学期，再查看导入变化。');
      }
      if (_monday == null) throw const FormatException('请选择学期第一周周一');
      final draft = ScheduleImportDraft(
        source: widget.source,
        sourceId: 'school-timetable',
        accountLocalId: widget.accountLocalId,
        school: _school.text.trim(),
        term: _term.text.trim(),
        firstWeekMonday: _monday,
        courses: _courses.map(ScheduleImportCourseDraft.fromJson).toList(),
      );
      draft.requireValid();
      final periods = ScheduleImportService.periodsFor(draft.courses);
      var diff = await ScheduleImportService.preview(
        draft,
        mergeTableId: _target,
        periods: periods,
      );
      if (!mounted) return;
      var bindings = <String, int>{};
      if (diff.legacyCandidates.isNotEmpty) {
        setState(() => _stage = _ImportStage.confirming);
        final choices = await _chooseBindings(diff);
        if (choices == null || !mounted) return;
        bindings = choices;
        setState(() => _stage = _ImportStage.comparing);
        diff = await ScheduleImportService.preview(
          draft,
          mergeTableId: _target,
          periods: periods,
          legacyBindings: bindings,
        );
        if (!mounted) return;
      }
      setState(() => _stage = _ImportStage.confirming);
      final accepted = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('确认导入变化'),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  Text(
                    '${draft.courses.length} 门课程 · ${draft.courses.fold<int>(0, (n, c) => n + c.meetings.length)} 条上课安排',
                  ),
                  const Text('下方变化按安排条数统计，未排课课程各保留一条。'),
                  ScheduleStatusBadge('新增 ${diff.added.length}'),
                  ScheduleStatusBadge('变更 ${diff.changed.length}'),
                  ScheduleStatusBadge('移除 ${diff.removed.length}'),
                  ScheduleStatusBadge('待定 ${diff.pending.length}'),
                  if (diff.conflicts.isNotEmpty)
                    Text(
                      '部分安排与本地修改冲突或无法准确匹配。这些内容会沿用原课表，其余变化正常保存。'
                      '${diff.conflictCourseNames.isEmpty ? '' : '\n涉及课程：${diff.conflictCourseNames.join('、')}'}',
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  if (diff.removed.isNotEmpty)
                    Text(
                      '将移除以下课程中本次未识别到的安排，请对照原课表检查漏课。\n'
                      '${diff.details.where((entry) => entry['incoming'] == null).map((entry) => entry['name']).toSet().join('、')}',
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('返回核对'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('确认保存'),
            ),
          ],
        ),
      );
      if (accepted != true || !mounted) return;
      setState(() => _stage = _ImportStage.saving);
      final result = await ScheduleImportService.commit(
        draft,
        mergeTableId: _target,
        acceptChanges: true,
        expectedReviewToken: diff.reviewToken,
        legacyBindings: bindings,
        periods: periods,
      );
      _committed = true;
      await model.changeclassTable(result.tableId);
      if (mounted &&
          (result.conflicts.isNotEmpty || result.preservedDeleted > 0)) {
        await showDialog<void>(
          context: context,
          builder: (dialog) => AlertDialog(
            scrollable: true,
            title: const Text('导入结果'),
            content: Text(
              [
                if (result.conflicts.isNotEmpty)
                  '部分变化未应用，冲突处已保留本地内容。请核对${diff.conflictCourseNames.isEmpty ? '相关课程' : diff.conflictCourseNames.join('、')}。',
                if (result.preservedDeleted > 0)
                  '此前删除的 ${result.preservedDeleted} 条安排未恢复。',
              ].join('\n'),
            ),
            actions: [
              FilledButton(
                onPressed: () => Navigator.pop(dialog),
                child: const Text('知道了'),
              ),
            ],
          ),
        );
      }
      if (mounted) {
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) {
        setState(
          () => _error = _committed
              ? '课表已保存，但页面未能刷新。请返回设置重新选择该课表。'
              : ScheduleFeedback.message(
                  e,
                  fallback: '保存未完成，请重新查看变化后重试。核对内容已保留。',
                ),
        );
      }
    } finally {
      if (mounted) setState(() => _stage = _ImportStage.idle);
    }
  }

  @override
  Widget build(BuildContext context) => ScheduleDraftGuard(
    discardMessage: widget.imagePaths.isNotEmpty
        ? '离开后将丢失这次识别和核对结果，已选图片会保留在上一步。'
        : '离开后，本次核对的内容不会保留。',
    changed:
        !_committed &&
        ((widget.imagePaths.isNotEmpty && _courses.isNotEmpty) ||
            _schoolEdited ||
            _termEdited ||
            _mondayEdited ||
            _coursesEdited ||
            _portalAICompleted ||
            _beforeAI != null),
    saving: _stage == _ImportStage.saving,
    child: _review(context),
  );

  Widget _review(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(_needsPortalAI ? 'AI 识别网页课表' : '核对导入课表'),
      actions: [
        ImportSourceImagesButton(
          imagePaths: widget.imagePaths,
          enabled: !_busy,
        ),
      ],
    ),
    body: SafeArea(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_error != null)
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      _error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                FilledButton(
                  onPressed:
                      _busy ||
                          _committed ||
                          _loadingTables ||
                          _courses.isEmpty ||
                          _needsPortalAI
                      ? null
                      : _save,
                  child: Text(
                    _committed
                        ? '课表已保存'
                        : switch (_stage) {
                            _ImportStage.idle ||
                            _ImportStage.recognizing ||
                            _ImportStage.recheckingPhotos ||
                            _ImportStage.reviewingAI => '保存课表',
                            _ImportStage.comparing => '正在比较导入变化…',
                            _ImportStage.confirming => '等待确认保存',
                            _ImportStage.saving => '正在保存课表…',
                          },
                  ),
                ),
                if (_tablesFailed)
                  TextButton(
                    onPressed: _loadingTables ? null : _loadTables,
                    child: const Text('重新读取已有课表'),
                  ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.all(20),
              children: [
                const ImportJourney(step: 2),
                for (final message in _preparation.information)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      message,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                for (final warning in _reviewWarnings) ScheduleNotice(warning),
                if (_courses.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: ScheduleSection(
                      '课程清单 · ${_courses.length}',
                      subtitle: '点按课程可修改识别结果与上课安排。',
                    ),
                  ),
                if (_offersOCR || _stage == _ImportStage.recheckingPhotos) ...[
                  if (_stage == _ImportStage.recheckingPhotos)
                    RecognitionProgress(
                      reviewing: true,
                      outlined: true,
                      onCancel: _cancelRecognition,
                    )
                  else
                    OutlinedButton(
                      onPressed: _busy ? null : () => _assist(withOCR: true),
                      child: const Text('AI 复核课表'),
                    ),
                  const Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Text(
                      '如有漏课或字段不全，可用本机识别的图片文字辅助 AI 再核对一次。确认发送后会再次调用 DeepSeek，可能产生费用。',
                    ),
                  ),
                ],
                if (_courses.isEmpty && _hasPortalText)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Text('已读取网页课表原文。点击下方按钮，由 AI 识别课程、周次、时间和教室，再核对保存。'),
                  ),
                if (widget.source == 'school-portal' &&
                    (_hasPortalText || _courses.isNotEmpty))
                  if (_stage == _ImportStage.recognizing)
                    RecognitionProgress(
                      reviewing: _portalAICompleted || !_hasPortalText,
                      onCancel: _cancelRecognition,
                    )
                  else
                    FilledButton(
                      onPressed: _busy ? null : _assist,
                      child: Text(
                        _portalAICompleted
                            ? 'AI 复核课表'
                            : _hasPortalText
                            ? 'AI 识别网页课表'
                            : 'AI 辅助核对课表文字',
                      ),
                    ),
                const SizedBox(height: 16),
                TextField(
                  controller: _school,
                  enabled: !_busy,
                  onChanged: (_) => setState(() {
                    _schoolEdited = true;
                    _applySavedContext();
                  }),
                  decoration: InputDecoration(
                    labelText: '学校',
                    errorText: _triedSave && _school.text.trim().isEmpty
                        ? '请填写学校'
                        : null,
                  ),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _term,
                  enabled: !_busy,
                  onChanged: (_) => setState(() {
                    _termEdited = true;
                    _applySavedContext();
                  }),
                  decoration: InputDecoration(
                    labelText: '学期名称',
                    hintText: '例如：2026 秋季',
                    errorText: _triedSave && _term.text.trim().isEmpty
                        ? '请填写学期'
                        : null,
                  ),
                ),
                if (_metadataNote != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Semantics(
                      liveRegion: true,
                      child: Text(_metadataNote!),
                    ),
                  ),
                const SizedBox(height: 16),
                Semantics(
                  button: _savedMonday == null,
                  label: _savedMonday == null
                      ? '第一周周一'
                      : '第一周周一，沿用已有课表日期，可在管理学期课表中校准',
                  value: _monday == null
                      ? '未选择'
                      : '${_monday!.year}-${_monday!.month}-${_monday!.day}',
                  onTap: _canChooseMonday ? _selectFirstMonday : null,
                  excludeSemantics: true,
                  enabled: _canChooseMonday,
                  child: InkWell(
                    key: const ValueKey('first-week-monday'),
                    borderRadius: BorderRadius.circular(16),
                    onTap: _canChooseMonday ? _selectFirstMonday : null,
                    child: InputDecorator(
                      decoration: InputDecoration(
                        labelText: '第一周周一',
                        helperText: _savedMonday == null
                            ? '用于计算课程日期，请按校历选择，可早于正式开学日。'
                            : '沿用已有课表的日期。如需调整，请在“管理学期课表”中校准。',
                        helperMaxLines: 2,
                        enabled: !_busy,
                        suffixIcon: Icon(
                          _savedMonday == null
                              ? Icons.calendar_today_outlined
                              : Icons.lock_outline,
                        ),
                        errorText: _triedSave && _monday == null
                            ? '请选择学期第一周的周一'
                            : null,
                      ),
                      child: Text(
                        _monday == null
                            ? '选择学校校历中第一周的周一'
                            : '${_monday!.year}-${_monday!.month}-${_monday!.day}',
                        style: TextStyle(
                          color: _monday == null
                              ? Theme.of(context).colorScheme.onSurfaceVariant
                              : null,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                DropdownButtonFormField<int>(
                  isExpanded: true,
                  itemHeight: null,
                  initialValue: _target ?? -1,
                  decoration: const InputDecoration(labelText: '保存到'),
                  items: [
                    const DropdownMenuItem(
                      value: -1,
                      child: Text('按来源和学期自动新建或更新'),
                    ),
                    for (final table in _tables)
                      DropdownMenuItem(
                        value: table['id'] as int,
                        child: Text('合并到 ${table['name']}'),
                      ),
                  ],
                  onChanged: _busy
                      ? null
                      : (v) => setState(() {
                          _target = v == -1 ? null : v;
                          _applySavedContext();
                        }),
                ),
                const SizedBox(height: 16),
                if (_entries.isNotEmpty) ..._courseList(context),
              ],
            ),
          ),
        ],
      ),
    ),
  );
  List<Widget> _courseList(BuildContext context) {
    final words = _search.text.trim().toLowerCase().split(RegExp(r'\s+'));
    final visible = _entries.where((entry) {
      if (_filter == _ReviewFilter.time && entry.timeGaps.isEmpty) return false;
      if (_filter == _ReviewFilter.location && !entry.missingLocation) {
        return false;
      }
      return words.every(entry.keywords.contains);
    }).toList();
    final times = _entries.where((e) => e.timeGaps.isNotEmpty).length;
    final rooms = _entries.where((e) => e.missingLocation).length;
    final filtered =
        _filter != _ReviewFilter.all || _search.text.trim().isNotEmpty;
    final enabled = !_busy && !_committed;
    return [
      if (_entries.length >= 5 || _search.text.isNotEmpty) ...[
        TextField(
          controller: _search,
          enabled: enabled,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            prefixIcon: const Icon(Icons.search_rounded),
            hintText: '查课程、教师、教室或课程编码',
            suffixIcon: _search.text.isEmpty
                ? null
                : IconButton(
                    tooltip: '清空搜索',
                    onPressed: () => setState(_search.clear),
                    icon: const Icon(Icons.cancel_rounded),
                  ),
          ),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 8),
      ],
      if ((_entries.length > 1 && times + rooms > 0) ||
          _filter != _ReviewFilter.all)
        Wrap(
          spacing: 8,
          children: [
            for (final item in {
              _ReviewFilter.all: '全部 ${_entries.length}',
              if (times > 0 || _filter == _ReviewFilter.time)
                _ReviewFilter.time: '核对时间 $times',
              if (rooms > 0 || _filter == _ReviewFilter.location)
                _ReviewFilter.location: '缺地点 $rooms',
            }.entries)
              ChoiceChip(
                selected: _filter == item.key,
                label: Text(item.value),
                onSelected: enabled
                    ? (_) => setState(() => _filter = item.key)
                    : null,
              ),
          ],
        ),
      if (filtered)
        Semantics(
          liveRegion: true,
          child: Text(
            '显示 ${visible.length} 门，保存时包含全部 ${_entries.length} 门',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
      if (visible.isEmpty)
        TextButton.icon(
          onPressed: enabled ? () => setState(_clearFilters) : null,
          icon: const Icon(Icons.filter_alt_off_outlined),
          label: const Text('没有匹配课程，清除筛选'),
        ),
      const SizedBox(height: 8),
      for (final entry in visible)
        Card(
          key: ValueKey('review-course-${entry.index}'),
          margin: const EdgeInsets.only(bottom: 12),
          child: ListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 10,
            ),
            title: Text(
              entry.name,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (entry.timeGaps.isNotEmpty || entry.missingLocation)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final gap in entry.timeGaps)
                          ScheduleStatusBadge(gap, emphasized: true),
                        if (entry.missingLocation)
                          const ScheduleStatusBadge('缺地点'),
                      ],
                    ),
                  ),
                Text(entry.summary),
              ],
            ),
            trailing: const Icon(Icons.edit_outlined),
            onTap: enabled ? () => _edit(entry.index) : null,
          ),
        ),
    ];
  }

  String _summary(Map<String, dynamic> course) =>
      ScheduleImportPresentation.courseSummary(course);
}

String _clock(dynamic minute) => minute is int
    ? '${minute ~/ 60}'.padLeft(2, '0') + ':' + '${minute % 60}'.padLeft(2, '0')
    : '待定';

class _CourseEditor extends StatefulWidget {
  final Map<String, dynamic> course;
  final List<String> imagePaths;
  const _CourseEditor({required this.course, required this.imagePaths});
  @override
  State<_CourseEditor> createState() => _CourseEditorState();
}

class _CourseEditorState extends State<_CourseEditor> {
  late final Map<String, TextEditingController> _fields;
  late final List<Map<String, TextEditingController>> _meetings;
  late final List<int> _displayOrder;
  String? _error;
  bool _showFieldErrors = false;
  bool _changed = false;

  void _update(VoidCallback edit) {
    setState(() {
      edit();
      _changed = true;
      _error = null;
    });
  }

  void _textChanged(String value) {
    if (!_changed || _error != null || _showFieldErrors) {
      _update(() => _showFieldErrors = false);
    }
  }

  Future<void> _removeMeeting(int index, int position) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final remove = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        scrollable: true,
        title: Text('移除安排 ${position + 1}？'),
        content: Text(
          _displayOrder.length == 1
              ? '课程会保留为待安排，之后可以补充新的时间和地点。'
              : '只从本次导入草稿中移除这条安排，其他安排将保留。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('移除安排'),
          ),
        ],
      ),
    );
    if (remove == true && mounted) {
      // Retain source indices and their raw metadata for every remaining row.
      _update(() => _displayOrder.remove(index));
    }
  }

  @override
  void initState() {
    super.initState();
    _fields = {
      for (final k in [
        'name',
        'courseCode',
        'section',
        'teacher',
        'pendingReason',
      ])
        k: TextEditingController(text: '${widget.course[k] ?? ''}'),
    };
    _meetings = (widget.course['meetings'] as List? ?? [])
        .whereType<Map>()
        .map(
          (m) => {
            'weekday': TextEditingController(text: '${m['weekday'] ?? ''}'),
            'weeks': TextEditingController(
              text: (m['weeks'] as List? ?? []).join(','),
            ),
            'startMinute': TextEditingController(
              text: m['startMinute'] == null ? '' : _clock(m['startMinute']),
            ),
            'endMinute': TextEditingController(
              text: m['endMinute'] == null ? '' : _clock(m['endMinute']),
            ),
            'periodLabel': TextEditingController(
              text: '${m['periodLabel'] ?? ''}',
            ),
            'location': TextEditingController(text: '${m['location'] ?? ''}'),
          },
        )
        .toList();
    // Keep source indices attached to controls, even when their display order
    // differs. Do not reorder while the user is typing into an arrangement.
    _displayOrder = ScheduleImportPresentation.meetingOrder(
      (widget.course['meetings'] as List? ?? [])
          .whereType<Map>()
          .map(
            (m) => ScheduleImportMeetingDraft.fromJson(
              Map<String, dynamic>.from(m),
            ),
          )
          .toList(),
    ).toList();
  }

  @override
  void dispose() {
    for (final c in [..._fields.values, ..._meetings.expand((m) => m.values)]) {
      c.dispose();
    }
    super.dispose();
  }

  int? _minute(String s) {
    if (s.trim().isEmpty) return null;
    if (!RegExp(r'^(?:[01]\d|2[0-3]):[0-5]\d$').hasMatch(s)) {
      throw const FormatException('钟点请填 HH:mm');
    }
    final p = s.split(':').map(int.parse).toList();
    return p[0] * 60 + p[1];
  }

  void _done() {
    setState(() => _showFieldErrors = true);
    try {
      final original = (widget.course['meetings'] as List? ?? []);
      final meetings = <Map<String, dynamic>>[];
      final retained = _displayOrder.toSet();
      for (var i = 0; i < _meetings.length; i++) {
        if (!retained.contains(i)) continue;
        final m = _meetings[i];
        final weeks = m['weeks']!.text.trim();
        final old = i < original.length
            ? Map<String, dynamic>.from(original[i])
            : <String, dynamic>{};
        final start = _minute(m['startMinute']!.text),
            end = _minute(m['endMinute']!.text);
        final label = m['periodLabel']!.text.trim();
        final labelChanged = label != '${old['periodLabel'] ?? ''}'.trim();
        final clockChanged =
            start != old['startMinute'] || end != old['endMinute'];
        final preservePeriods = !clockChanged && !labelChanged;
        final raw = Map<String, dynamic>.from(old['raw'] as Map? ?? {});
        if (!preservePeriods) raw.remove('sourcePeriods');
        meetings.add({
          if (i < original.length) ...Map<String, dynamic>.from(original[i]),
          'weekday': m['weekday']!.text.trim().isEmpty
              ? null
              : int.parse(m['weekday']!.text),
          'weeks': weeks.isEmpty
              ? null
              : weeks.split(RegExp('[,， ]+')).map(int.parse).toList(),
          'startMinute': start,
          'endMinute': end,
          'periodLabel': preservePeriods
              ? old['periodLabel']
              : (start != null || label.isEmpty ? null : label),
          'raw': raw,
          'periodIndex': preservePeriods ? old['periodIndex'] : null,
          'periodCount': preservePeriods ? old['periodCount'] : null,
          'location': m['location']!.text,
        });
      }
      final data = {
        ...widget.course,
        for (final e in _fields.entries) e.key: e.value.text.trim(),
        'meetings': meetings,
      };
      if (data['teacher'] != widget.course['teacher']) {
        final raw = Map<String, dynamic>.from(
          widget.course['raw'] as Map? ?? {},
        );
        if (data['teacher'] == '' && widget.course['teacher'] != null) {
          raw['teacherClearedByUser'] = true;
        } else if (data['teacher'] != '') {
          raw.remove('teacherClearedByUser');
        }
        data['raw'] = raw;
      }
      if (meetings.isEmpty && data['pendingReason'] == '') {
        data['pendingReason'] = '安排待定';
      }
      final errors = ScheduleImportCourseDraft.fromJson(data).validate();
      if (errors.isNotEmpty) throw FormatException(errors.join('\n'));
      Navigator.pop(context, data);
    } catch (e) {
      setState(() => _error = '请检查课程名称和起止时间。星期、周次与钟点可保留待定。');
    }
  }

  Future<void> _chooseWeeks(int index) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final current = _meetings[index]['weeks']!.text;
    final selected = current
        .split(RegExp('[,， ]+'))
        .map(int.tryParse)
        .whereType<int>()
        .toSet();
    var rangeEnd = selected.fold<int>(20, (a, b) => a > b ? a : b).clamp(1, 60);
    final result = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, update) => SafeArea(
          child: SizedBox(
            height: MediaQuery.sizeOf(context).height * .72,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '选择周次',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                      IconButton(
                        tooltip: '关闭周次选择',
                        onPressed: () => Navigator.pop(sheetContext),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      const Text('按课表勾选。未选择任何周次时保留待定，快捷选择会替换当前选择。'),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<int>(
                        initialValue: rangeEnd,
                        decoration: const InputDecoration(labelText: '快捷选择范围'),
                        items: [
                          for (var week = 1; week <= 60; week++)
                            DropdownMenuItem(
                              value: week,
                              child: Text('第 1–$week 周'),
                            ),
                        ],
                        onChanged: (v) {
                          if (v != null) update(() => rangeEnd = v);
                        },
                      ),
                      Wrap(
                        spacing: 8,
                        children: [
                          for (final mode in ['全选', '单周', '双周'])
                            TextButton(
                              onPressed: () => update(() {
                                selected.clear();
                                for (var week = 1; week <= rangeEnd; week++) {
                                  if (mode == '全选' ||
                                      (mode == '单周' && week.isOdd) ||
                                      (mode == '双周' && week.isEven)) {
                                    selected.add(week);
                                  }
                                }
                              }),
                              child: Text(mode),
                            ),
                          TextButton(
                            onPressed: () => update(selected.clear),
                            child: const Text('待定'),
                          ),
                        ],
                      ),
                      Wrap(
                        spacing: 8,
                        children: [
                          for (
                            var week = 1;
                            week <=
                                selected.fold<int>(
                                  rangeEnd,
                                  (a, b) => a > b ? a : b,
                                );
                            week++
                          )
                            FilterChip(
                              label: Text('第 $week 周'),
                              selected: selected.contains(week),
                              onSelected: (v) => update(() {
                                if (v) {
                                  selected.add(week);
                                } else {
                                  selected.remove(week);
                                }
                              }),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: FilledButton(
                    onPressed: () {
                      final weeks = selected.toList()..sort();
                      Navigator.pop(sheetContext, weeks.join(','));
                    },
                    child: const Text('确认周次'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (result != null && mounted) {
      _update(() => _meetings[index]['weeks']!.text = result);
    }
  }

  Future<void> _chooseClock(int index, String key) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final field = _meetings[index][key]!;
    final minute = _minute(field.text);
    final result = await showTimePicker(
      context: context,
      helpText: key == 'startMinute' ? '选择开始时间' : '选择结束时间',
      initialTime: TimeOfDay(
        hour: (minute ?? 540) ~/ 60,
        minute: (minute ?? 0) % 60,
      ),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    // Opening or canceling the picker never fills an unknown time.
    if (result != null && mounted) {
      _update(() => field.text = _clock(result.hour * 60 + result.minute));
    }
  }

  Widget _meetingField(int index, String key, String label) {
    final fields = _meetings[index];
    if (key == 'weekday') {
      return Padding(
        padding: const EdgeInsets.only(top: 12),
        child: DropdownButtonFormField<int>(
          initialValue: int.tryParse(fields[key]!.text) ?? 0,
          decoration: const InputDecoration(labelText: '星期'),
          items: [
            const DropdownMenuItem(value: 0, child: Text('待定')),
            for (var day = 1; day <= 7; day++)
              DropdownMenuItem(
                value: day,
                child: Text(
                  '星期${const ['一', '二', '三', '四', '五', '六', '日'][day - 1]}',
                ),
              ),
          ],
          onChanged: (v) => _update(
            () => fields[key]!.text = v == null || v == 0 ? '' : '$v',
          ),
        ),
      );
    }
    final isTime = key == 'startMinute' || key == 'endMinute';
    String? error;
    if (isTime) {
      final start = _minute(fields['startMinute']!.text),
          end = _minute(fields['endMinute']!.text);
      if ((start == null) != (end == null)) {
        error = '请选择完整的起止时间，或清除本组时间。';
      } else if (start != null && end! <= start) {
        error = '结束时间需要晚于开始时间。';
      }
    }
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: TextField(
        controller: fields[key],
        onChanged: _textChanged,
        readOnly: isTime || key == 'weeks',
        onTap: isTime
            ? () => _chooseClock(index, key)
            : key == 'weeks'
            ? () => _chooseWeeks(index)
            : null,
        decoration: InputDecoration(
          labelText: key == 'weeks' ? '上课周次' : label,
          hintText: key == 'weeks' || isTime ? '待定，点击选择' : null,
          errorText: error,
          suffixIcon: isTime
              ? IconButton(
                  tooltip: '清除本组时间',
                  icon: const Icon(Icons.clear),
                  onPressed: () => _update(() {
                    fields['startMinute']!.clear();
                    fields['endMinute']!.clear();
                  }),
                )
              : key == 'weeks'
              ? const Icon(Icons.expand_more)
              : null,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ScheduleDraftGuard(
    changed: _changed,
    saving: false,
    child: _editor(context),
  );

  Widget _editor(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('编辑课程'),
      actions: [ImportSourceImagesButton(imagePaths: widget.imagePaths)],
    ),
    body: SafeArea(
      child: ScheduleForm(
        action: '完成核对',
        onSubmit: _done,
        error: _error,
        children: [
          for (final e in {
            'name': '课程名称',
            'courseCode': '课程编码',
            'section': '教学班',
            'teacher': '教师',
            if (_displayOrder.isEmpty ||
                _fields['pendingReason']!.text.isNotEmpty)
              'pendingReason': '待定原因',
          }.entries)
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: TextField(
                controller: _fields[e.key],
                onChanged: _textChanged,
                decoration: InputDecoration(
                  labelText: e.value,
                  errorText:
                      e.key == 'name' &&
                          _showFieldErrors &&
                          _fields['name']!.text.trim().isEmpty
                      ? '请填写课程名称'
                      : null,
                ),
              ),
            ),
          for (final (position, i) in _displayOrder.indexed)
            Card(
              key: ValueKey('import-meeting-$i'),
              margin: const EdgeInsets.only(bottom: 16),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '安排 ${position + 1}',
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: '移除安排 ${position + 1}',
                          icon: const Icon(Icons.delete_outline_rounded),
                          onPressed: () => _removeMeeting(i, position),
                        ),
                      ],
                    ),
                    for (final e in const {
                      'weekday': '星期（1–7）',
                      'weeks': '周次，用逗号分隔；空白为未知',
                      'periodLabel': '时段（如上午、午间研讨）',
                      'startMinute': '开始 HH:mm',
                      'endMinute': '结束 HH:mm',
                      'location': '教室',
                    }.entries)
                      _meetingField(i, e.key, e.value),
                  ],
                ),
              ),
            ),
          TextButton(
            onPressed: () => _update(() {
              _displayOrder.add(_meetings.length);
              _meetings.add({
                for (final k in [
                  'weekday',
                  'weeks',
                  'startMinute',
                  'endMinute',
                  'periodLabel',
                  'location',
                ])
                  k: TextEditingController(),
              });
            }),
            child: const Text('添加安排'),
          ),
        ],
      ),
    ),
  );
}
