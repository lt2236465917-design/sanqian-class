import 'package:scoped_model/scoped_model.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/widget_data/utils/widget_refresh_helper.dart';

mixin ClassTableStateModel on Model {
  int? _classTableIndex;

  get classTableIndex => _classTableIndex;

  Future<bool> changeclassTable(int classTableIndex) async {
    SharedPreferences sp = await SharedPreferences.getInstance();
    try {
      if (!await sp.setInt("tableId", classTableIndex)) {
        throw StateError('课表切换未保存，请重试。');
      }
    } catch (_) {
      await sp.reload();
      rethrow;
    }
    _classTableIndex = classTableIndex;
    notifyListeners();

    // 刷新 Widget
    await WidgetRefreshHelper.refreshAfterTableChanged();

    return true;
  }

  Future<int> getClassTable() async {
    SharedPreferences sp = await SharedPreferences.getInstance();
    int? classTableIndex = sp.getInt("tableId");
    if (classTableIndex != null) {
      return classTableIndex;
    }
    return 0;
  }
}
