import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:permission_handler/permission_handler.dart';

import '../data/app_language.dart';

/// 城市捉迷藏：任务拍照。
///
/// 故意用 App 内相机，不唤起系统相机 App：一唤起系统相机，
/// 我们的进程就退到后台，在内存紧张的手机上会被 lmkd 直接杀掉
/// （三星实测 signal 9），回来就是冷启动、房间和任务全没了。
/// 在 App 内取景时进程一直是前台，不会被回收。
class HidePhotoPage extends StatefulWidget {
  const HidePhotoPage({super.key});

  @override
  State<HidePhotoPage> createState() => _HidePhotoPageState();
}

class _HidePhotoPageState extends State<HidePhotoPage> {
  static const Color _ink = Color(0xFF070A06);
  static const Color _lime = Color(0xFFCBFF3A);

  CameraController? _cam;
  bool _shooting = false;
  String? _err;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    try {
      final PermissionStatus status = await Permission.camera.request();
      if (!status.isGranted) {
        if (mounted) {
          setState(
            () => _err = tr(
              '没有相机权限。到系统设置里允许「相机」后再试。',
              'No camera permission. Allow Camera in system settings and try again.',
            ),
          );
        }
        return;
      }
      final List<CameraDescription> cams = await availableCameras();
      if (cams.isEmpty) {
        if (mounted) {
          setState(
            () => _err = tr(
              '这台设备没有可用的相机。',
              'No camera is available on this device.',
            ),
          );
        }
        return;
      }
      final CameraDescription back = cams.firstWhere(
        (CameraDescription c) => c.lensDirection == CameraLensDirection.back,
        orElse: () => cams.first,
      );
      final CameraController controller = CameraController(
        back,
        ResolutionPreset.high,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.jpeg,
      );
      await controller.initialize();
      if (!mounted) {
        await controller.dispose();
        return;
      }
      setState(() => _cam = controller);
    } catch (_) {
      if (mounted) {
        setState(
          () => _err = tr(
            '相机打不开，可以直接用系统相机拍。',
            'Cannot open the camera. You can use the system camera.',
          ),
        );
      }
    }
  }

  @override
  void dispose() {
    _cam?.dispose();
    super.dispose();
  }

  Future<void> _shoot() async {
    final CameraController? controller = _cam;
    if (controller == null || _shooting) return;
    setState(() => _shooting = true);
    try {
      final XFile shot = await controller.takePicture();
      if (mounted) Navigator.of(context).pop(shot);
    } catch (_) {
      if (mounted) setState(() => _shooting = false);
    }
  }

  /// 兜底：这台机器上没有可用的内置相机时，退回系统相机。
  Future<void> _systemCamera() async {
    try {
      final XFile? shot = await ImagePicker().pickImage(
        source: ImageSource.camera,
        maxWidth: 1600,
        imageQuality: 90,
      );
      if (shot != null && mounted) Navigator.of(context).pop(shot);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final CameraController? controller = _cam;
    return Scaffold(
      backgroundColor: _ink,
      body: SafeArea(
        child: Stack(
          children: <Widget>[
            Positioned.fill(
              child: controller == null
                  ? const Center(
                      child: SizedBox(
                        width: 26,
                        height: 26,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          valueColor: AlwaysStoppedAnimation<Color>(_lime),
                        ),
                      ),
                    )
                  : _preview(controller),
            ),
            if (_err != null) Positioned.fill(child: _errorBox()),
            Positioned(
              top: 8,
              left: 8,
              child: IconButton(
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Icons.close_rounded, size: 26),
                color: Colors.white,
              ),
            ),
            if (controller != null && _err == null)
              Positioned(
                left: 0,
                right: 0,
                bottom: 26,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      tr(
                        '拍下现场 · 自动带上时间与位置',
                        'Capture the scene. Time and location are added.',
                      ),
                      style: const TextStyle(
                        color: Color(0xB3FFFFFF),
                        fontSize: 11.5,
                        letterSpacing: 0.4,
                      ),
                    ),
                    const SizedBox(height: 14),
                    GestureDetector(
                      onTap: _shoot,
                      child: Container(
                        width: 74,
                        height: 74,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 3),
                        ),
                        child: Center(
                          child: Container(
                            width: 56,
                            height: 56,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: _shooting
                                  ? Colors.white24
                                  : Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _preview(CameraController controller) {
    final Size size = controller.value.previewSize ?? const Size(1280, 720);
    // previewSize 是横屏尺寸，竖屏取景要反过来
    final double w = size.height;
    final double h = size.width;
    return ClipRect(
      child: OverflowBox(
        alignment: Alignment.center,
        maxWidth: double.infinity,
        maxHeight: double.infinity,
        child: FittedBox(
          fit: BoxFit.cover,
          child: SizedBox(
            width: w,
            height: h,
            child: CameraPreview(controller),
          ),
        ),
      ),
    );
  }

  Widget _errorBox() {
    return Container(
      color: _ink,
      padding: const EdgeInsets.symmetric(horizontal: 28),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          const Icon(Icons.photo_camera_outlined, size: 44, color: _lime),
          const SizedBox(height: 14),
          Text(
            _err ?? '',
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Color(0xE6FFFFFF),
              fontSize: 14,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 22),
          SizedBox(
            height: 46,
            width: double.infinity,
            child: FilledButton(
              onPressed: _systemCamera,
              style: FilledButton.styleFrom(
                backgroundColor: _lime,
                foregroundColor: _ink,
              ),
              child: Text(
                tr('用系统相机', 'Use system camera'),
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
