import 'dart:convert';

import '../Models/CourseModel.dart';
import 'ScheduleImportService.dart';

/// Fields the day, week, and month detail can show.
///
/// A column value of null means the import never wrote it, so the original
/// recognition stored beside the row can still supply it. An empty string is a
/// value the user cleared and is left empty.
class SavedCourseFacts {
  final String? teacher;
  final String? classroom;
  final String? courseCode;
  final String? section;

  const SavedCourseFacts({
    this.teacher,
    this.classroom,
    this.courseCode,
    this.section,
  });

  factory SavedCourseFacts.fromCourse(Course course) {
    final metadata = _sourceMetadata(course);
    final storedCourse = metadata['original_course'];
    final original = storedCourse is Map ? storedCourse : const {};
    return SavedCourseFacts(
      teacher: _writtenOrRecovered(course.teacher, _text(original['teacher'])),
      classroom: _writtenOrRecovered(
        course.classroom,
        _originalRoom(metadata['original_meeting'], original['meetings']),
      ),
      courseCode: _writtenOrRecovered(
        course.classNumber,
        _text(original['courseCode']),
      ),
      section: _text(original['section']),
    );
  }

  String get teacherLabel =>
      (teacher ?? '').trim().isEmpty ? '教师待定' : teacher!.trim();

  String get classroomLabel =>
      (classroom ?? '').trim().isEmpty ? '地点待定' : classroom!.trim();
}

Map<String, dynamic> _sourceMetadata(Course course) {
  try {
    final data = jsonDecode(course.data ?? '{}');
    if (data is! Map) return {};
    final metadata = data[ScheduleImportService.rowMetadataKey];
    if (metadata is Map) return Map<String, dynamic>.from(metadata);
    return {
      'original_course': {'section': data['local_section']},
    };
  } on FormatException {
    return {};
  }
}

String? _originalRoom(dynamic meeting, dynamic meetings) {
  if (meeting is Map) return _text(meeting['location']);
  // Without row-level evidence, a room is safe only if every original
  // meeting agrees, including meetings whose location is still unknown.
  if (meetings is! List) return null;
  final rooms = meetings
      .map((item) => item is Map ? _text(item['location']) : null)
      .toSet();
  return rooms.length == 1 ? rooms.single : null;
}

String? _writtenOrRecovered(String? column, String? recovered) {
  if (column == null) return recovered;
  final written = column.trim();
  return written.isEmpty ? null : written;
}

String? _text(dynamic value) {
  if (value is! String) return null;
  final text = value.trim();
  return text.isEmpty ? null : text;
}
