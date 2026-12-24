import '../Models/CourseTableModel.dart';
import '../Resources/Config.dart';
import 'ColorUtil.dart';
import 'WeekUtil.dart';

class InitUtil {
  static Future<void> initialize() async {
    // These are independent. Home publishes one snapshot after reading the
    // active table, so widget work never delays the first usable screen.
    await Future.wait([
      checkDataBase(),
      WeekUtil.checkWeek(),
      ColorPool.checkColorPool(),
    ]);
  }

  static Future<void> checkDataBase() async {
    final tables = CourseTableProvider();
    if ((await tables.getAllCourseTable()).isEmpty) {
      await tables.insert(CourseTable(Config.default_class_table));
    }
  }
}
