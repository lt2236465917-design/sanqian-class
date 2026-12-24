import 'dart:io';

import '../../../Models/PersonalSchedule.dart';
import '../../../Utils/ScheduleDerivedDataService.dart';

/// Both mobile widgets and the reminder calendar use the active table's
/// dated occurrences, including custom periods and semester adjustments.
class WidgetRefreshHelper {
  static Future<void> refreshAfterCourseAdded() => _refresh();
  static Future<void> refreshAfterCourseDeleted() => _refresh();
  static Future<void> refreshAfterCourseUpdated() => _refresh();
  static Future<void> refreshAfterCoursesImported() => _refresh();
  static Future<void> refreshAfterTableChanged() => _refresh();
  static Future<void> refreshAfterWeekChanged() => _refresh();

  static Future<void> _refresh() async {
    await manualRefresh();
  }

  static Future<bool> manualRefresh() async {
    if (!Platform.isIOS && !Platform.isAndroid) return false;
    try {
      final result =
          await ScheduleDerivedDataService.sync(await loadPersonalSchedule());
      return result['widgetError'] == null;
    } catch (_) {
      // A derived-data failure must not roll back a saved timetable.
      return false;
    }
  }
}
