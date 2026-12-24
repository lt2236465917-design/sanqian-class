import 'dart:convert';

/// A single occurrence extracted from a portal, image or AI response.
///
/// `weeks == null` means that the source did not provide weeks.  An empty
/// list is retained as an explicitly empty/undated value.  The importer never
/// turns either value into "every week".
class ScheduleImportMeetingDraft {
  final int? weekday;
  final List<int>? weeks;
  final int? periodIndex;
  final int? periodCount;
  final int? startMinute;
  final int? endMinute;

  /// A source-provided time band or named session, never an inferred clock.
  final String? periodLabel;
  final String? location;
  final String? sourceReference;
  final Map<String, dynamic> raw;

  ScheduleImportMeetingDraft({
    this.weekday,
    List<int>? weeks,
    this.periodIndex,
    this.periodCount,
    this.startMinute,
    this.endMinute,
    this.periodLabel,
    this.location,
    this.sourceReference,
    Map<String, dynamic>? raw,
  }) : weeks = weeks == null ? null : List.unmodifiable(weeks),
       raw = Map.unmodifiable(raw ?? const {});

  bool get isPending =>
      weekday == null ||
      (weeks == null || weeks!.isEmpty) ||
      (periodIndex == null &&
          (periodLabel ?? '').trim().isEmpty &&
          (startMinute == null || endMinute == null));

  bool get hasClock => startMinute != null && endMinute != null;

  /// Locally read section clocks are usable only while they exactly describe
  /// this meeting. Editing its clock invalidates stale source-axis evidence.
  List<Map<String, int>> get sourcePeriods {
    final value = raw['sourcePeriods'];
    if (!hasClock ||
        periodIndex == null ||
        value is! List ||
        value.isEmpty ||
        value.length != (periodCount ?? 0) + 1 ||
        value.length > 200) {
      return const [];
    }
    final result = <Map<String, int>>[];
    for (var i = 0; i < value.length; i++) {
      final p = value[i];
      if (p is! Map ||
          p['periodIndex'] is! int ||
          p['startMinute'] is! int ||
          p['endMinute'] is! int) {
        return const [];
      }
      final number = p['periodIndex'] as int,
          start = p['startMinute'] as int,
          end = p['endMinute'] as int;
      if (number != periodIndex! + i ||
          number < 1 ||
          number > 200 ||
          start < 0 ||
          end >= 1440 ||
          start >= end ||
          (i > 0 && result.last['endMinute'] != start)) {
        return const [];
      }
      result.add({
        'periodIndex': number,
        'startMinute': start,
        'endMinute': end,
      });
    }
    if (result.first['startMinute'] != startMinute ||
        result.last['endMinute'] != endMinute) {
      return const [];
    }
    return result;
  }

  String get timeDescription {
    String clock(int m) =>
        '${m ~/ 60}'.padLeft(2, '0') + ':' + '${m % 60}'.padLeft(2, '0');
    if (hasClock) {
      final range = '${clock(startMinute!)}–${clock(endMinute!)}';
      if (sourcePeriods.isNotEmpty) {
        final last = periodIndex! + (periodCount ?? 0);
        return '第 $periodIndex${last == periodIndex ? '' : '–$last'} 节 · $range';
      }
      return range;
    }
    if ((periodLabel ?? '').trim().isNotEmpty) {
      return '${periodLabel!.trim()}（具体时间待确认）';
    }
    if (periodIndex != null) {
      final end = periodIndex! + (periodCount ?? 0);
      return '第 $periodIndex${end == periodIndex ? '' : '–$end'} 节（具体时间待确认）';
    }
    return '时间待定';
  }

  List<String> validate([String path = 'meeting']) {
    final errors = <String>[];
    if (weekday != null && (weekday! < 1 || weekday! > 7)) {
      errors.add('$path.weekday must be between 1 and 7');
    }
    if (weeks != null) {
      final invalid = weeks!.where((week) => week < 1 || week > 60);
      if (invalid.isNotEmpty) {
        errors.add('$path.weeks contains an invalid week');
      }
      if (weeks!.toSet().length != weeks!.length) {
        errors.add('$path.weeks contains duplicates');
      }
    }
    if (periodIndex != null && periodIndex! < 1) {
      errors.add('$path.periodIndex must be at least 1');
    }
    if (periodCount != null && periodCount! < 0) {
      errors.add('$path.periodCount must be non-negative');
    }
    if (periodIndex != null && periodIndex! + (periodCount ?? 0) > 200) {
      errors.add('$path period range must not exceed 200');
    }
    if (periodLabel != null &&
        (periodLabel!.trim().isEmpty ||
            periodLabel!.length > 80 ||
            periodLabel!.contains('\n'))) {
      errors.add('$path.periodLabel must be a short non-empty label');
    }
    if (startMinute != null && (startMinute! < 0 || startMinute! >= 24 * 60)) {
      errors.add('$path.startMinute must be between 0 and 1439');
    }
    if (endMinute != null && (endMinute! < 0 || endMinute! >= 24 * 60)) {
      errors.add('$path.endMinute must be between 0 and 1439');
    }
    if (startMinute != null &&
        endMinute != null &&
        endMinute! <= startMinute!) {
      errors.add('$path.endMinute must be after startMinute');
    }
    if ((startMinute != null) != (endMinute != null)) {
      errors.add('$path must provide both startMinute and endMinute');
    }
    return errors;
  }

  /// Content equality only, never a stable meeting ID. A room/time change
  /// is reviewed as a removal and addition, not matched by list position.
  String get meetingKey => jsonEncode([
    weekday,
    weeks == null ? null : (List<int>.from(weeks!)..sort()),
    periodIndex,
    periodCount,
    startMinute,
    endMinute,
    _normalise(location),
    // Keep existing complete-clock keys stable. A label distinguishes coarse
    // sessions; a quotation distinguishes unresolved arrangements, not times.
    if (!hasClock &&
        periodIndex == null &&
        (periodLabel ?? '').trim().isNotEmpty)
      {'periodLabel': _normalise(periodLabel)},
    if (isPending && (sourceReference ?? '').trim().isNotEmpty)
      {'sourceReference': _normalise(sourceReference)},
  ]);

  Map<String, dynamic> toJson() => {
    'weekday': weekday,
    'weeks': weeks,
    'periodIndex': periodIndex,
    'periodCount': periodCount,
    'startMinute': startMinute,
    'endMinute': endMinute,
    'periodLabel': periodLabel,
    'location': location,
    'sourceReference': sourceReference,
    'raw': raw,
  };

  factory ScheduleImportMeetingDraft.fromJson(Map<String, dynamic> json) =>
      ScheduleImportMeetingDraft(
        weekday: _asInt(json['weekday']),
        weeks: _asIntList(json['weeks']),
        periodIndex: _asInt(json['periodIndex']),
        periodCount: _asInt(json['periodCount']),
        startMinute: _asInt(json['startMinute']),
        endMinute: _asInt(json['endMinute']),
        periodLabel: json.containsKey('periodLabel')
            ? _periodLabel(_asString(json['periodLabel']))
            : _sourcePeriodLabel(_asString(json['sourceReference'])),
        location: _firstNonEmpty(
          _asString(json['location']),
          _plainText(json['room']),
          _plainText(json['classroom']),
          _plainText(json['教室']),
          _plainText(json['地点']),
        ),
        sourceReference: _asString(json['sourceReference']),
        raw: _asMap(json['raw']),
      );
}

String? _periodLabel(String? value) {
  final label = value?.trim();
  if (label == null ||
      const ['', '待定', '未知', '待通知', '时间待定', '待安排'].contains(label)) {
    return null;
  }
  return label;
}

/// Only extract explicit time text from this meeting's own quotation. Never
/// use a school, course name, room, or a default timetable to guess a clock.
String? _sourcePeriodLabel(String? source) {
  if (source == null) return null;
  final labels = RegExp(
    r'(?:^|周[一二三四五六日天]|星期[一二三四五六日天]|[\s\-—:：,，;；])'
    r'(上午|下午|早上|早晨|中午|午间|晚上|晚间|全天|早自习|晚自习)(?:课|时段)?'
    r'(?=$|[\s\-—:：,，;；（(\d])',
  ).allMatches(source).map((m) => m.group(1)!).toSet();
  if (labels.length == 1) return labels.single;
  if (labels.length > 1) return null;
  final sections = RegExp(r'第\s*(\d{1,3})\s*(?:[-–—~～至]\s*(\d{1,3}))?\s*节')
      .allMatches(source)
      .map((m) => m.group(0)!.replaceAll(RegExp(r'\s+'), ''))
      .toSet();
  return sections.length == 1 ? sections.single : null;
}

class ScheduleImportCourseDraft {
  final String? stableId;
  final String? courseCode;
  final String name;
  final String? section;
  final String? teacher;
  final List<ScheduleImportMeetingDraft> meetings;
  final String? pendingReason;
  final Map<String, dynamic> raw;

  ScheduleImportCourseDraft({
    this.stableId,
    this.courseCode,
    required this.name,
    this.section,
    this.teacher,
    List<ScheduleImportMeetingDraft>? meetings,
    this.pendingReason,
    Map<String, dynamic>? raw,
  }) : meetings = List.unmodifiable(meetings ?? const []),
       raw = Map.unmodifiable(raw ?? const {});

  String get identity {
    final explicit = _normalise(stableId);
    if (explicit.isNotEmpty) return 'stable:$explicit';
    final code = _normalise(courseCode);
    final sectionValue = _normalise(section);
    if (code.isNotEmpty && sectionValue.isNotEmpty) {
      return 'code:$code|section:$sectionValue';
    }
    if (code.isNotEmpty) return 'code:$code';
    // A content candidate is only an exact-match key, never a stable ID.
    final keys = meetings.map((m) => m.meetingKey).toList()..sort();
    return 'candidate:${jsonEncode([name.trim(), section, teacher, pendingReason, keys])}';
  }

  bool get hasStableIdentity =>
      (stableId ?? '').trim().isNotEmpty ||
      (courseCode ?? '').trim().isNotEmpty;

  bool get isPending =>
      meetings.isEmpty || meetings.any((meeting) => meeting.isPending);

  List<String> validate([String path = 'course']) {
    final errors = <String>[];
    if (name.trim().isEmpty) errors.add('$path.name is required');
    if (meetings.isEmpty && (pendingReason ?? '').trim().isEmpty) {
      errors.add('$path.pendingReason is required when meetings are empty');
    }
    for (var i = 0; i < meetings.length; i++) {
      errors.addAll(meetings[i].validate('$path.meetings[$i]'));
    }
    return errors;
  }

  Map<String, dynamic> toJson() => {
    'stableId': stableId,
    'courseCode': courseCode,
    'name': name,
    'section': section,
    'teacher': teacher,
    'meetings': meetings.map((meeting) => meeting.toJson()).toList(),
    'pendingReason': pendingReason,
    'raw': raw,
  };

  factory ScheduleImportCourseDraft.fromJson(Map<String, dynamic> json) {
    final raw = _asMap(json['raw']);
    final meetings = (json['meetings'] as List? ?? const [])
        .map(
          (meeting) => ScheduleImportMeetingDraft.fromJson(
            Map<String, dynamic>.from(meeting as Map),
          ),
        )
        .toList();
    final courseRoom = _firstNonEmpty(
      _plainText(json['location']),
      _plainText(json['classroom']),
      _plainText(json['教室']),
      _plainText(json['地点']),
    );
    final placed = courseRoom == null
        ? meetings
        : [
            for (final meeting in meetings)
              (meeting.location ?? '').trim().isEmpty
                  ? ScheduleImportMeetingDraft(
                      weekday: meeting.weekday,
                      weeks: meeting.weeks,
                      periodIndex: meeting.periodIndex,
                      periodCount: meeting.periodCount,
                      startMinute: meeting.startMinute,
                      endMinute: meeting.endMinute,
                      periodLabel: meeting.periodLabel,
                      location: courseRoom,
                      sourceReference: meeting.sourceReference,
                      raw: meeting.raw,
                    )
                  : meeting,
          ];
    final sourceText = [
      _plainText(json['sourceLine']),
      _plainText(raw['sourceLine']),
      for (final meeting in placed) _plainText(meeting.sourceReference),
    ].whereType<String>().join('\n');
    final meetingTeachers = <String?>[
      for (final meeting in json['meetings'] as List? ?? const [])
        if (meeting is Map)
          _personName(
            meeting['teacher'] ??
                meeting['教师'] ??
                meeting['老师'] ??
                meeting['任课教师'],
          ),
    ];
    return ScheduleImportCourseDraft(
      stableId: _asString(json['stableId']),
      courseCode: _firstNonEmpty(
        _asString(json['courseCode']),
        _plainText(json['课程编码']),
        _plainText(json['课程代码']),
        _plainText(json['课程号']),
        _plainText(json['code']),
      ),
      name: _asString(json['name']) ?? '',
      section: _firstNonEmpty(
        _asString(json['section']),
        _plainText(json['教学班']),
        _plainText(json['班号']),
      ),
      // The original source stays available for review after a manual clear.
      teacher: raw['teacherClearedByUser'] == true
          ? null
          : _firstNonEmpty(
              _personName(json['teacher']),
              _personName(json['教师']),
              _personName(json['老师']),
              _personName(json['任课教师']),
              _agreed(meetingTeachers),
              _labeledPerson(sourceText),
            ),
      meetings: placed,
      pendingReason: _asString(json['pendingReason']),
      raw: raw,
    );
  }
}

class ScheduleImportDraft {
  final String source;
  final String sourceId;
  final String? accountLocalId;
  final String school;
  final String term;
  final DateTime? firstWeekMonday;
  final List<ScheduleImportCourseDraft> courses;
  final Map<String, dynamic> sourceMetadata;

  ScheduleImportDraft({
    required this.source,
    required this.sourceId,
    this.accountLocalId,
    required this.school,
    required this.term,
    required this.firstWeekMonday,
    required List<ScheduleImportCourseDraft> courses,
    Map<String, dynamic>? sourceMetadata,
  }) : courses = List.unmodifiable(courses),
       sourceMetadata = Map.unmodifiable(sourceMetadata ?? const {});

  String get sourceKey =>
      jsonEncode([source, sourceId, accountLocalId, school, term]);

  List<String> validate() {
    final errors = <String>[];
    if (source.trim().isEmpty) errors.add('source is required');
    if (sourceId.trim().isEmpty) errors.add('sourceId is required');
    if (school.trim().isEmpty) errors.add('school is required');
    if (term.trim().isEmpty) errors.add('term is required');
    if (firstWeekMonday != null &&
        firstWeekMonday!.weekday != DateTime.monday) {
      errors.add('firstWeekMonday must be a Monday');
    }
    if (courses.isEmpty) errors.add('courses must not be empty');
    for (var i = 0; i < courses.length; i++) {
      errors.addAll(courses[i].validate('courses[$i]'));
    }
    return errors;
  }

  Map<String, dynamic> toJson() => {
    'source': source,
    'sourceId': sourceId,
    'accountLocalId': accountLocalId,
    'school': school,
    'term': term,
    'firstWeekMonday': firstWeekMonday?.toIso8601String(),
    'courses': courses.map((c) => c.toJson()).toList(),
    'sourceMetadata': sourceMetadata,
  };

  factory ScheduleImportDraft.fromJson(Map<String, dynamic> json) {
    final rawCourses = json['courses'];
    if (rawCourses is! List || rawCourses.any((c) => c is! Map)) {
      throw const FormatException('courses must be an array of objects');
    }
    return ScheduleImportDraft(
      source: _asString(json['source']) ?? '',
      sourceId: _asString(json['sourceId']) ?? '',
      accountLocalId: _asString(json['accountLocalId']),
      school: _asString(json['school']) ?? '',
      term: _asString(json['term']) ?? '',
      firstWeekMonday: json['firstWeekMonday'] == null
          ? null
          : DateTime.parse(json['firstWeekMonday'] as String),
      courses: rawCourses
          .map(
            (c) => ScheduleImportCourseDraft.fromJson(
              Map<String, dynamic>.from(c as Map),
            ),
          )
          .toList(),
      sourceMetadata: _asMap(json['sourceMetadata']),
    );
  }

  void requireValid() {
    final errors = validate();
    if (errors.isNotEmpty) throw ScheduleImportValidationException(errors);
  }

  /// Dedupe repeated parser output while preserving distinct weeks, times and
  /// rooms. Scalar fields use the first non-empty value; the raw payload from
  /// every duplicate is retained under the first draft's raw map.
  ScheduleImportDraft normalised() {
    final byIdentity = <String, ScheduleImportCourseDraft>{};
    for (final course in courses) {
      final old = byIdentity[course.identity];
      if (old != null &&
          [
            [old.name, course.name],
            [old.teacher, course.teacher],
            [old.section, course.section],
            [old.courseCode, course.courseCode],
          ].any(
            (pair) =>
                _normalise(pair[0]).isNotEmpty &&
                _normalise(pair[1]).isNotEmpty &&
                _normalise(pair[0]) != _normalise(pair[1]),
          )) {
        throw ScheduleImportValidationException([
          'ambiguous identity: ${course.identity}',
        ]);
      }
      byIdentity[course.identity] = old == null
          ? course
          : _mergeCourse(old, course);
    }
    return ScheduleImportDraft(
      source: source,
      sourceId: sourceId,
      accountLocalId: accountLocalId,
      school: school,
      term: term,
      firstWeekMonday: firstWeekMonday,
      courses: byIdentity.values.toList(),
      sourceMetadata: sourceMetadata,
    );
  }
}

class ScheduleImportValidationException implements Exception {
  final List<String> errors;
  ScheduleImportValidationException(Iterable<String> errors)
    : errors = List.unmodifiable(errors);

  @override
  String toString() =>
      'ScheduleImportValidationException: ${errors.join('; ')}';
}

/// Deterministic preparation of model output before the user reviews it.
/// Source names are candidates, not an authoritative or exhaustive answer.
class ScheduleRecognitionPreparation {
  final List<Map<String, dynamic>> courses;
  final List<String> warnings;
  final List<String> information;
  final List<String> missingCourses;
  final List<String> extraCourses;
  final bool hasStructuralAnomaly;
  final bool shouldOfferOCR;

  const ScheduleRecognitionPreparation({
    required this.courses,
    this.warnings = const [],
    this.information = const [],
    this.missingCourses = const [],
    this.extraCourses = const [],
    this.hasStructuralAnomaly = false,
    this.shouldOfferOCR = false,
  });
}

ScheduleRecognitionPreparation prepareScheduleRecognition(
  Iterable<Map<String, dynamic>> rawCourses, {
  required String source,
  Iterable<String> expectedCourseNames = const [],
}) {
  final parsed = rawCourses.map(ScheduleImportCourseDraft.fromJson).toList();
  for (final course in parsed) {
    final errors = course.validate();
    if (errors.isNotEmpty) throw ScheduleImportValidationException(errors);
  }
  final groups = <ScheduleImportCourseDraft>[];
  for (final incoming in parsed) {
    // Consider the entire response, so an unknown teacher appearing first
    // cannot be assigned to one of two parallel classes by input order.
    final index = groups.indexWhere((existing) {
      if (!_recognitionCompatible(existing, incoming)) return false;
      if (_recognitionIdentity(existing) == _recognitionIdentity(incoming)) {
        return true;
      }
      return !parsed.any(
        (other) =>
            (_recognitionCompatible(other, incoming) &&
                !_recognitionCompatible(other, existing)) ||
            (_recognitionCompatible(other, existing) &&
                !_recognitionCompatible(other, incoming)),
      );
    });
    if (index < 0) {
      groups.add(incoming);
    } else {
      groups[index] = _mergeRecognitionCourses(groups[index], incoming);
    }
  }
  // meetingKey includes every schedule field, including null and empty weeks.
  // Never treat an unknown field as a wildcard or fill it from another row.
  final canonical = groups
      .map(
        (course) => _mergeRecognitionCourses(
          course,
          ScheduleImportCourseDraft(name: course.name),
        ),
      )
      .toList();
  final warnings = <String>[];
  // Native evidence checks also cover identity fields. A complete timetable
  // can still have an uncertain course title or teaching section.
  final evidenceWarnings = <String>{};
  final information = <String>{};
  for (final course in parsed) {
    final reason = (course.pendingReason ?? '').trim();
    // Exact teacher-only source notes may be informational; mixed or uncertain
    // notes still warn. Null teacher alone is never proof that the image omitted it.
    final compactReason = reason.replaceAll(RegExp(r'\s+'), '');
    final teacherOnlyNote =
        const [
          '原图未提供教师',
          '原课表未提供教师',
          '教师未提供',
          '教师信息未提供',
        ].contains(compactReason) ||
        RegExp(
          r'^(?:原图|原课表)?教师(?:栏|字段)?(?:为|是|显示|标为)?(?:占位符)?[-—–]+[。.]?$',
        ).hasMatch(compactReason);
    final missingAtSource =
        (course.teacher ?? '').trim().isEmpty &&
        (course.raw['sourceMissingTeacher'] == true || teacherOnlyNote);
    if (missingAtSource) {
      information.add('“${course.name}”：原课表未提供教师，可按已识别的安排保存。');
    }
    final batchMessages = course.raw['batchRecognitionWarnings'];
    if (batchMessages is List) {
      evidenceWarnings.addAll(
        batchMessages.whereType<String>().where(
          (message) => message.trim().isNotEmpty,
        ),
      );
    }
    final messages = course.raw['recognitionWarnings'];
    if (messages is List) {
      for (final message in messages.whereType<String>()) {
        if (message.trim().isNotEmpty) {
          evidenceWarnings.add('“${course.name}”：${message.trim()}');
        }
      }
    }
    if (!course.isPending &&
        (course.pendingReason ?? '').trim().isNotEmpty &&
        course.pendingReason != '缺少钟点，请核对原课表' &&
        !(missingAtSource && teacherOnlyNote) &&
        (messages is! List || messages.isEmpty)) {
      evidenceWarnings.add('“${course.name}”：${course.pendingReason!.trim()}');
    }
  }
  warnings.addAll(evidenceWarnings);
  final merged = parsed.length - canonical.length;
  final removed =
      parsed.fold<int>(0, (n, c) => n + c.meetings.length) -
      canonical.fold<int>(0, (n, c) => n + c.meetings.length);
  if (merged > 0) {
    warnings.add('已合并 $merged 项重复课程；请核对合并后的课程和安排。');
  }
  if (removed > 0) {
    warnings.add('已去除 $removed 条完全重复的上课安排；不同周次、时段和地点仍保留。');
  }
  final names = <String, List<ScheduleImportCourseDraft>>{};
  for (final course in canonical) {
    names.putIfAbsent(_recognitionName(course.name), () => []).add(course);
  }
  final ambiguous = names.values
      .where((rows) => rows.length > 1)
      .map((rows) => rows.first.name)
      .toList();
  if (ambiguous.isNotEmpty) {
    warnings.add(
      '同名课程的身份或待定安排有歧义，已分别保留：${ambiguous.join('、')}。请核对教师、教学班和课程编码。',
    );
  }
  final expected = <String, String>{
    for (final name in expectedCourseNames)
      if (name.trim().isNotEmpty) _recognitionName(name): name.trim(),
  };
  // Portal grids append the teaching section to the name (for example,
  // "英语-1"). Accept that candidate only when the extracted section agrees;
  // never strip numeric suffixes from actual course names or merge identities.
  bool matchesCandidate(String key, ScheduleImportCourseDraft course) =>
      key == _recognitionName(course.name) ||
      (_recognitionField(course.section).isNotEmpty &&
          key == _recognitionName('${course.name}-${course.section}'));
  final missing = expected.keys
      .where((key) => !canonical.any((course) => matchesCandidate(key, course)))
      .map((key) => expected[key]!)
      .toList();
  // An absent local candidate list means coverage is unknown, not that all
  // model courses are extra. Unparsed webpage rows can legitimately add names.
  final extra = expected.isEmpty
      ? <String>[]
      : canonical
            .where(
              (course) =>
                  !expected.keys.any((key) => matchesCandidate(key, course)),
            )
            .map((course) => course.name)
            .toSet()
            .toList();
  if (missing.isNotEmpty) {
    warnings.add('来源候选中有课程未出现在识别结果中：${missing.join('、')}。请对照原课表检查是否漏课。');
  }
  if (extra.isNotEmpty) {
    warnings.add('以下课程未出现在来源候选中：${extra.join('、')}。候选可能不完整，请核对是否为额外课程。');
  }
  final coarse = canonical
      .where(
        (course) => course.meetings.any(
          (meeting) => !meeting.isPending && !meeting.hasClock,
        ),
      )
      .length;
  if (coarse > 0) {
    warnings.add('有 $coarse 门课程已保留时段或节次，具体钟点待确认；不会据此生成定时提醒。');
  }
  final pending = canonical.where((course) => course.isPending).length;
  if (pending > 0) {
    warnings.add('有 $pending 门课程包含待定安排，缺失信息未自动补全，请核对。');
  }
  final referenceConflicts = canonical
      .where((course) => course.meetings.any(_conflictsWithQuotedWeekday))
      .map((course) => course.name)
      .toList();
  for (final name in referenceConflicts) {
    warnings.add('“$name”的部分周次或星期与 AI 引用的原文不一致，请对照原课表核对。原安排已保留，未自动改写。');
  }
  final overlaps = <String>[];
  for (var i = 0; i < canonical.length; i++) {
    for (var j = i + 1; j < canonical.length; j++) {
      final first = canonical[i], second = canonical[j];
      if (_recognitionName(first.name) == _recognitionName(second.name)) {
        continue;
      }
      final overlapsInTime = first.meetings.any(
        (a) => second.meetings.any(
          (b) =>
              !a.isPending &&
              !b.isPending &&
              a.weekday == b.weekday &&
              a.startMinute != null &&
              a.endMinute != null &&
              b.startMinute != null &&
              b.endMinute != null &&
              a.startMinute! < b.endMinute! &&
              b.startMinute! < a.endMinute! &&
              a.weeks!.any(b.weeks!.contains),
        ),
      );
      if (overlapsInTime) {
        overlaps.add(
          '“${first.name}”与“${second.name}”存在同周同时段重叠。请核对是否混入不同课表，两个课程的安排均已保留。',
        );
      }
    }
  }
  warnings.addAll(overlaps);
  final anomaly =
      evidenceWarnings.isNotEmpty ||
      merged > 0 ||
      removed > 0 ||
      ambiguous.isNotEmpty ||
      missing.isNotEmpty ||
      extra.isNotEmpty ||
      pending > 0 ||
      referenceConflicts.isNotEmpty ||
      overlaps.isNotEmpty;
  return ScheduleRecognitionPreparation(
    courses: canonical.map((course) => course.toJson()).toList(),
    warnings: List.unmodifiable(warnings),
    information: List.unmodifiable(information),
    missingCourses: List.unmodifiable(missing),
    extraCourses: List.unmodifiable(extra),
    hasStructuralAnomaly: anomaly,
    shouldOfferOCR: source == 'photos' && anomaly,
  );
}

// Model quotations are not an independent source of truth. Only flag a
// contradiction; never rewrite dates from a quotation that may itself be wrong.
bool _conflictsWithQuotedWeekday(ScheduleImportMeetingDraft meeting) {
  if (meeting.weekday == null || meeting.weeks == null) return false;
  final reference = meeting.sourceReference;
  if (reference == null) return false;
  final quotedDays = <int, Set<int>>{};
  final pattern = RegExp(
    r'(\d{1,2}(?:\s*[-–—~～,，、]\s*\d{1,2})*)\s*(?:周|星期)\s*([一二三四五六日天])(?=$|[^\u3400-\u9fff]|上午|下午|晚上|晚间|早上|中午|全天)',
  );
  for (final match in pattern.allMatches(reference)) {
    final day = '一二三四五六日天'.indexOf(match.group(2)!) + 1;
    for (final segment in match.group(1)!.split(RegExp(r'[,，、]'))) {
      final bounds = segment.split(RegExp(r'[-–—~～]'));
      final start = int.parse(bounds.first.trim());
      final end = int.parse(bounds.last.trim());
      if (start < 1 || end > 60 || end < start) continue;
      for (var week = start; week <= end; week++) {
        quotedDays.putIfAbsent(week, () => {}).add(day == 8 ? 7 : day);
      }
    }
  }
  return meeting.weeks!.any(
    (week) =>
        quotedDays.containsKey(week) &&
        !quotedDays[week]!.contains(meeting.weekday),
  );
}

ScheduleImportCourseDraft _mergeRecognitionCourses(
  ScheduleImportCourseDraft first,
  ScheduleImportCourseDraft second,
) {
  final meetings = <String, ScheduleImportMeetingDraft>{};
  for (final meeting in [...first.meetings, ...second.meetings]) {
    // Two unknown times may be different morning/afternoon occurrences.
    // They are not proven duplicates even when all known fields match.
    final key = meeting.isPending
        ? '${meeting.meetingKey}:pending:${meetings.length}'
        : meeting.meetingKey;
    final old = meetings[key];
    meetings[key] = old == null
        ? meeting
        : ScheduleImportMeetingDraft(
            weekday: old.weekday,
            weeks: old.weeks,
            periodIndex: old.periodIndex,
            periodCount: old.periodCount,
            startMinute: old.startMinute,
            endMinute: old.endMinute,
            periodLabel: old.periodLabel,
            location: old.location,
            sourceReference: old.sourceReference ?? meeting.sourceReference,
            raw: _mergeRaw(old.raw, {
              ...meeting.raw,
              if (meeting.sourceReference != null)
                'sourceReference': meeting.sourceReference,
            }),
          );
  }
  return ScheduleImportCourseDraft(
    name: first.name.trim(),
    stableId: _firstNonEmpty(first.stableId, second.stableId),
    courseCode: _firstNonEmpty(first.courseCode, second.courseCode),
    section: _firstNonEmpty(first.section, second.section),
    teacher: _firstNonEmpty(first.teacher, second.teacher),
    pendingReason: _firstNonEmpty(first.pendingReason, second.pendingReason),
    meetings: meetings.values.toList(),
    raw: _mergeRaw(first.raw, second.raw),
  );
}

// Comparing a follow-up with the current review is not a truth check. It
// makes losses visible before replacement, including lost meetings of a
// course whose name remains present. Expand weeks so regrouping is harmless.
List<String> scheduleRecognitionReplacementWarnings(
  Iterable<Map<String, dynamic>> previous,
  Iterable<Map<String, dynamic>> replacement,
) {
  Set<String> occurrences(Iterable<Map<String, dynamic>> courses) => {
    for (final json in courses)
      for (final meeting in ScheduleImportCourseDraft.fromJson(json).meetings)
        for (final week
            in (meeting.weeks?.isNotEmpty ?? false)
                ? meeting.weeks!.cast<int?>()
                : <int?>[null])
          jsonEncode([
            _recognitionName(json['name'] as String),
            week,
            meeting.weekday,
            meeting.periodIndex,
            meeting.periodCount,
            meeting.startMinute,
            meeting.endMinute,
            meeting.periodLabel,
            _normalise(meeting.location),
          ]),
  };
  final before = occurrences(previous);
  final after = occurrences(replacement);
  final lost = before.difference(after).length;
  final replacementNames = replacement
      .map((course) => _recognitionName(course['name'] as String))
      .toSet();
  final missingNames = previous
      .where(
        (course) => !replacementNames.contains(
          _recognitionName(course['name'] as String),
        ),
      )
      .map((course) => course['name'] as String)
      .toSet();
  return [
    if (missingNames.isNotEmpty)
      '复核结果未保留当前课程：${missingNames.join('、')}。请对照原课表检查，包括完全待定的课程。',
    if (lost > 0) '复核结果有 $lost 条原有安排未保留或字段发生变化（按周展开）；请检查漏课、周次、时间和地点后再决定是否采用。',
  ];
}

/// A later recognition often leaves teacher, class, code, or room empty.
/// Keep a value the user already reviewed when the new result does not
/// replace it with a different explicit value. Conflicting identities stay
/// untouched, and unknown times are never copied across meetings.
List<Map<String, dynamic>> preserveReviewedFields(
  Iterable<Map<String, dynamic>> previous,
  Iterable<Map<String, dynamic>> replacement,
) {
  final prior = previous.map(ScheduleImportCourseDraft.fromJson).toList();
  return replacement.map(ScheduleImportCourseDraft.fromJson).map((next) {
    final matches = prior
        .where((old) => _sameReviewedCourse(old, next))
        .toList();
    if (matches.length != 1) return next.toJson();
    final old = matches.single;
    return ScheduleImportCourseDraft(
      name: next.name,
      stableId: _firstNonEmpty(next.stableId, old.stableId),
      courseCode: _firstNonEmpty(next.courseCode, old.courseCode),
      section: _firstNonEmpty(next.section, old.section),
      teacher: _firstNonEmpty(next.teacher, old.teacher),
      pendingReason: next.pendingReason,
      meetings: [
        for (final meeting in next.meetings)
          _keepReviewedRoom(meeting, old.meetings),
      ],
      raw: next.raw,
    ).toJson();
  }).toList();
}

bool _sameReviewedCourse(
  ScheduleImportCourseDraft first,
  ScheduleImportCourseDraft second,
) {
  if (_recognitionName(first.name) != _recognitionName(second.name)) {
    return false;
  }
  for (final pair in [
    [first.stableId, second.stableId],
    [first.courseCode, second.courseCode],
    [first.section, second.section],
  ]) {
    final left = _recognitionField(pair[0]);
    final right = _recognitionField(pair[1]);
    if (left.isNotEmpty && right.isNotEmpty && left != right) return false;
  }
  return true;
}

ScheduleImportMeetingDraft _keepReviewedRoom(
  ScheduleImportMeetingDraft meeting,
  List<ScheduleImportMeetingDraft> previous,
) {
  if ((meeting.location ?? '').trim().isNotEmpty) return meeting;
  if (meeting.weekday == null ||
      meeting.startMinute == null ||
      meeting.endMinute == null) {
    return meeting;
  }
  final rooms = previous
      .where(
        (old) =>
            old.weekday == meeting.weekday &&
            old.startMinute == meeting.startMinute &&
            old.endMinute == meeting.endMinute &&
            (old.location ?? '').trim().isNotEmpty,
      )
      .map((old) => old.location!.trim())
      .toSet();
  if (rooms.length != 1) return meeting;
  return ScheduleImportMeetingDraft(
    weekday: meeting.weekday,
    weeks: meeting.weeks,
    periodIndex: meeting.periodIndex,
    periodCount: meeting.periodCount,
    startMinute: meeting.startMinute,
    endMinute: meeting.endMinute,
    periodLabel: meeting.periodLabel,
    location: rooms.single,
    sourceReference: meeting.sourceReference,
    raw: meeting.raw,
  );
}

String _recognitionName(String value) => _recognitionField(value);
String _recognitionField(String? value) =>
    _normalise(value).replaceAll(RegExp(r'\s+'), '').replaceAll('，', ',');

List<String> _recognitionFields(ScheduleImportCourseDraft course) => [
  _recognitionField(course.stableId),
  _recognitionField(course.courseCode),
  _recognitionField(course.section),
  _recognitionField(course.teacher),
];

String _recognitionIdentity(ScheduleImportCourseDraft course) => jsonEncode([
  _recognitionName(course.name),
  ..._recognitionFields(course),
  course.meetings.isEmpty,
]);

bool _recognitionCompatible(
  ScheduleImportCourseDraft first,
  ScheduleImportCourseDraft second,
) {
  if (_recognitionName(first.name) != _recognitionName(second.name) ||
      first.meetings.isEmpty != second.meetings.isEmpty) {
    return false;
  }
  final left = _recognitionFields(first);
  final right = _recognitionFields(second);
  for (var i = 0; i < left.length; i++) {
    if (left[i].isNotEmpty && right[i].isNotEmpty && left[i] != right[i]) {
      return false;
    }
  }
  return true;
}

String _normalise(String? value) => (value ?? '').trim().toLowerCase();
String? _asString(dynamic value) => value?.toString();
String? _plainText(dynamic value) {
  if (value is! String) return null;
  final text = value.trim();
  return text.isEmpty ? null : text;
}

const _notAPersonName = {'待定', '未知', '无', '暂无', '自行安排', '自行联系', 'null'};

String? _personName(dynamic value) {
  final text = _plainText(value);
  if (text == null || _notAPersonName.contains(text)) return null;
  return text;
}

String? _agreed(Iterable<String?> values) {
  final names = values.map(_personName).whereType<String>().toSet();
  if (names.length != 1) return null;
  return names.single;
}

String? _labeledPerson(String text) {
  final match = RegExp(
    r'(?:任课教师|教师|老师)\s*[:：]\s*([^\n,，;；\s]{1,20})',
  ).allMatches(text);
  return _agreed(match.map((found) => found.group(1)));
}

int? _asInt(dynamic value) {
  if (value == null) return null;
  if (value is int) return value;
  throw const FormatException('Expected an integer or null');
}

List<int>? _asIntList(dynamic value) {
  if (value == null) return null;
  if (value is! List || value.any((item) => item is! int)) {
    throw const FormatException('Expected an integer array or null');
  }
  return List<int>.from(value);
}

Map<String, dynamic> _asMap(dynamic value) =>
    value is Map ? Map<String, dynamic>.from(value) : <String, dynamic>{};

ScheduleImportCourseDraft _mergeCourse(
  ScheduleImportCourseDraft first,
  ScheduleImportCourseDraft second,
) {
  return _mergeRecognitionCourses(first, second);
}

String? _firstNonEmpty(
  String? first,
  String? second, [
  String? third,
  String? fourth,
  String? fifth,
  String? sixth,
]) {
  for (final value in [first, second, third, fourth, fifth, sixth]) {
    if (value != null && value.trim().isNotEmpty) return value;
  }
  return first ?? second;
}

// Preserve all image/token evidence when identical courses appear in several
// images. Other raw fields retain both conflicting values under alternatives.
Map<String, dynamic> _mergeRaw(
  Map<String, dynamic> first,
  Map<String, dynamic> second,
) {
  final result = <String, dynamic>{...first};
  final alternatives = <String, dynamic>{};
  for (final entry in second.entries) {
    final old = result[entry.key];
    if (old is List && entry.value is List) {
      final values = <String, dynamic>{};
      for (final item in [...old, ...entry.value as List]) {
        values[jsonEncode(item)] = item;
      }
      result[entry.key] = values.values.toList();
    } else {
      if (old != null && jsonEncode(old) != jsonEncode(entry.value)) {
        alternatives[entry.key] = [old, entry.value];
      } else {
        result[entry.key] = entry.value;
      }
    }
  }
  if (alternatives.isNotEmpty) result['mergeAlternatives'] = alternatives;
  return result;
}
