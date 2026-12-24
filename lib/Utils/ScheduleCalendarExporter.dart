import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:device_calendar/device_calendar.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../Models/PersonalSchedule.dart';
import 'IosCalendar.dart';
import 'SavedCourseFacts.dart';

class CalendarExportException implements Exception {
  final String message;
  final int savedCount;
  final bool permissionDenied;
  const CalendarExportException(
    this.message, {
    this.savedCount = 0,
    this.permissionDenied = false,
  });
}

class ScheduleCalendarExporter {
  static const settingsChannel = MethodChannel('sanqian/settings');
  final CalendarClient calendar;
  final Future<bool> Function()? requestAccess;
  final Future<bool> Function(int)? confirmDuplicateRemoval;

  ScheduleCalendarExporter({
    CalendarClient? calendar,
    this.requestAccess,
    this.confirmDuplicateRemoval,
  }) : calendar = calendar ?? _defaultCalendar();

  static CalendarClient _defaultCalendar() {
    DeviceCalendarPlugin(); // Initializes the time-zone database.
    return Platform.isIOS ? IosCalendar() : PluginCalendar();
  }

  static String _marker(int tableId, String identity) =>
      '[sanqian-export:$tableId:$identity]';

  static bool hasExportRecord(SharedPreferences prefs, int tableId) {
    final stored = prefs.get('calendarExport.$tableId');
    if (stored == null) return false;
    try {
      final state = jsonDecode(stored as String) as Map;
      return (state['events'] as Map).isNotEmpty;
    } catch (_) {
      // An unreadable record cannot rule out remaining calendar events.
      return true;
    }
  }

  // A calendar provider may recycle an ID. Match the exact persisted row,
  // its calendar and the export footer before updating or deleting anything.
  Future<({Map<String, Event> tracked, List<Event> copies})> _ownedEvents(
    String calendarId,
    int tableId,
    Map<String, dynamic> ids,
  ) async {
    final client = calendar;
    final tracked = ids.values.whereType<String>().toList();
    final events =
        ids.isNotEmpty && client is PluginCalendar && Platform.isAndroid
        ? await client.tableExports(calendarId, tableId, tracked)
        : await _eventsById(calendarId, tracked);
    final byId = {
      for (final event in events)
        if (event.calendarId == calendarId && event.eventId != null)
          event.eventId!: event,
    };
    final matches = <String, Event>{};
    for (final entry in ids.entries) {
      final event = byId[entry.value];
      if (event == null) continue;
      final notes = (event.description ?? '').trimRight();
      final footer = notes.split('\n').last;
      final week = entry.key.split(':').last;
      final legacy =
          footer == '来自三千上课 · 第 $week 周' && !notes.contains('[sanqian-export:');
      if (footer == _marker(tableId, entry.key) || legacy) {
        matches[entry.key] = event;
      }
    }
    // Older Android exports could lose sight of later weeks and create copies.
    // Never infer ownership from a common title, or delete a differing copy.
    final originals = {
      for (final entry in matches.entries)
        _marker(tableId, entry.key): entry.value,
    };
    final copies = <Event>[];
    final trackedIds = ids.values.toSet();
    for (final event in byId.values) {
      if (trackedIds.contains(event.eventId)) continue;
      final marker = (event.description ?? '').trimRight().split('\n').last;
      final original = originals[marker];
      if (original != null && _sameContents(original, event)) copies.add(event);
    }
    if (copies.isNotEmpty &&
        await confirmDuplicateRemoval?.call(copies.length) != true) {
      copies.clear();
    }
    return (tracked: matches, copies: copies);
  }

  static bool _sameContents(Event a, Event b) =>
      a.calendarId == b.calendarId &&
      a.title == b.title &&
      (a.location ?? '') == (b.location ?? '') &&
      a.description == b.description &&
      a.start?.millisecondsSinceEpoch == b.start?.millisecondsSinceEpoch &&
      a.end?.millisecondsSinceEpoch == b.end?.millisecondsSinceEpoch;

  Future<int> revoke(PersonalSchedule schedule) async {
    var removed = 0;
    try {
      final prefs = await SharedPreferences.getInstance();
      final key = 'calendarExport.${schedule.tableId}';
      final stored = prefs.getString(key);
      if (stored == null) return 0;
      final state = Map<String, dynamic>.from(jsonDecode(stored) as Map);
      final calendarId = state['calendarId'] as String?;
      final eventIds = Map<String, dynamic>.from(state['events'] as Map? ?? {});
      if (calendarId == null || eventIds.isEmpty) return 0;
      await _ensureAccess();
      final events = await _ownedEvents(calendarId, schedule.tableId, eventIds);
      for (final event in [...events.copies, ...events.tracked.values]) {
        await _deleteOwned(event, removed);
        removed++;
        eventIds.removeWhere((_, id) => id == event.eventId);
        state['events'] = eventIds;
        if (!await prefs.setString(key, jsonEncode(state))) {
          throw CalendarExportException(
            '课程已从日历移除，但无法保存导出记录，请重试。',
            savedCount: removed,
          );
        }
      }
      state['events'] = <String, String>{};
      if (!await prefs.setString(key, jsonEncode(state))) {
        throw CalendarExportException(
          '课程已从日历移除，但无法保存导出记录，请重试。',
          savedCount: removed,
        );
      }
      return removed;
    } on CalendarExportException {
      rethrow;
    } catch (_) {
      throw CalendarExportException(
        '撤销失败，请检查日历权限和系统日历后重试。',
        savedCount: removed,
      );
    }
  }

  Future<void> _ensureAccess() async {
    final permission = await calendar.hasPermissions();
    if (permission.isSuccess && permission.data == true) return;
    final granted = requestAccess != null
        ? await requestAccess!()
        : Platform.isIOS
        ? await settingsChannel.invokeMethod<bool>('requestCalendarAccess') ==
              true
        : (await calendar.requestPermissions()).data == true;
    if (!granted) {
      throw const CalendarExportException(
        '日历权限未开启，请在系统设置中允许访问日历后重试。',
        permissionDenied: true,
      );
    }
  }

  Future<List<Event>> _eventsById(String calendarId, List<String> ids) async {
    final events = <Event>[];
    for (var i = 0; i < ids.length; i += 100) {
      final result = await calendar.retrieveEvents(
        calendarId,
        RetrieveEventsParams(
          eventIds: ids.sublist(i, min(i + 100, ids.length)),
        ),
      );
      if (!result.isSuccess || result.data == null) {
        throw const CalendarExportException('无法核对已导出的课程，请稍后重试。');
      }
      events.addAll(result.data!);
    }
    return events;
  }

  Future<void> _deleteOwned(Event event, int saved) async {
    final deleted = await calendar.deleteOwnedEvent(event);
    if (!deleted.isSuccess || deleted.data != true) {
      throw CalendarExportException('旧课程尚未从系统日历移除，请重试。', savedCount: saved);
    }
  }

  static List<CourseOccurrence> exportable(PersonalSchedule schedule) =>
      schedule.occurrences
          .where(
            (c) => c.start != null && c.end != null && c.end!.isAfter(c.start!),
          )
          .toList();

  Future<int> export(
    PersonalSchedule schedule, {
    bool includeNotes = false,
  }) async {
    final entries = exportable(schedule);
    if (entries.isEmpty) {
      throw const CalendarExportException('没有可导出的课程，请先填写上课日期和起止时间。');
    }
    var saved = 0;
    try {
      await _ensureAccess();
      final prefs = await SharedPreferences.getInstance();
      final key = 'calendarExport.${schedule.tableId}';
      final stored = prefs.getString(key);
      final state = stored == null
          ? <String, dynamic>{}
          : Map<String, dynamic>.from(jsonDecode(stored));
      final calendars = await calendar.retrieveCalendars();
      if (!calendars.isSuccess) {
        throw const CalendarExportException('无法读取系统日历，请稍后重试。');
      }
      String? calendarId = state['calendarId'] as String?;
      final existing = calendars.data!.where(
        (c) => c.id == calendarId && c.isReadOnly != true,
      );
      if (calendarId == null || existing.isEmpty) {
        final created = await calendar.createCalendar(
          '三千上课 · ${schedule.name}',
        );
        if (!created.isSuccess) {
          throw const CalendarExportException('无法创建课程日历，请检查系统日历账户是否可用。');
        }
        calendarId = created.data!;
        state['calendarId'] = calendarId;
        state['events'] = <String, String>{};
        if (!await prefs.setString(key, jsonEncode(state))) {
          throw const CalendarExportException('无法保存导出记录，请稍后重试。');
        }
      }
      final eventIds = Map<String, dynamic>.from(state['events'] as Map? ?? {});
      final wanted = <String>{};
      // Dates can move outside the new semester range. Resolve saved IDs so
      // those events are updated in place rather than duplicated.
      final existingEvents = await _ownedEvents(
        calendarId,
        schedule.tableId,
        eventIds,
      );
      final location = timeZoneDatabase.get('Asia/Shanghai');
      TZDateTime schoolTime(DateTime date) => TZDateTime(
        location,
        date.year,
        date.month,
        date.day,
        date.hour,
        date.minute,
      );
      final factsByCourse = {
        for (final course in schedule.courses)
          course: SavedCourseFacts.fromCourse(course),
      };
      for (final entry in entries) {
        final course = entry.course;
        final facts = factsByCourse[course]!;
        // A course row and teaching week remain stable when its time or room changes.
        final identity =
            '${course.id ?? '${course.name}:${course.weekTime}:${course.startTime}'}:${entry.week}';
        wanted.add(identity);
        final previous = existingEvents.tracked[identity];
        final event = Event(
          calendarId,
          eventId: previous?.eventId,
          title: course.name,
          // Android CalendarProvider rejects updates with a null status.
          status: EventStatus.Confirmed,
          start: schoolTime(entry.start!),
          end: schoolTime(entry.end!),
          location: facts.classroom ?? '',
          description: [
            if (facts.teacher != null) '教师：${facts.teacher}',
            if (includeNotes && (course.info ?? '').trim().isNotEmpty)
              course.info!,
            '来自三千上课 · 第 ${entry.week} 周',
            _marker(schedule.tableId, identity),
          ].join('\n'),
        );
        if (previous != null && _sameContents(previous, event)) {
          saved++;
          continue;
        }
        final client = calendar;
        final result =
            previous != null && client is PluginCalendar && Platform.isAndroid
            ? await client.updateExport(previous, event)
            : await client.createOrUpdateEvent(event);
        if (result == null ||
            !result.isSuccess ||
            (result.data ?? '').isEmpty) {
          throw CalendarExportException(
            '部分课程写入失败，请重试。已导出的课程会更新，不会重复添加。',
            savedCount: saved,
          );
        }
        saved++;
        eventIds[identity] = result.data!;
        state['events'] = eventIds;
        if (!await prefs.setString(key, jsonEncode(state))) {
          throw CalendarExportException(
            '课程已写入，但无法保存导出记录，请先检查系统日历。',
            savedCount: saved,
          );
        }
      }
      final stale = eventIds.keys.where((id) => !wanted.contains(id)).toList();
      if (stale.isNotEmpty) {
        for (final id in stale) {
          final event = existingEvents.tracked[id];
          if (event != null) await _deleteOwned(event, saved);
          eventIds.remove(id);
          state['events'] = eventIds;
          if (!await prefs.setString(key, jsonEncode(state))) {
            throw CalendarExportException(
              '旧课程已从日历移除，但无法保存导出记录，请重试。',
              savedCount: saved,
            );
          }
        }
      }
      for (final copy in existingEvents.copies) {
        await _deleteOwned(copy, saved);
      }
      return saved;
    } on CalendarExportException {
      rethrow;
    } catch (_) {
      throw CalendarExportException(
        '导出失败，请检查日历权限和系统日历账户后重试。',
        savedCount: saved,
      );
    }
  }
}
