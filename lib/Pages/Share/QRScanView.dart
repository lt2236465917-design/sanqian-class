import 'dart:async';

import '../../generated/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:zxing2/qrcode.dart';

import '../../Components/ScheduleDesign.dart';
import '../../Components/ScheduleFeedbackNotice.dart';
import 'qr_payload_codec.dart';
import '../../Utils/ScheduleCalendarExporter.dart';

class QRScanView extends StatefulWidget {
  const QRScanView({Key? key}) : super(key: key);

  @override
  State<StatefulWidget> createState() => _QRScanViewState();
}

class _QRScanViewState extends State<QRScanView> with WidgetsBindingObserver {
  final MobileScannerController _controller = MobileScannerController();

  final Map<String, _MultiGroupBuffer> _groups = <String, _MultiGroupBuffer>{};
  bool _isCompleting = false;
  bool _reading = false;
  _MultiGroupBuffer? _progress;
  bool _scanning = false;
  String? _scanError;
  Future<void> Function()? _retryScan;

  bool _returningFromSettings = false;
  Future<void> _cameraLifecycle = Future<void>.value();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_scanning) return;
    if (state != AppLifecycleState.resumed &&
        state != AppLifecycleState.inactive) {
      return;
    }
    _cameraLifecycle = _cameraLifecycle.then((_) async {
      if (!mounted || _isCompleting || _controller.value.isStarting) return;
      try {
        if (state == AppLifecycleState.resumed) {
          // A permission dialog also resumes the app. Do not ask again after denial.
          if (!_controller.value.hasCameraPermission &&
              !_returningFromSettings) {
            return;
          }
          _returningFromSettings = false;
          await _controller.start();
        } else {
          await _controller.stop();
        }
      } catch (_) {
        if (mounted && state == AppLifecycleState.resumed) {
          _showError('相机暂不可用，请检查权限后重试。');
        }
      }
    });
  }

  void _showError(String message) {
    if (mounted && message != _scanError) setState(() => _scanError = message);
  }

  void _retry() {
    final action = _retryScan;
    setState(() => _scanError = null);
    if (action != null) _read(action);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.dispose();
    super.dispose();
  }

  Future<void> _read(Future<void> Function() action) async {
    if (_reading || _isCompleting) return;
    setState(() {
      _reading = true;
      _scanError = null;
      _retryScan = action;
    });
    try {
      await action();
    } finally {
      if (mounted && !_isCompleting) setState(() => _reading = false);
    }
  }

  Future<void> _openSettings() async {
    try {
      _returningFromSettings = true;
      final opened = await ScheduleCalendarExporter.settingsChannel
          .invokeMethod<bool>('openAppSettings');
      if (opened == true) return;
    } catch (_) {
      // Keep the gallery and clipboard options available.
    }
    _returningFromSettings = false;
    _showError('请在系统设置中允许相机访问。');
  }

  Widget _camera() => MobileScanner(
    controller: _controller,
    errorBuilder: (context, error) => Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.no_photography_outlined, size: 40),
            const SizedBox(height: 12),
            const Text(
              '相机暂不可用。你仍可从相册选择二维码，或从剪贴板导入分享串。',
              textAlign: TextAlign.center,
            ),
            TextButton(onPressed: _openSettings, child: const Text('打开系统设置')),
          ],
        ),
      ),
    ),
    onDetect: (capture) {
      if (_scanError != null || _reading || _isCompleting) return;
      _retryScan = null;
      for (final barcode in capture.barcodes) {
        final raw = barcode.rawValue;
        if (raw == null || raw.isEmpty) continue;
        _handleRaw(raw);
        if (_scanError != null || _isCompleting) break;
      }
    },
  );

  Widget _status() {
    final progress = _progress;
    if (_reading) return const LinearProgressIndicator();
    if (_scanError != null) {
      return ScheduleInlineFeedback(
        message: _scanError!,
        actionLabel: _retryScan == null ? '继续扫码' : '重试',
        onAction: _retry,
      );
    }
    if (progress == null) return const SizedBox.shrink();
    final missing = [
      for (var i = 1; i <= progress.total; i++)
        if (!progress.parts.containsKey(i)) i,
    ];
    return Semantics(
      liveRegion: true,
      child: Column(
        children: [
          LinearProgressIndicator(
            value: progress.parts.length / progress.total,
          ),
          const SizedBox(height: 8),
          Text(
            '已收到 ${progress.parts.length}/${progress.total} 张，'
            '请继续扫描第 ${missing.take(5).join('、')}${missing.length > 5 ? ' 等' : ''} 张。',
          ),
          TextButton(
            onPressed: () => setState(() {
              _groups.clear();
              _progress = null;
            }),
            child: const Text('重新收集'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(S.of(context).import_from_qrcode_title)),
    body: SafeArea(
      child: _scanning
          ? Column(
              children: [
                Expanded(child: _camera()),
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.sizeOf(context).height * .42,
                  ),
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      children: [
                        _status(),
                        Wrap(
                          alignment: WrapAlignment.center,
                          spacing: 12,
                          children: [
                            TextButton.icon(
                              onPressed: _reading
                                  ? null
                                  : () => _read(_pickFromGallery),
                              icon: const Icon(Icons.photo_library_outlined),
                              label: const Text('选择图片'),
                            ),
                            TextButton.icon(
                              onPressed: _reading
                                  ? null
                                  : () => _read(_importFromClipboard),
                              icon: const Icon(Icons.content_paste_rounded),
                              label: const Text('粘贴分享串'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            )
          : ListView(
              padding: const EdgeInsets.all(20),
              children: [
                const ScheduleIntro(
                  icon: Icons.qr_code_rounded,
                  eyebrow: '同学分享的课表',
                  title: '选择接收方式',
                  description: '导入前可以预览课程。确认后会新增一份课表，保留原有内容。',
                ),
                const SizedBox(height: 18),
                _status(),
                Card(
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    children: [
                      ScheduleActionTile(
                        icon: Icons.qr_code_scanner_rounded,
                        title: '开启相机扫码',
                        subtitle: '对准分享码，多张二维码请连续扫描',
                        onTap: _reading
                            ? null
                            : () => setState(() {
                                _scanning = true;
                                _scanError = null;
                                _retryScan = null;
                              }),
                      ),
                      const Divider(height: 1, indent: 18, endIndent: 18),
                      ScheduleActionTile(
                        icon: Icons.photo_library_outlined,
                        title: '从相册选择二维码',
                        subtitle: '使用已保存到本机的分享码图片',
                        onTap: _reading ? null : () => _read(_pickFromGallery),
                      ),
                      const Divider(height: 1, indent: 18, endIndent: 18),
                      ScheduleActionTile(
                        icon: Icons.content_paste_rounded,
                        title: '粘贴分享串',
                        subtitle: '点击后读取剪贴板中的完整分享串',
                        onTap: _reading
                            ? null
                            : () => _read(_importFromClipboard),
                      ),
                    ],
                  ),
                ),
              ],
            ),
    ),
  );

  Future<void> _importFromClipboard() async {
    ClipboardData? data;
    try {
      data = await Clipboard.getData('text/plain');
    } catch (_) {
      if (mounted) _showError('无法读取剪贴板，请允许粘贴或使用二维码图片。');
      return;
    }
    if (!mounted) return;
    final text = (data?.text ?? '').trim();
    if (text.isEmpty) {
      _showError(S.of(context).qrcode_url_error_toast);
      return;
    }

    if (text.length > kNcsQrPayloadMaxChars + kNcsQrMaxParts * 256) {
      _showError('分享串过长，请只复制三千上课生成的完整分享串。');
      return;
    }
    final lines = text
        .split(RegExp(r'[\r\n]+'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty);
    for (final line in lines) {
      await _handleRaw(line);
      if (_isCompleting || !mounted || _scanError != null) break;
    }
  }

  Future<void> _pickFromGallery() async {
    final picker = ImagePicker();
    XFile? file;
    try {
      file = await picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 2048,
        maxHeight: 2048,
      );
    } catch (_) {
      if (mounted) _showError('无法打开相册，请检查照片权限。');
      return;
    }
    if (!mounted) return;
    if (file == null) {
      return;
    }

    try {
      final bytes = await file.readAsBytes();
      if (!mounted) return;
      final text = await compute(_decodePhoto, bytes);
      if (!mounted) return;
      if (text == null || text.isEmpty) {
        _showError('没有找到清晰的分享码，请换一张完整的二维码图片。');
        return;
      }
      await _handleRaw(text);
    } catch (_) {
      _showError(S.of(context).qrcode_url_error_toast);
    }
  }

  Future<void> _handleRaw(String raw) async {
    if (_isCompleting ||
        !mounted ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }

    final parsed = QrPayloadCodec.parseFrame(raw);
    if (parsed == null) {
      _showError(S.of(context).qrcode_url_error_toast);
      return;
    }

    if (_scanError != null) setState(() => _scanError = null);
    if (parsed.kind == QrFrameKind.single) {
      await _decodeAndFinish(parsed.payload);
      return;
    }

    _cleanupExpiredGroups();
    final groupId = parsed.groupId!;
    if (_groups.length >= 4 && !_groups.containsKey(groupId)) {
      _groups.remove(_groups.keys.first);
    }
    final buffer = _groups.putIfAbsent(
      groupId,
      () => _MultiGroupBuffer(total: parsed.total!),
    );
    final previous = buffer.parts[parsed.index!];
    if (buffer.total != parsed.total ||
        (previous != null && previous != parsed.payload)) {
      _groups.remove(groupId);
      _progress = null;
      _showError('二维码来自不同的分享，请重新扫描同一份课表。');
      return;
    }
    buffer.touch();
    if (previous == parsed.payload && identical(buffer, _progress)) return;
    buffer.parts[parsed.index!] = parsed.payload;
    if (buffer.parts.values.fold<int>(0, (size, part) => size + part.length) >
        kNcsQrPayloadMaxChars) {
      _groups.remove(groupId);
      _progress = null;
      _showError('分享内容过长，请让对方精简后重新生成。');
      return;
    }
    final merged = QrPayloadCodec.mergeEncodedPayloadParts(
      buffer.parts,
      buffer.total,
    );
    if (merged == null) {
      setState(() => _progress = buffer);
      return;
    }
    _groups.remove(groupId);
    _progress = null;
    await _decodeAndFinish(merged);
  }

  Future<void> _decodeAndFinish(String encodedPayload) async {
    try {
      _isCompleting = true;
      final decoded = QrPayloadCodec.decodeEncodedPayload(encodedPayload);
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).removeCurrentSnackBar();
      Navigator.of(context).pop(decoded);
    } catch (e) {
      _isCompleting = false;
      _showError(_readableError(e));
    }
  }

  void _cleanupExpiredGroups() {
    final now = DateTime.now();
    final expired = <String>[];
    _groups.forEach((key, value) {
      if (now.difference(value.updatedAt).inMinutes >= 2) {
        expired.add(key);
      }
    });
    for (final key in expired) {
      _groups.remove(key);
    }
  }

  String _readableError(Object error) {
    if (error is FormatException) {
      final code = error.message;
      if (code == 'unsupported_payload_type' ||
          code == 'unsupported_payload_version' ||
          code == 'unsupported_payload_algorithm') {
        return S.of(context).qr_error_unsupported_protocol;
      }
      if (code == 'checksum_mismatch') {
        return S.of(context).qr_error_checksum_mismatch;
      }
      if (code == 'base64_decode_failed' || code == 'gzip_decode_failed') {
        return S.of(context).qr_error_payload_corrupted;
      }
    }
    return '无法读取分享内容，请确认分享码完整或让对方重新导出。';
  }
}

class _MultiGroupBuffer {
  final int total;
  final Map<int, String> parts = <int, String>{};
  DateTime updatedAt = DateTime.now();

  _MultiGroupBuffer({required this.total});

  void touch() {
    updatedAt = DateTime.now();
  }
}

// Decoding an image and converting every pixel can take several frames.
String? _decodePhoto(Uint8List bytes) {
  final decoded = img.decodeImage(bytes);
  if (decoded == null) return null;
  final pixels = Int32List(decoded.width * decoded.height);
  int i = 0;
  for (int y = 0; y < decoded.height; y++) {
    for (int x = 0; x < decoded.width; x++) {
      final p = decoded.getPixel(x, y);
      final r = p.r.toInt();
      final g = p.g.toInt();
      final b = p.b.toInt();
      pixels[i++] = (0xFF << 24) | (r << 16) | (g << 8) | b;
    }
  }

  final source = RGBLuminanceSource(decoded.width, decoded.height, pixels);
  final bitmap = BinaryBitmap(HybridBinarizer(source));
  final result = QRCodeReader().decode(bitmap);
  return result.text;
}
