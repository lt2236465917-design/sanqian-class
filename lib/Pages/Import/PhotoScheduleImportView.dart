import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../../Components/ScheduleDesign.dart';
import '../../Models/ScheduleImportDraft.dart';
import '../../Utils/ScheduleDerivedDataService.dart';
import '../../Utils/ScheduleFeedback.dart';
import '../Settings/DeepSeekSettingsView.dart';
import 'ImportReviewView.dart';
import 'Widgets/AIKeyStatus.dart';
import 'Widgets/RecognitionProgress.dart';
import 'Widgets/ImportSourceImages.dart';

class PhotoScheduleImportView extends StatefulWidget {
  const PhotoScheduleImportView({super.key});
  @override
  State<PhotoScheduleImportView> createState() =>
      _PhotoScheduleImportViewState();
}

class _PhotoScheduleImportViewState extends State<PhotoScheduleImportView> {
  final _imageScrollController = ScrollController();
  List<XFile> _images = [];
  final Map<String, ({int width, int height})> _dimensions = {};
  bool _checkingImages = false;
  bool _picking = false;
  bool get _locked => _busy || _picking;
  int _selectionTicket = 0;

  String? get _qualityHint {
    final small = <int>[];
    for (var i = 0; i < _images.length; i++) {
      final size = _dimensions[_images[i].path];
      // This is only a resolution hint, not a claim that text is unreadable.
      if (size != null && size.width <= 1280 && size.height <= 1280) {
        small.add(i + 1);
      }
    }
    return small.isEmpty
        ? null
        : '第 ${small.join('、')} 张图片尺寸较小，密集课表的小字可能不清晰。建议选择原图；仍可继续识别。';
  }

  Future<Map<String, ({int width, int height})>> _inspectImages(
    List<XFile> images,
  ) async {
    final sizes = <String, ({int width, int height})>{};
    for (final image in images) {
      ui.ImmutableBuffer? buffer;
      ui.ImageDescriptor? descriptor;
      try {
        if (!mounted) break;
        if (!File(image.path).existsSync()) continue;
        buffer = await ui.ImmutableBuffer.fromFilePath(image.path);
        descriptor = await ui.ImageDescriptor.encoded(buffer);
        sizes[image.path] = (
          width: descriptor.width,
          height: descriptor.height,
        );
      } catch (_) {
        // Metadata failure must not block a readable image's existing import path.
      } finally {
        descriptor?.dispose();
        buffer?.dispose();
      }
    }
    return sizes;
  }

  bool _busy = false, _recognizing = false;
  int _ticket = 0;
  int _keyRevision = 0;
  String _error = '';

  @override
  void dispose() {
    _ticket++;
    _selectionTicket++;
    _imageScrollController.dispose();
    if (_recognizing) {
      unawaited(
        ScheduleDerivedDataService.channel
            .invokeMethod<void>('cancelRecognition')
            .catchError((Object _) {}),
      );
    }
    super.dispose();
  }

  String _message(Object error) =>
      ScheduleFeedback.message(error, fallback: '操作未完成，请检查网络或图片后重试。已选图片保留。');

  Future<void> _openSettings() async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(builder: (_) => const DeepSeekSettingsView()),
    );
    if (mounted) setState(() => _keyRevision++);
  }

  Future<bool> _hasSavedKey() async =>
      await ScheduleDerivedDataService.channel.invokeMethod<bool>(
        'hasAPIKey',
      ) ??
      false;

  Future<void> _pick({bool append = false}) async {
    if (_locked) return;
    final ticket = ++_selectionTicket;
    setState(() => _picking = true);
    try {
      final picked = await ImagePicker().pickMultiImage();
      if (!mounted || ticket != _selectionTicket || picked.isEmpty) return;
      final keep = append ? _images : const <XFile>[];
      final paths = keep.map((image) => image.path).toSet();
      final added = picked.where((file) => paths.add(file.path)).toList();
      if (added.isEmpty) {
        setState(() => _error = '这些图片已经选过了，已保留原来的选择。');
        return;
      }
      if (keep.length + added.length > 20) {
        setState(
          () => _error = append
              ? '还可添加 ${20 - keep.length} 张，已选图片保留。'
              : '每次最多选择 20 张课表图片',
        );
        return;
      }
      setState(() => _checkingImages = true);
      final sizes = await _inspectImages(added);
      if (!mounted || ticket != _selectionTicket) return;
      if (!append && _imageScrollController.hasClients) {
        _imageScrollController.jumpTo(0);
      }
      setState(() {
        _images = [...keep, ...added];
        if (!append) _dimensions.clear();
        _dimensions.addAll(sizes);
        _error = '';
      });
      if (append) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _imageScrollController.hasClients) {
            _imageScrollController.jumpTo(
              _imageScrollController.position.maxScrollExtent,
            );
          }
        });
      }
    } catch (e) {
      if (mounted && ticket == _selectionTicket) {
        setState(() => _error = _message(e));
      }
    } finally {
      if (mounted && ticket == _selectionTicket) {
        setState(() {
          _picking = false;
          _checkingImages = false;
        });
      }
    }
  }

  Future<void> _recognize() async {
    if (_locked || _images.isEmpty) return;
    final ticket = ++_ticket;
    setState(() {
      _busy = true;
      _error = '';
    });
    try {
      var hasKey = await _hasSavedKey();
      if (!mounted || ticket != _ticket) return;
      if (!hasKey) {
        await _openSettings();
        if (!mounted || ticket != _ticket) return;
        hasKey = await _hasSavedKey();
        if (!mounted || ticket != _ticket) return;
        if (!hasKey) {
          setState(() => _error = '配置 Key 后，点击“AI 识别课表”继续；已选图片保留');
          return;
        }
      }
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('使用 DeepSeek 识别'),
          scrollable: true,
          content: Text(
            [
              if (_qualityHint != null) _qualityHint!,
              '所选课表图片及从中识别的文字将一并发送到 DeepSeek，可能消耗账户余额。请勿选择含密码或其他私密资料的图片。',
            ].join('\n\n'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('发送并识别'),
            ),
          ],
        ),
      );
      if (ok != true || !mounted || ticket != _ticket) {
        return;
      }
      setState(() => _recognizing = true);
      final result = await ScheduleDerivedDataService.channel
          .invokeMapMethod<String, dynamic>('recognizePhotos', {
            'paths': _images.map((e) => e.path).toList(),
            'ai': true,
          });
      if (!mounted || ticket != _ticket) return;
      setState(() => _recognizing = false);
      final courses = (result?['courses'] as List? ?? [])
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      if (courses.isEmpty) {
        throw const FormatException('AI 未识别到课程，请选择清晰且包含表头的完整课表');
      }
      for (final course in courses) {
        if (ScheduleImportCourseDraft.fromJson(course).validate().isNotEmpty) {
          throw const FormatException('AI 返回的课程字段有误，本次未保存课程');
        }
      }
      final saved = await Navigator.push<bool>(
        context,
        MaterialPageRoute(
          builder: (_) => ImportReviewView(
            courses: courses,
            source: 'photos',
            imagePaths: _images.map((image) => image.path).toList(),
          ),
        ),
      );
      if (saved == true && mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted && ticket == _ticket) setState(() => _error = _message(e));
    } finally {
      if (mounted && ticket == _ticket) {
        setState(() {
          _busy = false;
          _recognizing = false;
        });
      }
    }
  }

  Future<void> _cancel() async {
    final ticket = ++_ticket;
    try {
      await ScheduleDerivedDataService.channel.invokeMethod<void>(
        'cancelRecognition',
      );
    } catch (_) {
      /* The ticket also rejects a late result. */
    }
    if (mounted && ticket == _ticket) {
      setState(() {
        _busy = false;
        _recognizing = false;
        _error = '已取消识别，已选图片保留';
      });
    }
  }

  void _previewImage(int index) {
    showImportSourceImages(
      context,
      imagePaths: _images.map((image) => image.path).toList(),
      initialIndex: index,
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('课程截图导入课表')),
    body: SafeArea(
      child: ListView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.all(20),
        children: [
          const ScheduleIntro(
            icon: Icons.photo_library_outlined,
            eyebrow: '多张截图 · AI 识别',
            title: '从截图带入课表',
            description: '选择同一学期的课表截图。尽量包含星期、周次和时间表头，识别后先核对，再保存。',
          ),
          const SizedBox(height: 16),
          Card(
            clipBehavior: Clip.antiAlias,
            child: ListTile(
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 8,
              ),
              leading: Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: Theme.of(
                    context,
                  ).colorScheme.primaryContainer.withValues(alpha: .6),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(
                  Icons.photo_library_outlined,
                  size: 22,
                  color: Theme.of(context).colorScheme.primary,
                ),
              ),
              title: Text(_images.isEmpty ? '选择课表图片' : '重新选择课表图片'),
              trailing: const Icon(Icons.chevron_right_rounded, size: 20),
              enabled: !_locked,
              onTap: _locked ? null : () => _pick(),
            ),
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 12,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                '已选择 ${_images.length} 张',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              Text(
                '每次最多 20 张',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              if (_images.isNotEmpty)
                TextButton.icon(
                  onPressed: _locked || _images.length >= 20
                      ? null
                      : () => _pick(append: true),
                  icon: const Icon(Icons.add_photo_alternate_outlined),
                  label: const Text('继续添加'),
                ),
            ],
          ),
          if (_checkingImages) const Text('正在读取图片尺寸…'),
          if (_qualityHint != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: ScheduleNotice(_qualityHint),
            ),
          if (_images.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.only(top: 8, bottom: 4),
              child: Text(
                '左右滑动浏览，点图片放大',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            SizedBox(
              height: 168,
              child: Scrollbar(
                controller: _imageScrollController,
                thumbVisibility: true,
                child: ListView.separated(
                  controller: _imageScrollController,
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.only(top: 4, bottom: 12),
                  itemCount: _images.length,
                  separatorBuilder: (_, index) => const SizedBox(width: 12),
                  itemBuilder: (context, i) => SizedBox(
                    width: 116,
                    child: Card(
                      margin: EdgeInsets.zero,
                      clipBehavior: Clip.antiAlias,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          Semantics(
                            button: true,
                            enabled: !_locked,
                            label: '查看第 ${i + 1} 张课表原图',
                            child: InkWell(
                              onTap: _locked ? null : () => _previewImage(i),
                              child: ExcludeSemantics(
                                child: Image.file(
                                  File(_images[i].path),
                                  fit: BoxFit.cover,
                                  cacheWidth: 300,
                                  errorBuilder: (_, error, stack) =>
                                      const Center(
                                        child: Icon(
                                          Icons.broken_image_outlined,
                                        ),
                                      ),
                                ),
                              ),
                            ),
                          ),
                          Positioned(
                            left: 8,
                            bottom: 8,
                            child: IgnorePointer(
                              child: ExcludeSemantics(
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: Theme.of(context).colorScheme.surface
                                        .withValues(alpha: .94),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 4,
                                    ),
                                    child: Text(
                                      _dimensions[_images[i].path] == null
                                          ? '${i + 1}'
                                          : '${i + 1}\n${_dimensions[_images[i].path]!.width}×${_dimensions[_images[i].path]!.height}',
                                      style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          Positioned(
                            top: 0,
                            right: 0,
                            child: IconButton.filledTonal(
                              tooltip: '移除第 ${i + 1} 张',
                              onPressed: _locked
                                  ? null
                                  : () => setState(() {
                                      _dimensions.remove(
                                        _images.removeAt(i).path,
                                      );
                                      _error = '';
                                    }),
                              icon: const Icon(Icons.close, size: 18),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
          const SizedBox(height: 12),
          AIKeyStatus(revision: _keyRevision),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: Text('识别前请确认图片属于同一份课表。确认发送后，所选图片会发送到 DeepSeek，可能消耗账户余额。'),
          ),
          TextButton(
            onPressed: _locked ? null : _openSettings,
            child: const Text('DeepSeek 设置'),
          ),
          if (_recognizing) const RecognitionProgress(),
          if (_error.isNotEmpty)
            Semantics(
              liveRegion: true,
              child: Text(
                _error,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
        ],
      ),
    ),
    bottomNavigationBar: SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            FilledButton(
              onPressed: _locked || _images.isEmpty ? null : _recognize,
              child: Text(_recognizing ? 'AI 正在识别…' : 'AI 识别课表'),
            ),
            if (_recognizing)
              TextButton(onPressed: _cancel, child: const Text('取消识别')),
          ],
        ),
      ),
    ),
  );
}
