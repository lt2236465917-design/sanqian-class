import 'package:scoped_model/scoped_model.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sanqian_class/Utils/ThemeUtil.dart';
import '../../Resources/Constant.dart';
import '../../Resources/CourseCardBackground.dart';

mixin ThemeStateModel on Model {
  static const _backgroundKey = 'courseCardBackground';
  CourseCardBackground _cardBackground = CourseCardBackground.water;
  bool _savingBackground = false;
  CourseCardBackground get cardBackground => _cardBackground;
  bool get savingBackground => _savingBackground;

  Future<bool> changeCardBackground(CourseCardBackground value) async {
    if (value == _cardBackground) return true;
    if (_savingBackground) return false;
    _savingBackground = true;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!await prefs.setString(_backgroundKey, value.name)) {
        await prefs.reload();
        return false;
      }
      _cardBackground = value;
      return true;
    } catch (_) {
      return false;
    } finally {
      _savingBackground = false;
      notifyListeners();
    }
  }

  bool _launchAnimation = true;
  bool _launchSound = true;
  bool _savingLaunch = false;
  bool _savingMode = false;

  bool get launchAnimation => _launchAnimation;
  bool get launchSound => _launchSound;
  bool get savingLaunch => _savingLaunch;
  bool get savingMode => _savingMode;

  Future<bool> changeLaunchSetting({bool? animation, bool? sound}) async {
    if (_savingLaunch) return false;
    _savingLaunch = true;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      if (animation != null) {
        if (!await prefs.setBool('showLaunchAnimation', animation)) {
          await prefs.reload();
          return false;
        }
        _launchAnimation = animation;
      }
      if (sound != null) {
        if (!await prefs.setBool('playLaunchSound', sound)) {
          await prefs.reload();
          return false;
        }
        _launchSound = sound;
      }
      return true;
    } catch (_) {
      return false;
    } finally {
      _savingLaunch = false;
      notifyListeners();
    }
  }

  Future<void> initThemeState() async {
    final sp = await SharedPreferences.getInstance();

    _themeIndex = sp.getInt("themeIndex") ?? 0;
    final mode = sp.getInt("themeModeIndex") ?? 0;
    _themeModeIndex = mode >= 0 && mode < Constant.themeModeList.length
        ? mode
        : 0;
    _themeCustomColor = sp.getString("themeCustomColor") ?? '';
    _launchAnimation = sp.getBool('showLaunchAnimation') ?? true;
    _launchSound = sp.getBool('playLaunchSound') ?? true;
    final background = sp.get(_backgroundKey);
    _cardBackground = CourseCardBackground.values.firstWhere(
      (value) => value.name == background,
      orElse: () => CourseCardBackground.water,
    );

    _material3ColorForLight =
        sp.getBool("themeMaterial3ColorForLight") ?? false;
    _material3ColorForDark = sp.getBool("themeMaterial3ColorForDark") ?? true;

    ThemeRuntimeConfig.material3Light = _material3ColorForLight;
    ThemeRuntimeConfig.material3Dark = _material3ColorForDark;

    notifyListeners();
  }

  int? _themeIndex;

  get themeIndex => _themeIndex;

  void changeTheme(int themeIndex) async {
    _themeIndex = themeIndex;
    notifyListeners();
    SharedPreferences sp = await SharedPreferences.getInstance();
    sp.setInt("themeIndex", themeIndex);
  }

  Future<int> getTheme() async {
    SharedPreferences sp = await SharedPreferences.getInstance();
    _themeIndex = sp.getInt("themeIndex") ?? 0;
    return themeIndex;
  }

  int? _themeModeIndex;

  get themeMode => (_themeModeIndex == null)
      ? null
      : Constant.themeModeList[_themeModeIndex!];

  get themeModeIndex => _themeModeIndex;

  Future<bool> changeThemeMode(int index) async {
    if (index == _themeModeIndex) return true;
    if (_savingMode || index < 0 || index >= Constant.themeModeList.length) {
      return false;
    }
    _savingMode = true;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!await prefs.setInt('themeModeIndex', index)) {
        await prefs.reload();
        return false;
      }
      _themeModeIndex = index;
      return true;
    } catch (_) {
      return false;
    } finally {
      _savingMode = false;
      notifyListeners();
    }
  }

  Future<int> getThemeMode() async {
    SharedPreferences sp = await SharedPreferences.getInstance();
    final index = sp.getInt('themeModeIndex') ?? 0;
    _themeModeIndex = index >= 0 && index < Constant.themeModeList.length
        ? index
        : 0;
    return _themeModeIndex!;
  }

  String? _themeCustomColor;

  get themeCustomColor => _themeCustomColor;

  void changeCustomTheme(String themeCustomColor) async {
    _themeCustomColor = themeCustomColor;
    notifyListeners();
    SharedPreferences sp = await SharedPreferences.getInstance();
    sp.setString("themeCustomColor", themeCustomColor);
  }

  Future<String> getCustomTheme() async {
    SharedPreferences sp = await SharedPreferences.getInstance();
    _themeCustomColor = sp.getString("themeCustomColor") ?? '';
    return themeCustomColor;
  }

  bool _material3ColorForLight = false;
  bool _material3ColorForDark = true;

  bool get material3ColorForLight => _material3ColorForLight;

  bool get material3ColorForDark => _material3ColorForDark;

  void changeMaterial3Color({bool? light, bool? dark}) async {
    if (light != null) _material3ColorForLight = light;
    if (dark != null) _material3ColorForDark = dark;

    ThemeRuntimeConfig.material3Light = _material3ColorForLight;
    ThemeRuntimeConfig.material3Dark = _material3ColorForDark;

    notifyListeners();

    SharedPreferences sp = await SharedPreferences.getInstance();
    sp.setBool("themeMaterial3ColorForLight", _material3ColorForLight);
    sp.setBool("themeMaterial3ColorForDark", _material3ColorForDark);
  }

  Future<bool> getMaterial3ColorForLight() async {
    SharedPreferences sp = await SharedPreferences.getInstance();
    _material3ColorForLight =
        sp.getBool("themeMaterial3ColorForLight") ?? false;
    return _material3ColorForLight;
  }

  Future<bool> getMaterial3ColorForDark() async {
    SharedPreferences sp = await SharedPreferences.getInstance();
    _material3ColorForDark = sp.getBool("themeMaterial3ColorForDark") ?? true;
    return _material3ColorForDark;
  }
}

//import 'package:flutter/material.dart';
//
//// How to use: Any Widget in the app can access the ThemeChanger
//// because it is an InheritedWidget. Then the Widget can call
//// themeChanger.theme = [blah] to change the theme. The ThemeChanger
//// then accesses AppThemeState by using the _themeGlobalKey, and
//// the ThemeChanger switches out the old ThemeData for the new
//// ThemeData in the AppThemeState (which causes a re-render).
//
//final _themeGlobalKey = new GlobalKey(debugLabel: 'app_theme');
//
//class AppTheme extends StatefulWidget {
//
//  final child;
//
//  AppTheme({
//    this.child,
//  }) : super(key: _themeGlobalKey);
//
//  @override
//  AppThemeState createState() => new AppThemeState();
//}
//
//class AppThemeState extends State<AppTheme> {
//
//  ThemeData _theme = new ThemeData(
//    primarySwatch: Colors.pink,
//  );
//
//  set theme(newTheme) {
//    if (newTheme != _theme) {
//      setState(() => _theme = newTheme);
//    }
//  }
//
//  @override
//  Widget build(BuildContext context) {
//    return new ThemeChanger(
//      appThemeKey: _themeGlobalKey,
//      child: new Theme(
//        data: _theme,
//        child: widget.child,
//      ),
//    );
//  }
//}
//
//class ThemeChanger extends InheritedWidget {
//
//  static ThemeChanger of(BuildContext context) {
//    return context.inheritFromWidgetOfExactType(ThemeChanger);
//  }
//
//  final ThemeData theme;
//  final GlobalKey _appThemeKey;
//
//  ThemeChanger({
//    appThemeKey,
//    this.theme,
//    child
//  }) : _appThemeKey = appThemeKey, super(child: child);
//
//  set appTheme(AppThemeOption theme) {
//    switch (theme) {
//      case AppThemeOption.experimental:
//        (_appThemeKey.currentState as AppThemeState)?.theme = EXPERIMENT_THEME;
//        break;
//      case AppThemeOption.dev:
//        (_appThemeKey.currentState as AppThemeState)?.theme = DEV_THEME;
//        break;
//    }
//  }
//
//  @override
//  bool updateShouldNotify(ThemeChanger oldWidget) {
//    return oldWidget.theme == theme;
//  }
//
//}
