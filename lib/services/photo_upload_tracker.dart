import 'dart:io';
import 'package:flutter/foundation.dart';

class PhotoUploadItemState {
  final double progress;
  final bool isDone;
  final bool isHidden;
  final DateTime startedAt;

  const PhotoUploadItemState({
    required this.progress,
    required this.isDone,
    required this.isHidden,
    required this.startedAt,
  });

  PhotoUploadItemState copyWith({
    double? progress,
    bool? isDone,
    bool? isHidden,
  }) {
    return PhotoUploadItemState(
      progress: progress ?? this.progress,
      isDone: isDone ?? this.isDone,
      isHidden: isHidden ?? this.isHidden,
      startedAt: startedAt,
    );
  }
}

class PhotoUploadTracker extends ChangeNotifier {
  PhotoUploadTracker._();
  static final PhotoUploadTracker instance = PhotoUploadTracker._();

  final Map<String, PhotoUploadItemState> _states = {};
  final Map<String, String> _localPathByRemoteUrl = {};
  final Map<String, String> _remoteUrlByLocalPath = {};
  final Set<int> _reconciledServerIds = {};

  PhotoUploadItemState? getState(String pathOrUrl) {
    final direct = _states[pathOrUrl];
    if (direct != null) return direct;
    final mappedLocal = _localPathByRemoteUrl[pathOrUrl];
    if (mappedLocal != null) return _states[mappedLocal];
    return null;
  }

  String? getLocalPath(String pathOrUrl) {
    if (File(pathOrUrl).existsSync()) return pathOrUrl;
    final mapped = _localPathByRemoteUrl[pathOrUrl];
    if (mapped != null && File(mapped).existsSync()) return mapped;
    return null;
  }

  bool consumeReconciledServerId(int id) {
    return _reconciledServerIds.remove(id);
  }

  void markServerIdReconciled(int id) {
    _reconciledServerIds.add(id);
  }

  void startUpload(String localPath) {
    _states[localPath] = PhotoUploadItemState(
      progress: 0.08,
      isDone: false,
      isHidden: false,
      startedAt: DateTime.now(),
    );
    notifyListeners();
  }

  void updateProgress(String localPath, double rawProgress) {
    final cur = _states[localPath];
    if (cur == null || cur.isDone) return;
    final mapped = (0.08 + 0.90 * rawProgress).clamp(0.08, 0.98);
    if ((mapped - cur.progress).abs() < 0.01) return;
    _states[localPath] = cur.copyWith(progress: mapped);
    notifyListeners();
  }

  void registerRemoteUrl(String localPath, String fullRemoteUrl) {
    _localPathByRemoteUrl[fullRemoteUrl] = localPath;
    _remoteUrlByLocalPath[localPath] = fullRemoteUrl;
  }

  void markDone(String localPath) {
    final cur = _states[localPath];
    if (cur == null) return;
    _states[localPath] = cur.copyWith(progress: 1.0, isDone: true);
    notifyListeners();

    Future.delayed(const Duration(milliseconds: 420), () {
      final after = _states[localPath];
      if (after == null) return;
      _states[localPath] = after.copyWith(isHidden: true);
      notifyListeners();

      Future.delayed(const Duration(milliseconds: 350), () {
        _states.remove(localPath);
      });
    });
  }

  void cancel(String localPath) {
    _states.remove(localPath);
    notifyListeners();
  }
}

