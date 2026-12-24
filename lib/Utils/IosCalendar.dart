import 'dart:collection';
import 'dart:io';
import 'package:device_calendar/device_calendar.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/services.dart';

UnmodifiableListView<Event> _decodeCalendarEvents(dynamic raw) =>
    UnmodifiableListView(
      (raw as List).map((item) {
        final event = Map<String, dynamic>.from(item);
        // StandardMessageCodec does not retain the nested dictionary key type.
        event['reminders'] = (event['reminders'] as List? ?? [])
            .map((r) => Map<String, dynamic>.from(r))
            .toList();
        return Event.fromJson(event);
      }),
    );

/// Uses one EventKit store for both the current iOS permission API and writes.
class IosCalendar implements ReminderCalendarClient {
  static const _channel = MethodChannel('sanqian/settings');
  Future<Result<T>> _call<T>(
    String method,
    Map<String, Object?> args,
    T Function(dynamic) decode,
  ) async {
    try {
      return Result<T>()
        ..data = decode(await _channel.invokeMethod(method, args));
    } on PlatformException catch (e) {
      return Result<T>()..errors.add(ResultError(500, e.message ?? e.code));
    }
  }

  @override
  Future<Result<bool>> requestPermissions() =>
      _call('requestCalendarAccess', {}, (v) => v as bool);
  @override
  Future<Result<bool>> hasPermissions() =>
      _call('calendarHasAccess', {}, (v) => v as bool);
  @override
  Future<Result<UnmodifiableListView<Calendar>>> retrieveCalendars() => _call(
    'calendarList',
    {},
    (v) => UnmodifiableListView(
      (v as List).map((c) => Calendar.fromJson(Map<String, dynamic>.from(c))),
    ),
  );
  @override
  Future<Result<String>> createCalendar(
    String? calendarName, {
    Color? calendarColor,
    String? localAccountName,
  }) => _call('calendarCreate', {
    'name': calendarName,
    'localOnly': localAccountName != null,
  }, (v) => v as String);
  @override
  Future<Result<UnmodifiableListView<Event>>> retrieveEvents(
    String? calendarId,
    RetrieveEventsParams? retrieveEventsParams,
  ) => _call('calendarEvents', {
    'calendarId': calendarId,
    'from': retrieveEventsParams?.startDate?.millisecondsSinceEpoch.toDouble(),
    'to': retrieveEventsParams?.endDate?.millisecondsSinceEpoch.toDouble(),
    'eventIds': retrieveEventsParams?.eventIds,
  }, _decodeCalendarEvents);
  @override
  Future<Result<String>?> createOrUpdateEvent(Event? event) =>
      _call('calendarSaveEvent', {
        'calendarId': event!.calendarId,
        'eventId': event.eventId,
        'title': event.title,
        'location': event.location,
        'description': event.description,
        'start': event.start!.millisecondsSinceEpoch.toDouble(),
        'end': event.end!.millisecondsSinceEpoch.toDouble(),
        if (event.reminders != null)
          'reminders': event.reminders!.map((r) => r.minutes).toList(),
      }, (v) => v as String);
  @override
  Future<Result<bool>> deleteOwnedEvent(Event event) =>
      _call('calendarDeleteEvent', {
        'calendarId': event.calendarId,
        'eventId': event.eventId,
        'description': event.description,
      }, (v) => v == true);
}

abstract class ReminderCalendarClient implements CalendarClient {}

abstract class CalendarClient {
  Future<Result<bool>> hasPermissions();
  Future<Result<bool>> requestPermissions();
  Future<Result<UnmodifiableListView<Calendar>>> retrieveCalendars();
  Future<Result<String>> createCalendar(
    String? calendarName, {
    Color? calendarColor,
    String? localAccountName,
  });
  Future<Result<UnmodifiableListView<Event>>> retrieveEvents(
    String? calendarId,
    RetrieveEventsParams? retrieveEventsParams,
  );
  Future<Result<String>?> createOrUpdateEvent(Event? event);
  Future<Result<bool>> deleteOwnedEvent(Event event);
}

class PluginCalendar implements ReminderCalendarClient {
  static const _channel = MethodChannel('sanqian/schedule_import');
  Future<List<Event>> tableExports(
    String calendarId,
    int tableId,
    List<String> ids,
  ) async {
    final rows = await _channel.invokeListMethod<dynamic>('calendarEvents', {
      'calendarId': calendarId,
      'exportTableId': tableId,
      'eventIds': ids,
    });
    if (rows == null) throw StateError('calendar_read');
    return _decodeCalendarEvents(rows);
  }

  Future<Result<String>> updateExport(Event previous, Event updated) async {
    final saved = await _channel.invokeMethod<bool>('updateCalendarExport', {
      'calendarId': previous.calendarId,
      'eventId': previous.eventId,
      'previousDescription': previous.description,
      'previousStart': previous.start!.millisecondsSinceEpoch,
      'previousEnd': previous.end!.millisecondsSinceEpoch,
      'title': updated.title ?? '',
      'location': updated.location ?? '',
      'description': updated.description,
      'start': updated.start!.millisecondsSinceEpoch,
      'end': updated.end!.millisecondsSinceEpoch,
    });
    if (saved != true) {
      return Result<String>()..errors.add(const ResultError(409, '日程已变化'));
    }
    return Result<String>()..data = previous.eventId!;
  }

  final DeviceCalendarPlugin _plugin = DeviceCalendarPlugin();
  @override
  Future<Result<bool>> hasPermissions() => _plugin.hasPermissions();
  @override
  Future<Result<bool>> requestPermissions() => _plugin.requestPermissions();
  @override
  Future<Result<UnmodifiableListView<Calendar>>> retrieveCalendars() =>
      _plugin.retrieveCalendars();
  @override
  Future<Result<String>> createCalendar(
    String? calendarName, {
    Color? calendarColor,
    String? localAccountName,
  }) => _plugin.createCalendar(
    calendarName,
    calendarColor: calendarColor,
    localAccountName: localAccountName,
  );
  @override
  Future<Result<UnmodifiableListView<Event>>> retrieveEvents(
    String? calendarId,
    RetrieveEventsParams? retrieveEventsParams,
  ) async {
    if (!Platform.isAndroid) {
      return _plugin.retrieveEvents(calendarId, retrieveEventsParams);
    }
    try {
      // A missing event is treated as a request to create it. A failed read
      // must therefore be surfaced, never converted to an empty result.
      final rows = await _channel.invokeListMethod<dynamic>('calendarEvents', {
        'calendarId': calendarId,
        'eventIds': retrieveEventsParams?.eventIds,
        'from': retrieveEventsParams?.startDate?.millisecondsSinceEpoch,
        'to': retrieveEventsParams?.endDate?.millisecondsSinceEpoch,
      });
      if (rows == null) throw StateError('calendar_read');
      return Result<UnmodifiableListView<Event>>()
        ..data = _decodeCalendarEvents(rows);
    } catch (_) {
      return Result<UnmodifiableListView<Event>>()
        ..errors.add(const ResultError(500, '无法核对系统日历'));
    }
  }

  @override
  Future<Result<String>?> createOrUpdateEvent(Event? event) =>
      _plugin.createOrUpdateEvent(event);

  @override
  Future<Result<bool>> deleteOwnedEvent(Event event) async {
    final current = await retrieveEvents(
      event.calendarId,
      RetrieveEventsParams(eventIds: [event.eventId!]),
    );
    if (!current.isSuccess) {
      return Result<bool>()..errors.addAll(current.errors);
    }
    if (current.data!.isEmpty) return Result<bool>()..data = true;
    List<int> alarms(Event item) =>
        (item.reminders ?? [])
            .map((alarm) => alarm.minutes)
            .whereType<int>()
            .toList()
          ..sort();
    if (current.data!.any(
      (e) =>
          e.calendarId != event.calendarId ||
          e.title != event.title ||
          e.start?.millisecondsSinceEpoch !=
              event.start?.millisecondsSinceEpoch ||
          e.end?.millisecondsSinceEpoch != event.end?.millisecondsSinceEpoch ||
          (e.location ?? '') != (event.location ?? '') ||
          !listEquals(alarms(e), alarms(event)) ||
          e.description != event.description,
    )) {
      return Result<bool>()
        ..errors.add(const ResultError(409, 'Event ownership changed'));
    }
    return _plugin.deleteEvent(event.calendarId, event.eventId);
  }
}
