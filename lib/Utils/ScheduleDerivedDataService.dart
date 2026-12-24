import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../Models/PersonalSchedule.dart';
import 'ClassTimeUtil.dart';
import 'ScheduleCalendarReminders.dart';
import 'SavedCourseFacts.dart';

class ScheduleDerivedDataService {
  static const channel = MethodChannel('sanqian/schedule_import');
  static Future<void> _tail = Future.value();
  static int _request = 0;
  static ({int table, int minute, String events, String leads})? _published;

  static String _revision(String content) {
    var value = 2166136261;
    for (final byte in utf8.encode(content)) {
      value = ((value ^ byte) * 16777619) & 0xffffffff;
    }
    return value.toRadixString(16);
  }

  static Map<String, dynamic> snapshot(PersonalSchedule schedule) =>
      _prepare(schedule).payload;

  static ({Map<String, dynamic> payload, String events}) _prepare(
    PersonalSchedule schedule,
  ) {
    int shanghaiInstant(DateTime local) => DateTime.utc(
      local.year,
      local.month,
      local.day,
      local.hour,
      local.minute,
    ).subtract(ClassTimeUtil.schoolOffset).millisecondsSinceEpoch;
    final rooms = {
      for (final course in schedule.courses)
        course: SavedCourseFacts.fromCourse(course).classroom ?? '',
    };
    final events =
        schedule.occurrences
            .where(
              (e) =>
                  e.course.id != null &&
                  e.start != null &&
                  e.end != null &&
                  e.end!.isAfter(e.start!),
            )
            .map(
              (e) => {
                'id': '${schedule.tableId}.${e.course.id}.${e.week}',
                'courseId': e.course.id,
                'tableId': schedule.tableId,
                'title': e.course.name ?? '',
                'classroom': rooms[e.course],
                'startMs': shanghaiInstant(e.start!),
                'endMs': shanghaiInstant(e.end!),
                'clockRange': e.clockRange ?? '',
              },
            )
            .toList()
          ..sort(
            (a, b) => (a['startMs'] as int).compareTo(b['startMs'] as int),
          );
    final encoded = jsonEncode(events);
    return (
      events: encoded,
      payload: <String, dynamic>{
        'schemaVersion': 1,
        'tableId': schedule.tableId,
        'tableName': schedule.name,
        'timeZone': 'Asia/Shanghai',
        'revision': _revision(encoded),
        'generatedAtMs': DateTime.now().millisecondsSinceEpoch,
        'occurrences': events,
      },
    );
  }

  static Future<void> syncInBackground(
    PersonalSchedule schedule, {
    bool force = false,
  }) async {
    try {
      await _enqueue(schedule, background: !force);
    } catch (_) {
      // The next foreground sync retries. Explicit sync actions still surface
      // failures on their settings pages without affecting the saved courses.
    }
  }

  static Future<Map<String, dynamic>> sync(PersonalSchedule schedule) =>
      _enqueue(schedule, background: false);

  static Future<Map<String, dynamic>> _enqueue(
    PersonalSchedule schedule, {
    required bool background,
  }) {
    final request = ++_request;
    final previous = _tail;
    final operation = () async {
      await previous;
      final preferences = await SharedPreferences.getInstance();
      final active = preferences.getInt('tableId');
      // Resume, widget navigation and returning from a nested editor may all
      // arrive together. Only a queued background refresh can be superseded.
      if (background &&
          (request != _request ||
              (active != null && schedule.tableId != active))) {
        return <String, dynamic>{};
      }
      final leads = [
        15,
        180,
        1440,
      ].where((n) => preferences.getBool('reminder_$n') ?? false).toList();
      final prepared = _prepare(schedule);
      final data = prepared.payload..['leadMinutes'] = leads;
      // Compare the exact exported rows, not just a hash. Reminder cutoffs
      // advance on minute boundaries. Explicit syncs and failures always retry.
      final signature = (
        table: schedule.tableId,
        minute: (data['generatedAtMs'] as int) ~/ 60000,
        events: prepared.events,
        leads: leads.join(','),
      );
      if (background && _published == signature) return <String, dynamic>{};
      _published = null;
      Map<String, dynamic> widget = {};
      try {
        widget =
            await channel.invokeMapMethod<String, dynamic>(
              'syncDerivedData',
              data,
            ) ??
            {};
      } on MissingPluginException {
        // Tests and platforms without the native import plugin.
      }
      final result = await ScheduleCalendarReminders().sync(
        List<Map<String, dynamic>>.from(data['occurrences'] as List),
        leads,
      );
      if (result['synced'] == true) {
        try {
          await channel.invokeMethod('clearLegacyReminders');
        } on MissingPluginException {
          // This platform has no legacy reminder queue.
        }
      }
      if (widget['widgetError'] != null) {
        result['widgetError'] = widget['widgetError'];
      }
      final saved = await preferences.setString(
        'reminder_status',
        jsonEncode(result),
      );
      if (saved &&
          result['synced'] == true &&
          result['widgetError'] == null &&
          result['notice'] == null) {
        _published = signature;
      }
      return result;
    }();
    _tail = operation.then<void>((_) {}, onError: (Object _) {});
    return operation;
  }
}
