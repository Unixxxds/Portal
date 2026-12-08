import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';

import '../theme.dart';

class ForceUpdateModal extends StatefulWidget {
  final String version;
  final String apkUrl;
  final String changelog;

  const ForceUpdateModal({
    super.key,
    required this.version,
    required this.apkUrl,
    this.changelog = '',
  });

  static Future<void> show(
    BuildContext context, {
    required String version,
    required String apkUrl,
    String changelog = '',
  }) {
    return showGeneralDialog<void>(
      context: context,
      barrierDismissible: false,
      barrierLabel: 'Update Required',
      barrierColor: Colors.black.withOpacity(0.84),
      transitionDuration: const Duration(milliseconds: 240),
      pageBuilder: (ctx, _, __) => ForceUpdateModal(
        version: version,
        apkUrl: apkUrl,
        changelog: changelog,
      ),
      transitionBuilder: (_, anim, __, child) {
        final curved = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic);
        return FadeTransition(
          opacity: curved,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.92, end: 1.0).animate(curved),
            child: child,
          ),
        );
      },
    );
  }

  @override
  State<ForceUpdateModal> createState() => _ForceUpdateModalState();
}

class _ForceUpdateModalState extends State<ForceUpdateModal> {
  bool _isDownloading = false;
  double _progress = 0.0;
  String? _errorText;
  String? _downloadedPath;

  Future<void> _startUpdate() async {
    if (_isDownloading) return;

    if (_downloadedPath != null && File(_downloadedPath!).existsSync()) {
      await _installApk(_downloadedPath!);
      return;
    }

    setState(() {
      _isDownloading = true;
      _progress = 0.0;
      _errorText = null;
    });

    try {
      if (Platform.isAndroid) {
        final status = await Permission.requestInstallPackages.status;
        if (!status.isGranted) {
          await Permission.requestInstallPackages.request();
        }
      }

      final tempDir = await getTemporaryDirectory();
      final savePath = '${tempDir.path}/portal_update_${widget.version}.apk';

      final dio = Dio();
      await dio.download(
        widget.apkUrl,
        savePath,
        onReceiveProgress: (received, total) {
          if (!mounted) return;
          if (total > 0) {
            setState(() {
              _progress = (received / total).clamp(0.0, 1.0);
            });
          }
        },
      );

      if (!mounted) return;
      setState(() {
        _isDownloading = false;
        _progress = 1.0;
        _downloadedPath = savePath;
      });

      await _installApk(savePath);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isDownloading = false;
        _errorText = 'Не удалось загрузить обновление. Проверьте интернет и попробуйте снова.';
      });
    }
  }

  Future<void> _installApk(String filePath) async {
    final result = await OpenFilex.open(
      filePath,
      type: 'application/vnd.android.package-archive',
    );
    if (result.type != ResultType.done && mounted) {
      setState(() {
        _errorText = 'Разрешите установку приложений из этого источника и нажмите «Обновить» ещё раз.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final percent = (_progress * 100).round();

    return PopScope(
      canPop: false,
      child: Material(
        type: MaterialType.transparency,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 380),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
                decoration: BoxDecoration(
                  color: const Color(0xFF1C1C1E),
                  borderRadius: BorderRadius.circular(28),
                  border: Border.all(
                    color: const Color(0x1FFFFFFF),
                    width: 0.9,
                  ),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0xA6000000),
                      blurRadius: 36,
                      offset: Offset(0, 14),
                    ),
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 64,
                      height: 64,
                      decoration: BoxDecoration(
                        color: const Color(0x1F3B7AF0),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: const Color(0x4D3B7AF0),
                          width: 1,
                        ),
                      ),
                      child: const Icon(
                        CupertinoIcons.arrow_down_circle_fill,
                        color: Color(0xFF3B7AF0),
                        size: 34,
                      ),
                    ),
                    const SizedBox(height: 18),
                    Text(
                      widget.version.isNotEmpty
                          ? 'Доступна версия ${widget.version}'
                          : 'Версия устарела',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 21,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.3,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 10),
                    const Text(
                      'Ваша версия приложения устарела. Пожалуйста, установите новую версию, чтобы продолжить пользоваться Portal.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: AppTheme.fontText,
                        fontSize: 14.5,
                        height: 1.4,
                        color: Color(0xFFAEAEB2),
                      ),
                    ),
                    if (widget.changelog.trim().isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        decoration: BoxDecoration(
                          color: const Color(0x0DFFFFFF),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Text(
                          widget.changelog.trim(),
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontFamily: AppTheme.fontText,
                            fontSize: 13,
                            color: Color(0xFFD1D1D6),
                          ),
                        ),
                      ),
                    ],
                    if (_isDownloading) ...[
                      const SizedBox(height: 18),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(999),
                        child: LinearProgressIndicator(
                          value: _progress > 0 ? _progress : null,
                          minHeight: 6,
                          backgroundColor: const Color(0x26FFFFFF),
                          valueColor: const AlwaysStoppedAnimation<Color>(Colors.white),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        _progress > 0 ? 'Загрузка обновления: $percent%' : 'Подготовка загрузки...',
                        style: const TextStyle(
                          fontFamily: AppTheme.fontText,
                          fontSize: 13,
                          color: Color(0xFFAEAEB2),
                        ),
                      ),
                    ],
                    if (_errorText != null) ...[
                      const SizedBox(height: 14),
                      Text(
                        _errorText!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontFamily: AppTheme.fontText,
                          fontSize: 13,
                          color: Color(0xFFFF453A),
                        ),
                      ),
                    ],
                    const SizedBox(height: 22),
                    Center(
                      child: SizedBox(
                        width: double.infinity,
                        child: ElevatedButton(
                          onPressed: _isDownloading ? null : _startUpdate,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.white,
                            foregroundColor: Colors.black,
                            disabledBackgroundColor: const Color(0x66FFFFFF),
                            disabledForegroundColor: Colors.black54,
                            elevation: 0,
                            padding: const EdgeInsets.symmetric(vertical: 15),
                            shape: const StadiumBorder(),
                            textStyle: const TextStyle(
                              fontFamily: AppTheme.fontText,
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          child: Text(_isDownloading ? 'Загрузка...' : 'Обновить'),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

