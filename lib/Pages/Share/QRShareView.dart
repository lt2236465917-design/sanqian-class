import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../Components/ScheduleFeedbackNotice.dart';
import '../../Models/CourseModel.dart';
import '../../Models/PersonalSchedule.dart';
import '../../Utils/SavedCourseFacts.dart';
import '../../generated/l10n.dart';
import 'qr_payload_codec.dart';

class QRShareView extends StatefulWidget {
  final PersonalSchedule schedule;
  const QRShareView({super.key, required this.schedule});

  @override
  State<QRShareView> createState() => _QRShareViewState();
}

class _QRShareViewState extends State<QRShareView> {
  bool _extras = false;
  late final bool _hasExtras = widget.schedule.courses.any(
    (course) => [
      course.info,
      course.link,
      course.testTime,
      course.testLocation,
    ].any((text) => (text ?? '').trim().isNotEmpty),
  );
  late Future<EncodedPayloadBundle> _encoded = _encode();

  Future<EncodedPayloadBundle> _encode() async {
    final schedule = widget.schedule;
    final payload = QrPayloadCodec.buildSchedulePayload(
      tableName: schedule.name,
      tableData: schedule.exportTableData(),
      courseRows: schedule.courses.map((course) {
        final facts = SavedCourseFacts.fromCourse(course);
        return <String, dynamic>{
          ...course.toMap(),
          columnTeacher: facts.teacher,
          columnClassroom: facts.classroom,
          columnClassNumber: facts.courseCode,
          if (!_extras) ...{
            columnInfo: '',
            columnLink: '',
            columnTestTime: '',
            columnTestLocation: '',
          },
        };
      }).toList(),
    );
    return compute(QrPayloadCodec.encodePayloadWithStats, payload);
  }

  Future<void> _copy(String encoded) async {
    try {
      await Clipboard.setData(
        ClipboardData(
          text: '$kNcsQrScheme://$kNcsQrHost/$kNcsQrVersion/s/$encoded',
        ),
      );
      if (mounted) {
        ScheduleFeedbackNotice.show(
          context,
          S.of(context).qr_share_copy_success_toast,
        );
      }
    } catch (_) {
      if (mounted) ScheduleFeedbackNotice.show(context, '复制失败，请重试或直接扫码。');
    }
  }

  @override
  Widget build(BuildContext context) {
    final schedule = widget.schedule;
    return Scaffold(
      appBar: AppBar(title: const Text('分享课表')),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 18),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    schedule.name,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '${schedule.courses.length} 条课程安排 · 含教师、教室和上课时间',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 20),
                  FutureBuilder<EncodedPayloadBundle>(
                    future: _encoded,
                    builder: (context, snapshot) {
                      if (snapshot.hasError) {
                        return ScheduleInlineFeedback(
                          message: '暂时无法生成分享码。',
                          actionLabel: '重试',
                          onAction: () => setState(() {
                            _encoded = _encode();
                          }),
                        );
                      }
                      if (snapshot.connectionState != ConnectionState.done) {
                        return const SizedBox(
                          height: 300,
                          child: Center(
                            child: CircularProgressIndicator.adaptive(),
                          ),
                        );
                      }
                      final bundle = snapshot.requireData;
                      if (bundle.jsonBytes > kNcsQrMaxDecompressedBytes ||
                          bundle.base64Chars > kNcsQrPayloadMaxChars) {
                        return const ScheduleInlineFeedback(
                          message: '课表过大，请关闭附加信息或精简课程内容后重试。',
                        );
                      }
                      final encoded = bundle.encodedPayload;
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _ShareCode(key: ObjectKey(bundle), encoded: encoded),
                          const SizedBox(height: 16),
                          const Text(
                            '对方在首页点「+」→「导入课表」，选择扫码或粘贴分享串。',
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 18),
                          FilledButton.icon(
                            onPressed: () => _copy(encoded),
                            icon: const Icon(Icons.copy_rounded, size: 18),
                            label: Text(S.of(context).qr_share_copy_button),
                          ),
                        ],
                      );
                    },
                  ),
                  if (_hasExtras) ...[
                    const SizedBox(height: 12),
                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('附带备注、链接和考试信息'),
                      subtitle: const Text('仅在换机或确认可以分享这些内容时开启。'),
                      value: _extras,
                      onChanged: (value) => setState(() {
                        _extras = value;
                        _encoded = _encode();
                      }),
                    ),
                  ],
                  const SizedBox(height: 16),
                  Text(
                    '仅在本机生成。任何拿到分享码的人都能查看这份课表。',
                    style: Theme.of(context).textTheme.bodySmall,
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ShareCode extends StatefulWidget {
  final String encoded;
  const _ShareCode({super.key, required this.encoded});

  @override
  State<_ShareCode> createState() => _ShareCodeState();
}

class _ShareCodeState extends State<_ShareCode> with WidgetsBindingObserver {
  late final _frames = QrPayloadCodec.buildFramesFromEncodedPayload(
    widget.encoded,
  );
  Timer? _timer;
  int _index = 0;
  bool _paused = false;
  bool _active = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) _paused = true;
    _updatePlayback();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _active = state == AppLifecycleState.resumed;
    _updatePlayback();
  }

  void _updatePlayback() {
    _timer?.cancel();
    if (_paused || !_active || _frames.length < 2) return;
    _timer = Timer.periodic(const Duration(milliseconds: 1400), (_) {
      setState(() => _index = (_index + 1) % _frames.length);
    });
  }

  void _step(int delta) {
    setState(() {
      _paused = true;
      _index = (_index + delta) % _frames.length;
    });
    _updatePlayback();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      LayoutBuilder(
        builder: (context, constraints) {
          final size = math.min(334.0, constraints.maxWidth);
          return Semantics(
            label: '课表二维码，第 ${_index + 1} 张，共 ${_frames.length} 张',
            image: true,
            excludeSemantics: true,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: QrImageView(
                  data: _frames[_index],
                  version: QrVersions.auto,
                  size: math.max(1, size - 24),
                  backgroundColor: Colors.white,
                ),
              ),
            ),
          );
        },
      ),
      if (_frames.length > 1) ...[
        const SizedBox(height: 12),
        Text('第 ${_index + 1} / ${_frames.length} 张 · 请连续扫描全部二维码'),
        Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            IconButton(
              tooltip: '上一张',
              onPressed: () => _step(-1),
              icon: const Icon(Icons.chevron_left_rounded),
            ),
            TextButton.icon(
              onPressed: () {
                setState(() => _paused = !_paused);
                _updatePlayback();
              },
              icon: Icon(
                _paused ? Icons.play_arrow_rounded : Icons.pause_rounded,
              ),
              label: Text(_paused ? '自动轮播' : '暂停轮播'),
            ),
            IconButton(
              tooltip: '下一张',
              onPressed: () => _step(1),
              icon: const Icon(Icons.chevron_right_rounded),
            ),
          ],
        ),
      ],
    ],
  );
}
