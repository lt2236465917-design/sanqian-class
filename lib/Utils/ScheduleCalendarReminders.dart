import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:device_calendar/device_calendar.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'IosCalendar.dart';

/// Reconciles dated occurrences, never weekly recurrence rules or a rolling queue.
/// The journal is persisted before writes so interrupted saves can be rediscovered.
class ScheduleCalendarReminders {
  static const stateKey = 'calendarReminders.v1';
  final ReminderCalendarClient calendar;
  final DateTime Function() now;

  ScheduleCalendarReminders({
    ReminderCalendarClient? calendar,
    DateTime Function()? now,
  }) : calendar = calendar ?? defaultCalendar(),
       now = now ?? DateTime.now;

  static ReminderCalendarClient defaultCalendar() {
    DeviceCalendarPlugin(); // Initializes the time-zone database.
    return Platform.isIOS ? IosCalendar() : PluginCalendar();
  }

  static Future<bool> requestPermission() async {
    final result = await defaultCalendar().requestPermissions();
    return result.isSuccess && result.data == true;
  }

  Future<Map<String, dynamic>> sync(
    List<Map<String, dynamic>> occurrences,
    List<int> leads,
  ) async {
    var count = 0, supplements = 0;
    Map<String, dynamic> status({
      String? message,
      bool denied = false,
      String? notice,
    }) => {
      'mode': 'calendar',
      'synced': message == null,
      'count': count,
      'supplements': supplements,
      'failed': message == null ? 0 : 1,
      'permission': denied ? 'denied' : 'authorized',
      if (message != null) 'message': message,
      if (notice != null) 'notice': notice,
    };
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(stateKey);
      final state = saved == null
          ? <String, dynamic>{}
          : Map<String, dynamic>.from(jsonDecode(saved));
      final instant = now().millisecondsSinceEpoch;
      final activeLeads =
          leads.where((v) => const [15, 180, 1440].contains(v)).toSet().toList()
            ..sort();
      final desired = <String, Map<String, dynamic>>{};
      for (final entry in occurrences) {
        final start = entry['startMs'] as int;
        final end = entry['endMs'] as int;
        final pending = activeLeads
            .where((m) => start - m * 60000 > instant)
            .toList();
        if (end > start && pending.isNotEmpty) {
          desired[entry['id'] as String] = {...entry, 'leads': pending};
        }
      }
      final journal = Map<String, String>.from(state['events'] as Map? ?? {});
      // Keep the old IDs until migration has actually removed their events.
      // A new calendar can contain the same course keys as the previous one.
      final previous = <String, Map<String, String>>{
        for (final entry in (state['previousCalendars'] as Map? ?? {}).entries)
          entry.key as String: Map<String, String>.from(entry.value as Map),
      };
      final pending = state['pendingInsert'] as Map?;
      // An empty journal alone is not proof of cleanup: the calendar may
      // have committed a write before its ID reached us.
      if (desired.isEmpty &&
          (state.isEmpty ||
              (state['clean'] == true &&
                  journal.isEmpty &&
                  previous.isEmpty &&
                  pending == null))) {
        return status();
      }
      final permission = await calendar.hasPermissions();
      if (!permission.isSuccess || permission.data != true) {
        return status(denied: true, message: '请允许访问日历后重试，旧提醒可能仍然生效。');
      }
      Future<void> persist() async {
        if (!await prefs.setString(stateKey, jsonEncode(state))) {
          throw const _CalendarFailure('无法保存日历同步记录，请重试。');
        }
      }

      if (state['owner'] == null) {
        state['owner'] = List.generate(
          16,
          (_) => Random.secure().nextInt(256).toRadixString(16).padLeft(2, '0'),
        ).join();
        await persist();
      }
      final owner = state['owner'] as String;
      final prefix = '[sanqian-reminder:$owner:';
      String? keyOf(Event e) {
        final line = (e.description ?? '').split('\n').last;
        return line.startsWith(prefix) && line.endsWith(']')
            ? line.substring(prefix.length, line.length - 1)
            : null;
      }

      final name = '三千上课 · 上课提醒 · ${owner.substring(0, 8)}';
      const localAccountName = '三千上课本机提醒';
      var known = List<Calendar>.from(
        _require(await calendar.retrieveCalendars(), '无法读取系统日历，请重试。'),
      );
      bool writable(Calendar c) => c.id != null && c.isReadOnly != true;
      bool dedicated(Calendar c) =>
          c.name == name || c.accountName == localAccountName;
      bool holiday(Calendar c) {
        final label = '${c.name ?? ''} ${c.accountType ?? ''}'.toLowerCase();
        return label.contains('节假日') ||
            label.contains('生日') ||
            label.contains('holiday') ||
            label.contains('birthday');
      }

      Calendar? findId(List<Calendar> list, String? id) {
        for (final c in list) {
          if (id != null && c.id == id) return c;
        }
        return null;
      }

      Calendar? firstWritable(List<Calendar> list) {
        final options = list.where((c) => writable(c) && !holiday(c)).toList();
        for (final c in options) {
          if (c.accountType == 'LOCAL') return c;
        }
        for (final c in options) {
          if (c.isDefault == true) return c;
        }
        return options.isEmpty ? null : options.first;
      }

      final rememberedId = state['calendarId'] as String?;
      final remembered = findId(known, rememberedId);
      Calendar? target;
      // Android may relabel the calendar this app created and still leave it writable.
      if (remembered != null &&
          writable(remembered) &&
          (remembered.accountType == 'LOCAL' ||
              dedicated(remembered) ||
              state['calendarMode'] == 'fallback')) {
        target = remembered;
      }
      for (final c in known) {
        if (target == null && writable(c) && dedicated(c)) target = c;
      }
      if (target == null && desired.isNotEmpty) {
        if (state['unwritableCalendarId'] == null) {
          final id = _require(
            await calendar.createCalendar(
              name,
              localAccountName: localAccountName,
            ),
            '无法创建本机提醒日历，请先检查系统日历是否可用。',
          );
          known = List<Calendar>.from(
            _require(await calendar.retrieveCalendars(), '无法核对提醒日历，请重试。'),
          );
          final created = findId(known, id);
          if (created != null && writable(created)) {
            target = created;
          } else {
            state['unwritableCalendarId'] = id;
            await persist();
            target = firstWritable(known);
          }
        } else {
          target = firstWritable(known);
        }
        if (target == null) {
          throw const _CalendarFailure('系统里没有可写入的日历，请在系统日历中添加日历后重试。');
        }
      }
      // Revocation needs no new destination. A renamed cloud calendar is
      // still the source of the IDs we must verify before removing anything.
      final calendarId = desired.isEmpty
          ? rememberedId ?? target?.id
          : target!.id!;
      final recoverLegacy =
          saved != null &&
          desired.isNotEmpty &&
          (state['clean'] == null || rememberedId == null) &&
          (rememberedId == null
              ? dedicated(target!)
              : rememberedId == calendarId) &&
          state['from'] != null &&
          state['to'] != null;
      if (desired.isNotEmpty && target != null) {
        if (rememberedId != null && rememberedId != calendarId) {
          if (journal.isNotEmpty) previous[rememberedId] = Map.of(journal);
          journal
            ..clear()
            ..addAll(previous.remove(calendarId) ?? {});
        }
        state['calendarId'] = calendarId;
        final ownedCalendar =
            target.accountType == 'LOCAL' || dedicated(target);
        state['calendarMode'] = ownedCalendar ? 'dedicated' : 'fallback';
        if (ownedCalendar) state.remove('unwritableCalendarId');
      }
      state['events'] = journal;
      state['previousCalendars'] = previous;
      // A failed read must not prevent discovery of a legacy interrupted
      // write on retry. Only mark migration complete after reconciliation.
      if (recoverLegacy) {
        state.remove('clean');
      } else {
        state['clean'] = false;
      }
      for (final entry in desired.values) {
        final from = (entry['startMs'] as int) - 86400000;
        final to = (entry['endMs'] as int) + 86400000;
        state['from'] = min(state['from'] as int? ?? from, from);
        state['to'] = max(state['to'] as int? ?? to, to);
      }
      await persist(); // The recovery range must exist before the first event save.
      final byKey = <String, Event>{};
      final untracked = <String, List<Event>>{};
      final migrated = <Event>[];
      final locked = <String>{};
      String notes(String key) => '由三千上课自动维护，请在 App 内修改课程和提醒。\n$prefix$key]';

      Future<void> collectCalendar(Calendar host) async {
        final id = host.id!;
        final ids = id == calendarId
            ? journal
            : previous[id] ?? <String, String>{};
        final recovering = pending != null && pending['calendarId'] == id;
        final readOnly = !writable(host);
        if (id != calendarId &&
            ids.isEmpty &&
            !recovering &&
            !(readOnly && dedicated(host))) {
          return;
        }

        final rows = <String, Event>{};
        Future<void> collect(RetrieveEventsParams params) async {
          final result = await calendar.retrieveEvents(id, params);
          if (readOnly &&
              !recovering &&
              (!result.isSuccess || result.data == null)) {
            locked.add(id);
            return;
          }
          final events = _require(result, '无法核对已写入的提醒，请重试。');
          for (final e in events) {
            if (e.eventId != null && e.calendarId == id && keyOf(e) != null) {
              rows[e.eventId!] = e;
            }
          }
        }

        if ((recovering ||
                readOnly ||
                (id == calendarId && desired.isNotEmpty)) &&
            state['from'] != null &&
            state['to'] != null) {
          // EventKit limits date-range queries. Only the destination, an
          // interrupted write or a locked reminder calendar needs a scan.
          var from = state['from'] as int;
          final end = state['to'] as int;
          while (from < end) {
            final to = min(from + 365 * 86400000, end);
            await collect(
              RetrieveEventsParams(
                startDate: DateTime.fromMillisecondsSinceEpoch(from),
                endDate: DateTime.fromMillisecondsSinceEpoch(to),
              ),
            );
            from = to;
          }
        }
        final missing = ids.values
            .where((id) => !rows.containsKey(id))
            .toList();
        for (var i = 0; i < missing.length; i += 100) {
          await collect(
            RetrieveEventsParams(
              eventIds: missing.sublist(i, min(i + 100, missing.length)),
            ),
          );
        }

        if (recovering) {
          // Only a newly appeared match to this exact interrupted insert can
          // supply a missing ID. A copy present before the attempt is private.
          final key = pending['key'] as String;
          final before = pending['before'] as List;
          final matches = rows.values
              .where(
                (e) =>
                    !before.contains(e.eventId) &&
                    e.description == notes(key) &&
                    e.title == pending['title'] &&
                    (e.location ?? '') == pending['location'] &&
                    e.start?.millisecondsSinceEpoch == pending['start'] &&
                    e.end?.millisecondsSinceEpoch == pending['end'],
              )
              .toList();
          if (matches.length > 1) {
            throw const _CalendarFailure('有多条相同的提醒，无法确认原日程，请核对系统日历后重试。');
          }
          if (matches.isNotEmpty) {
            ids[key] = matches.single.eventId!;
            if (id != calendarId) previous[id] = ids;
          }
        }

        for (final e in rows.values) {
          final key = keyOf(e)!;
          final tracked = ids[key] == e.eventId;
          if (readOnly) {
            if (tracked || dedicated(host)) locked.add(id);
          } else if (tracked) {
            if (id == calendarId) {
              byKey[key] = e;
            } else {
              migrated.add(e);
            }
          } else if (id == calendarId) {
            (untracked[key] ??= []).add(e);
          }
        }
      }

      for (final host in known) {
        if (host.id != null) await collectCalendar(host);
      }
      if (pending != null) {
        state.remove('pendingInsert');
        await persist();
      }
      final kept = <String>{};
      final zone = timeZoneDatabase.get('Asia/Shanghai');
      Set<int> alarms(Event e) =>
          (e.reminders ?? []).map((r) => r.minutes).whereType<int>().toSet();
      bool sameContent(Event a, Event b) =>
          a.title == b.title &&
          (a.location ?? '') == (b.location ?? '') &&
          a.description == b.description &&
          a.start?.millisecondsSinceEpoch == b.start?.millisecondsSinceEpoch &&
          a.end?.millisecondsSinceEpoch == b.end?.millisecondsSinceEpoch;
      Future<Event> save(
        String key,
        Map<String, dynamic> entry,
        List<int> minutes, {
        bool supplement = false,
      }) async {
        var prior = byKey[key];
        final label = minutes.first == 1440
            ? '24 小时'
            : minutes.first == 180
            ? '3 小时'
            : '15 分钟';
        final event = Event(
          calendarId,
          eventId: prior?.eventId,
          // These are confirmed course occurrences, including on update.
          status: EventStatus.Confirmed,
          title: '${entry['title']}${supplement ? ' · 提前$label提醒' : ''}',
          location: entry['classroom'] as String?,
          description: notes(key),
          start: TZDateTime.fromMillisecondsSinceEpoch(
            zone,
            entry['startMs'] as int,
          ),
          end: TZDateTime.fromMillisecondsSinceEpoch(
            zone,
            entry['endMs'] as int,
          ),
          reminders: minutes.map((m) => Reminder(minutes: m)).toList(),
        );
        final wanted = minutes.toSet();
        // Older versions persisted only a recovery range. Recover one exact
        // match on the original destination, never a substitute for a known ID.
        if (prior == null && recoverLegacy && !journal.containsKey(key)) {
          final matches = (untracked[key] ?? const <Event>[])
              .where(
                (e) => sameContent(e, event) && wanted.containsAll(alarms(e)),
              )
              .toList();
          if (matches.length == 1) {
            prior = matches.single;
            event.eventId = prior.eventId;
            journal[key] = prior.eventId!;
            await persist();
          }
        }
        if (prior != null &&
            sameContent(prior, event) &&
            alarms(prior).length == wanted.length &&
            alarms(prior).containsAll(wanted)) {
          kept.add(prior.eventId!);
          return prior;
        }
        if (prior == null) {
          state['pendingInsert'] = {
            'calendarId': calendarId,
            'key': key,
            'title': event.title,
            'location': event.location ?? '',
            'start': event.start!.millisecondsSinceEpoch,
            'end': event.end!.millisecondsSinceEpoch,
            'before': [
              for (final e in untracked[key] ?? const <Event>[]) e.eventId,
            ],
          };
          await persist();
        }
        final id = _require(
          await calendar.createOrUpdateEvent(event),
          '部分提醒写入失败，请重试；已写入的提醒会核对后更新。',
        );
        journal[key] = id;
        state.remove('pendingInsert');
        await persist();
        final readback = _require(
          await calendar.retrieveEvents(
            calendarId,
            RetrieveEventsParams(eventIds: [id]),
          ),
          '无法核对提醒是否保存，请重试。',
        );
        final matches = readback
            .where(
              (e) =>
                  e.eventId == id &&
                  e.calendarId == calendarId &&
                  keyOf(e) == key,
            )
            .toList();
        if (matches.length != 1 || !sameContent(matches.single, event)) {
          throw const _CalendarFailure('系统日历未完整保存课程，请重试。');
        }
        final stored = matches.single;
        if (alarms(stored).any((m) => !wanted.contains(m))) {
          throw const _CalendarFailure('系统日历保存的提醒时间与设置不一致，请检查日历后重试。');
        }
        kept.add(id);
        return stored;
      }

      for (final entry in desired.entries) {
        final minutes = List<int>.from(entry.value['leads'] as List);
        final primary = await save(entry.key, entry.value, minutes);
        final missing = minutes.where((m) => !alarms(primary).contains(m));
        // Some calendars truncate alarms. Keep one dated supplementary event for
        // each missing lead, and verify that its single alarm was actually saved.
        for (final lead in missing) {
          final extra = await save('${entry.key}/lead/$lead', entry.value, [
            lead,
          ], supplement: true);
          if (!alarms(extra).contains(lead)) {
            throw const _CalendarFailure('当前系统日历无法保存课程提醒，请检查日历设置后重试。');
          }
          supplements++;
        }
        count += minutes.length;
      }
      // The footer survives copying. Only a verified ID in its own calendar
      // is eligible for automatic cleanup, never another copy of the marker.
      for (final e in [
        ...migrated,
        ...byKey.values.where((e) => !kept.contains(e.eventId)),
      ]) {
        if (!_require(await calendar.deleteOwnedEvent(e), '旧课程提醒尚未完全撤销，请重试。')) {
          throw const _CalendarFailure('旧课程提醒尚未完全撤销，请重试。');
        }
      }
      if (!locked.contains(calendarId)) {
        journal.removeWhere((key, id) => !kept.contains(id));
      }
      previous.removeWhere((id, _) => !locked.contains(id));
      state['clean'] = desired.isEmpty && locked.isEmpty;
      if (state['clean'] == true) {
        state.remove('from');
        state.remove('to');
      }
      await persist();
      if (desired.isEmpty && locked.isNotEmpty) {
        return status(message: '上课提醒日历已无法修改，请在系统日历中删除只读的“三千上课”日历里的旧提醒。');
      }
      return status(
        notice: locked.isEmpty
            ? null
            : '有一份上课提醒日历已经不能修改，旧提醒可能还在。请到系统日历删除只读的“三千上课”日历，避免和这次的提醒重复。',
      );
    } on _CalendarFailure catch (e) {
      return status(message: e.message);
    } catch (_) {
      return status(message: '提醒未同步，旧设置可能仍然生效，请重试。');
    }
  }

  T _require<T>(Result<T>? result, String message) {
    if (result == null || !result.isSuccess || result.data == null) {
      throw _CalendarFailure(message);
    }
    return result.data as T;
  }
}

class _CalendarFailure implements Exception {
  final String message;
  const _CalendarFailure(this.message);
}
