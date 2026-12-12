import 'dart:async';
import 'dart:io';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'media_cache_service.dart';

class GlobalVoicePlayerService extends ChangeNotifier {
  GlobalVoicePlayerService._() {
    _player = AudioPlayer();
    _stateSub = _player.onPlayerStateChanged.listen((state) {
      _isPlaying = state == PlayerState.playing;
      if (state == PlayerState.completed) {
        _isPlaying = false;
        _isLoading = false;
        _position = Duration.zero;
        _activeMessageId = null;
      }
      notifyListeners();
    });
    _posSub = _player.onPositionChanged.listen((pos) {
      _position = pos;
      notifyListeners();
    });
    _durSub = _player.onDurationChanged.listen((dur) {
      if (dur.inMilliseconds > 0) {
        _duration = dur;
        notifyListeners();
      }
    });
  }

  static final GlobalVoicePlayerService instance = GlobalVoicePlayerService._();

  late final AudioPlayer _player;
  StreamSubscription<PlayerState>? _stateSub;
  StreamSubscription<Duration>? _posSub;
  StreamSubscription<Duration>? _durSub;

  int? _activeMessageId;
  String _senderName = '';
  String _audioUrl = '';
  bool _isPlaying = false;
  bool _isLoading = false;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  double _playbackRate = 1.0;

  int? get activeMessageId => _activeMessageId;
  String get senderName => _senderName;
  String get audioUrl => _audioUrl;
  bool get isPlaying => _isPlaying;
  bool get isLoading => _isLoading;
  Duration get position => _position;
  Duration get duration => _duration;
  double get playbackRate => _playbackRate;
  bool get hasActiveVoice => _activeMessageId != null;

  double get progress {
    final total = _duration.inMilliseconds;
    if (total <= 0) return 0.0;
    return (_position.inMilliseconds / total).clamp(0.0, 1.0);
  }

  Future<void> playOrToggle({
    required int messageId,
    required String senderName,
    required String audioUrl,
    Duration initialDuration = Duration.zero,
  }) async {
    if (audioUrl.isEmpty) return;

    if (_activeMessageId == messageId) {
      await togglePlayPause();
      return;
    }

    try {
      await _player.stop();
    } catch (_) {}

    _activeMessageId = messageId;
    _senderName = senderName.trim().isNotEmpty ? senderName.trim() : 'Голосовое';
    _audioUrl = audioUrl;
    _position = Duration.zero;
    _duration = initialDuration;
    _isPlaying = false;
    _isLoading = true;
    notifyListeners();

    try {
      String playSource = audioUrl;
      if (audioUrl.startsWith('http://') || audioUrl.startsWith('https://')) {
        playSource = await MediaCacheService.instance.getOrCacheVoice(audioUrl);
      }
      if (_activeMessageId != messageId) return;

      if (playSource.startsWith('http://') || playSource.startsWith('https://')) {
        await _player.play(UrlSource(playSource));
      } else if (File(playSource).existsSync()) {
        await _player.play(DeviceFileSource(playSource));
      } else {
        await _player.play(DeviceFileSource(playSource));
      }

      if (_playbackRate != 1.0) {
        await _player.setPlaybackRate(_playbackRate);
      }
    } catch (e) {
      _activeMessageId = null;
      _isPlaying = false;
      rethrow;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> togglePlayPause() async {
    if (_activeMessageId == null) return;
    if (_isPlaying) {
      await _player.pause();
    } else if (_position > Duration.zero &&
        (_duration.inMilliseconds <= 0 || _position < _duration)) {
      await _player.resume();
      if (_playbackRate != 1.0) {
        await _player.setPlaybackRate(_playbackRate);
      }
    } else if (_audioUrl.isNotEmpty) {
      final msgId = _activeMessageId!;
      final sName = _senderName;
      final url = _audioUrl;
      final dur = _duration;
      _activeMessageId = null;
      await playOrToggle(
        messageId: msgId,
        senderName: sName,
        audioUrl: url,
        initialDuration: dur,
      );
    }
  }

  Future<void> cyclePlaybackRate() async {
    if (_playbackRate < 1.25) {
      _playbackRate = 1.5;
    } else if (_playbackRate < 1.75) {
      _playbackRate = 2.0;
    } else {
      _playbackRate = 1.0;
    }
    notifyListeners();
    if (_activeMessageId != null) {
      try {
        await _player.setPlaybackRate(_playbackRate);
      } catch (_) {}
    }
  }

  Future<void> seek(Duration target) async {
    if (_activeMessageId == null) return;
    try {
      await _player.seek(target);
      _position = target;
      notifyListeners();
    } catch (_) {}
  }

  Future<void> stopAndClear() async {
    _activeMessageId = null;
    _isPlaying = false;
    _isLoading = false;
    _position = Duration.zero;
    notifyListeners();
    try {
      await _player.stop();
    } catch (_) {}
  }

  @override
  void dispose() {
    _stateSub?.cancel();
    _posSub?.cancel();
    _durSub?.cancel();
    _player.dispose();
    super.dispose();
  }
}

