import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../data/app_language.dart';
import '../theme/app_theme.dart';

/// 扫管理员生成的小组二维码，也可以从相册选一张二维码图片。
class ScanInvitePage extends StatefulWidget {
  const ScanInvitePage({super.key, this.title, this.hint});

  /// 标题和提示语可以换（扫小组二维码、扫入场券）；不传就是加入小组。
  final String? title;
  final String? hint;

  @override
  State<ScanInvitePage> createState() => _ScanInvitePageState();
}

class _ScanInvitePageState extends State<ScanInvitePage> {
  final MobileScannerController _camera = MobileScannerController(
    formats: <BarcodeFormat>[BarcodeFormat.qrCode],
  );
  bool _handled = false;
  bool _importing = false;
  String? _error;

  bool get _canImport =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.macOS);

  @override
  void dispose() {
    _camera.dispose();
    super.dispose();
  }

  String? _firstValue(BarcodeCapture? capture) {
    if (capture == null) return null;
    for (final Barcode barcode in capture.barcodes) {
      final String? value = barcode.rawValue?.trim();
      if (value != null && value.isNotEmpty) return value;
    }
    return null;
  }

  void _onDetect(BarcodeCapture capture) {
    if (_handled || _importing) return;
    final String? value = _firstValue(capture);
    if (value == null) return;
    _handled = true;
    if (!mounted) return;
    Navigator.of(context).pop(value);
  }

  Future<void> _pickFromGallery() async {
    if (_handled || _importing) return;
    setState(() {
      _importing = true;
      _error = null;
    });
    MobileScannerController? reader;
    try {
      final XFile? image = await ImagePicker().pickImage(
        source: ImageSource.gallery,
      );
      if (image == null) return;
      reader = MobileScannerController();
      final BarcodeCapture? capture = await reader.analyzeImage(image.path);
      final String? value = _firstValue(capture);
      if (value == null) {
        if (!mounted) return;
        setState(() => _error = tr('这张图片里没有找到二维码，换一张清楚的试试'));
        return;
      }
      _handled = true;
      if (!mounted) return;
      Navigator.of(context).pop(value);
    } on UnsupportedError {
      if (!mounted) return;
      setState(() => _error = tr('这台设备暂时不能从相册识别二维码，请直接扫码'));
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = tr('图片没读出来，换一张再试'));
    } finally {
      if (reader != null) await reader.dispose();
      if (mounted) setState(() => _importing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        title: Text(widget.title ?? tr('扫小组二维码')),
        leading: IconButton(
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(Icons.close),
          tooltip: tr('关闭'),
        ),
      ),
      body: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          MobileScanner(
            controller: _camera,
            onDetect: _onDetect,
            errorBuilder: (BuildContext context, MobileScannerException error) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(32),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Icon(
                        Icons.no_photography_outlined,
                        size: 44,
                        color: context.colors.textSecondary,
                      ),
                      const SizedBox(height: 14),
                      Text(
                        tr('相机打不开'),
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        _canImport
                            ? tr('去系统设置里允许青椒味使用相机，或者点下面从相册选二维码。')
                            : tr('去系统设置里允许青椒味使用相机，然后再试一次。'),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 13,
                          height: 1.6,
                          color: context.colors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
          IgnorePointer(
            child: Center(
              child: Container(
                width: 236,
                height: 236,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(28),
                  border: Border.all(color: context.colors.accent, width: 2.5),
                  boxShadow: const <BoxShadow>[
                    BoxShadow(color: Color(0x338BD450), blurRadius: 30),
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            left: 24,
            right: 24,
            bottom: 24 + MediaQuery.paddingOf(context).bottom,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                if (_error != null) ...<Widget>[
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 13,
                      vertical: 9,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xCC2B1B1E),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      _error!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: Color(0xFFFFC2C2),
                        height: 1.5,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                Text(
                  widget.hint ?? tr('把管理员发的小组二维码放进取景框'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 14, color: Colors.white70),
                ),
                if (_canImport) ...<Widget>[
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: _importing ? null : _pickFromGallery,
                    icon: _importing
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.photo_library_outlined, size: 19),
                    label: Text(
                      _importing ? tr('正在识别…') : tr('从相册选二维码'),
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: const BorderSide(color: Color(0x66FFFFFF)),
                      backgroundColor: const Color(0x66000000),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
