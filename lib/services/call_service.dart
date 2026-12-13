import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:permission_handler/permission_handler.dart';
import 'websocket_service.dart';

enum CallState {
  idle,
  ringing,
  incoming,
  connecting,
  connected,
  ended,
}

class CallPeerInfo {
  final int userId;
  final String name;
  final String avatar;
  final String verification;

  const CallPeerInfo({
    required this.userId,
    required this.name,
    this.avatar = '',
    this.verification = 'none',
  });
}

class CallService extends ChangeNotifier {
  CallService._();
  static final CallService instance = CallService._();

  StreamSubscription<Map<String, dynamic>>? _wsSub;
  bool _initialized = false;

  CallState _state = CallState.idle;
  CallState get state => _state;

  String? _callId;
  String? get callId => _callId;

  CallPeerInfo? _peer;
  CallPeerInfo? get peer => _peer;

  bool _isMuted = false;
  bool get isMuted => _isMuted;

  bool _isPeerMuted = false;
  bool get isPeerMuted => _isPeerMuted;

  bool _isSpeakerOn = false;
  bool get isSpeakerOn => _isSpeakerOn;

  bool _isMinimized = false;
  bool get isMinimized => _isMinimized;

  double _audioLevel = 0.0;
  double get audioLevel => _audioLevel;

  String _endReasonText = 'Звонок завершён';
  String get endReasonText => _endReasonText;

  int _durationSeconds = 0;
  int get durationSeconds => _durationSeconds;
  Timer? _durationTimer;
  Timer? _statsTimer;

  RTCPeerConnection? _peerConnection;
  MediaStream? _localStream;
  MediaStream? _remoteStream;
  final List<RTCIceCandidate> _pendingCandidates = [];
  bool _remoteDescriptionSet = false;

  /// Callback invoked when a new incoming call arrives so UI can push CallScreen.
  void Function(CallPeerInfo peer, String callId)? onIncomingCall;

  static const MethodChannel _callKitChannel = MethodChannel('portal/callkit');
  bool get _isIOS => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  static const Map<String, dynamic> _rtcConfig = {
    'iceServers': [
      {'urls': 'stun:stun.l.google.com:19302'},
      {'urls': 'stun:stun1.l.google.com:19302'},
      {'urls': 'stun:stun2.l.google.com:19302'},
      {'urls': 'stun:stun.cloudflare.com:3478'},
    ],
    'sdpSemantics': 'unified-plan',
  };

  void init() {
    if (_initialized) return;
    _initialized = true;
    _wsSub = WebSocketService.instance.events.listen(_handleWsEvent);
    if (_isIOS) {
      _callKitChannel.setMethodCallHandler(_handleCallKitAction);
    }
  }

  Future<dynamic> _handleCallKitAction(MethodCall call) async {
    final args = call.arguments is Map
        ? Map<String, dynamic>.from(call.arguments as Map)
        : const <String, dynamic>{};
    final cid = args['callId']?.toString() ?? '';
    if (cid.isEmpty || cid != _callId) return null;

    switch (call.method) {
      case 'onAccept':
        if (_state == CallState.incoming && _peer != null) {
          final peer = _peer!;
          await acceptIncomingCall();
          onIncomingCall?.call(peer, cid);
        }
        break;
      case 'onDeclineOrEnd':
        if (_state == CallState.incoming) {
          declineIncomingCall(fromCallKit: true);
        } else if (_state != CallState.idle && _state != CallState.ended) {
          endCall(fromCallKit: true);
        }
        break;
      case 'onMuteChanged':
        final muted = args['muted'] == true;
        if (_isMuted != muted) {
          toggleMute();
        }
        break;
    }
    return null;
  }

  void _endCallKit(String? cid) {
    if (!_isIOS || cid == null || cid.isEmpty) return;
    _callKitChannel.invokeMethod('endCall', {'callId': cid}).catchError((_) {});
  }

  String get formattedDuration {
    final mins = (_durationSeconds ~/ 60).toString().padLeft(2, '0');
    final secs = (_durationSeconds % 60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }

  Future<bool> _ensureMicPermission() async {
    if (kIsWeb) return true;
    final status = await Permission.microphone.status;
    if (status.isGranted) return true;
    final req = await Permission.microphone.request();
    return req.isGranted;
  }

  Future<bool> startOutgoingCall(CallPeerInfo target) async {
    init();
    if (_state != CallState.idle) return false;

    final hasMic = await _ensureMicPermission();
    if (!hasMic) {
      return false;
    }

    WebSocketService.instance.ensureConnected();

    final id = 'call_${DateTime.now().millisecondsSinceEpoch}_${target.userId}';
    _callId = id;
    _peer = target;
    _isMuted = false;
    _isPeerMuted = false;
    _isSpeakerOn = false;
    _isMinimized = false;
    _audioLevel = 0.0;
    _durationSeconds = 0;
    _endReasonText = 'Звонок завершён';
    _state = CallState.ringing;
    notifyListeners();

    WebSocketService.instance.send({
      'type': 'call_user',
      'targetUserId': target.userId,
      'callId': id,
      'isVideo': false,
    });

    return true;
  }

  Future<void> acceptIncomingCall() async {
    if (_state != CallState.incoming || _callId == null || _peer == null) return;

    final hasMic = await _ensureMicPermission();
    if (!hasMic) {
      declineIncomingCall();
      return;
    }

    _state = CallState.connecting;
    notifyListeners();

    await _setupPeerConnection();

    WebSocketService.instance.send({
      'type': 'call_accept',
      'targetUserId': _peer!.userId,
      'callId': _callId,
    });
  }

  void declineIncomingCall({bool fromCallKit = false}) {
    final cid = _callId;
    if (_callId != null && _peer != null) {
      WebSocketService.instance.send({
        'type': 'call_decline',
        'targetUserId': _peer!.userId,
        'callId': _callId,
        'reason': 'declined',
      });
    }
    if (!fromCallKit) {
      _endCallKit(cid);
    }
    _finishCall('Отклонён');
  }

  void minimizeCall() {
    if (_state == CallState.idle || _state == CallState.ended) return;
    if (!_isMinimized) {
      _isMinimized = true;
      notifyListeners();
    }
  }

  void expandCall() {
    if (_isMinimized) {
      _isMinimized = false;
      notifyListeners();
    }
  }

  void endCall({bool fromCallKit = false}) {
    if (_state == CallState.idle || _state == CallState.ended) return;
    if (_state == CallState.incoming) {
      declineIncomingCall(fromCallKit: fromCallKit);
      return;
    }
    final cid = _callId;
    if (_callId != null && _peer != null) {
      WebSocketService.instance.send({
        'type': 'call_end',
        'targetUserId': _peer!.userId,
        'callId': _callId,
        'reason': 'hangup',
      });
    }
    if (!fromCallKit) {
      _endCallKit(cid);
    }
    _finishCall('Звонок завершён');
  }

  void toggleMute() {
    _isMuted = !_isMuted;
    if (_localStream != null) {
      for (final track in _localStream!.getAudioTracks()) {
        track.enabled = !_isMuted;
      }
    }
    if (_callId != null && _peer != null) {
      WebSocketService.instance.send({
        'type': 'call_signal',
        'targetUserId': _peer!.userId,
        'callId': _callId,
        'signal': {
          'type': 'mute_state',
          'muted': _isMuted,
        },
      });
    }
    notifyListeners();
  }

  Future<void> toggleSpeaker() async {
    _isSpeakerOn = !_isSpeakerOn;
    try {
      await Helper.setSpeakerphoneOn(_isSpeakerOn);
    } catch (_) {}
    notifyListeners();
  }

  Future<void> _setupPeerConnection() async {
    if (_peerConnection != null) return;

    final pc = await createPeerConnection(_rtcConfig);
    _peerConnection = pc;
    _remoteDescriptionSet = false;
    _pendingCandidates.clear();

    // Capture crisp voice audio with hardware AEC/NS/AGC
    final stream = await navigator.mediaDevices.getUserMedia({
      'audio': {
        'echoCancellation': true,
        'noiseSuppression': true,
        'autoGainControl': true,
      },
      'video': false,
    });
    _localStream = stream;

    for (final track in stream.getAudioTracks()) {
      track.enabled = !_isMuted;
      await pc.addTrack(track, stream);
    }

    try {
      await Helper.setSpeakerphoneOn(_isSpeakerOn);
    } catch (_) {}

    pc.onIceCandidate = (RTCIceCandidate candidate) {
      if (_callId == null || _peer == null || candidate.candidate == null) return;
      WebSocketService.instance.send({
        'type': 'call_signal',
        'targetUserId': _peer!.userId,
        'callId': _callId,
        'signal': {
          'type': 'candidate',
          'candidate': candidate.candidate,
          'sdpMid': candidate.sdpMid,
          'sdpMLineIndex': candidate.sdpMLineIndex,
        },
      });
    };

    pc.onTrack = (RTCTrackEvent event) {
      if (event.streams.isNotEmpty) {
        _remoteStream = event.streams.first;
      }
      if (event.track.kind == 'audio') {
        event.track.enabled = true;
      }
    };

    pc.onAddStream = (MediaStream stream) {
      _remoteStream = stream;
      for (final t in stream.getAudioTracks()) {
        t.enabled = true;
      }
    };

    pc.onIceConnectionState = (RTCIceConnectionState state) {
      if (state == RTCIceConnectionState.RTCIceConnectionStateConnected ||
          state == RTCIceConnectionState.RTCIceConnectionStateCompleted) {
        _onCallConnected();
      } else if (state == RTCIceConnectionState.RTCIceConnectionStateFailed) {
        _finishCall('Ошибка соединения');
      }
    };

    pc.onConnectionState = (RTCPeerConnectionState state) {
      if (state == RTCPeerConnectionState.RTCPeerConnectionStateConnected) {
        _onCallConnected();
      } else if (state == RTCPeerConnectionState.RTCPeerConnectionStateFailed) {
        _finishCall('Ошибка соединения');
      }
    };
  }

  void _onCallConnected() {
    if (_state == CallState.connected || _state == CallState.ended || _state == CallState.idle) {
      return;
    }
    _state = CallState.connected;
    _durationSeconds = 0;
    _durationTimer?.cancel();
    _durationTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_state == CallState.connected) {
        _durationSeconds++;
        notifyListeners();
      }
    });
    _startAudioLevelPolling();
    notifyListeners();
  }

  void _startAudioLevelPolling() {
    _statsTimer?.cancel();
    _statsTimer = Timer.periodic(const Duration(milliseconds: 110), (_) async {
      final pc = _peerConnection;
      if (pc == null || _state != CallState.connected) return;
      try {
        final reports = await pc.getStats();
        double maxLevel = 0.0;
        for (final report in reports) {
          final values = report.values;
          if (report.type == 'inbound-rtp' ||
              report.type == 'media-source' ||
              report.type == 'track') {
            final kind = values['kind'] ?? values['mediaType'];
            if (kind != null && kind != 'audio') continue;
            final raw = values['audioLevel'];
            if (raw is num) {
              final lvl = raw.toDouble().clamp(0.0, 1.0);
              if (lvl > maxLevel) maxLevel = lvl;
            }
          }
        }
        // Normalize typical speech audioLevel (0.01..0.35 -> 0..1)
        final normalized = (maxLevel * 3.2).clamp(0.0, 1.0);
        if ((normalized - _audioLevel).abs() > 0.015) {
          _audioLevel = normalized;
          notifyListeners();
        }
      } catch (_) {}
    });
  }

  void _handleWsEvent(Map<String, dynamic> event) async {
    final type = event['type']?.toString();
    if (type == null) return;

    if (type == 'incoming_call') {
      final incomingCallId = event['callId']?.toString() ?? '';
      final fromUserId = _parseInt(event['fromUserId']);
      if (incomingCallId.isEmpty || fromUserId <= 0) return;

      // Ignore if already in another call
      if (_state != CallState.idle) {
        WebSocketService.instance.send({
          'type': 'call_decline',
          'targetUserId': fromUserId,
          'callId': incomingCallId,
          'reason': 'busy',
        });
        return;
      }

      final fromUser = event['fromUser'] is Map
          ? Map<String, dynamic>.from(event['fromUser'] as Map)
          : <String, dynamic>{};
      final fName = (fromUser['first_name'] ?? '').toString().trim();
      final lName = (fromUser['last_name'] ?? '').toString().trim();
      final uname = (fromUser['username'] ?? '').toString().trim();
      final displayName = '$fName $lName'.trim().isNotEmpty
          ? '$fName $lName'.trim()
          : (uname.isNotEmpty ? '@$uname' : 'Пользователь');

      final peerInfo = CallPeerInfo(
        userId: fromUserId,
        name: displayName,
        avatar: (fromUser['avatar'] ?? '').toString(),
        verification: (fromUser['verification'] ?? 'none').toString(),
      );

      _callId = incomingCallId;
      _peer = peerInfo;
      _isMuted = false;
      _isPeerMuted = false;
      _isSpeakerOn = false;
      _durationSeconds = 0;
      _state = CallState.incoming;
      notifyListeners();

      if (_isIOS) {
        _callKitChannel.invokeMethod('reportIncomingCall', {
          'callId': incomingCallId,
          'callerName': displayName,
        }).catchError((_) {
          onIncomingCall?.call(peerInfo, incomingCallId);
        });
      } else {
        onIncomingCall?.call(peerInfo, incomingCallId);
      }
      return;
    }

    if (type == 'call_accepted') {
      final cid = event['callId']?.toString();
      if (cid != _callId || _peer == null) return;

      _state = CallState.connecting;
      notifyListeners();

      await _setupPeerConnection();
      final pc = _peerConnection;
      if (pc == null) return;

      final offer = await pc.createOffer({
        'offerToReceiveAudio': true,
        'offerToReceiveVideo': false,
      });
      await pc.setLocalDescription(offer);

      WebSocketService.instance.send({
        'type': 'call_signal',
        'targetUserId': _peer!.userId,
        'callId': _callId,
        'signal': {
          'type': 'offer',
          'sdp': offer.sdp,
        },
      });
      return;
    }

    if (type == 'call_signal') {
      final cid = event['callId']?.toString();
      if (cid != _callId || _peer == null) return;
      final signal = event['signal'];
      if (signal is! Map) return;

      final sigType = signal['type']?.toString();
      if (sigType == 'offer') {
        await _setupPeerConnection();
        final pc = _peerConnection;
        if (pc == null) return;

        final sdp = signal['sdp']?.toString() ?? '';
        await pc.setRemoteDescription(RTCSessionDescription(sdp, 'offer'));
        _remoteDescriptionSet = true;
        await _flushPendingCandidates();

        final answer = await pc.createAnswer({
          'offerToReceiveAudio': true,
          'offerToReceiveVideo': false,
        });
        await pc.setLocalDescription(answer);

        WebSocketService.instance.send({
          'type': 'call_signal',
          'targetUserId': _peer!.userId,
          'callId': _callId,
          'signal': {
            'type': 'answer',
            'sdp': answer.sdp,
          },
        });
      } else if (sigType == 'answer') {
        final pc = _peerConnection;
        if (pc == null) return;
        final sdp = signal['sdp']?.toString() ?? '';
        await pc.setRemoteDescription(RTCSessionDescription(sdp, 'answer'));
        _remoteDescriptionSet = true;
        await _flushPendingCandidates();
      } else if (sigType == 'mute_state') {
        _isPeerMuted = signal['muted'] == true;
        notifyListeners();
      } else if (sigType == 'candidate') {
        final candStr = signal['candidate']?.toString() ?? '';
        final sdpMid = signal['sdpMid']?.toString();
        final sdpMLineIndex = _parseInt(signal['sdpMLineIndex']);
        final cand = RTCIceCandidate(candStr, sdpMid, sdpMLineIndex);
        if (_remoteDescriptionSet && _peerConnection != null) {
          await _peerConnection!.addCandidate(cand);
        } else {
          _pendingCandidates.add(cand);
        }
      }
      return;
    }

    if (type == 'call_ended') {
      final cid = event['callId']?.toString();
      if (cid != _callId) return;
      final reason = event['reason']?.toString() ?? 'hangup';
      String reasonText = 'Звонок завершён';
      if (reason == 'offline') {
        reasonText = 'Пользователь не в сети';
      } else if (reason == 'no_answer') {
        reasonText = 'Нет ответа';
      } else if (reason == 'declined') {
        reasonText = 'Звонок отклонён';
      } else if (reason == 'busy') {
        reasonText = 'Абонент занят';
      }
      _finishCall(reasonText);
    }
  }

  Future<void> _flushPendingCandidates() async {
    final pc = _peerConnection;
    if (pc == null || _pendingCandidates.isEmpty) return;
    final list = List<RTCIceCandidate>.from(_pendingCandidates);
    _pendingCandidates.clear();
    for (final c in list) {
      try {
        await pc.addCandidate(c);
      } catch (_) {}
    }
  }

  void _finishCall(String reasonText) {
    _endCallKit(_callId);
    _durationTimer?.cancel();
    _durationTimer = null;
    _statsTimer?.cancel();
    _statsTimer = null;
    _audioLevel = 0.0;
    _isMinimized = false;
    _endReasonText = reasonText;
    _state = CallState.ended;
    _disposeMedia();
    notifyListeners();
  }

  void resetToIdle() {
    _durationTimer?.cancel();
    _durationTimer = null;
    _statsTimer?.cancel();
    _statsTimer = null;
    _disposeMedia();
    _state = CallState.idle;
    _callId = null;
    _peer = null;
    _durationSeconds = 0;
    _audioLevel = 0.0;
    _isMinimized = false;
    _isMuted = false;
    _isPeerMuted = false;
    _isSpeakerOn = false;
    notifyListeners();
  }

  void _disposeMedia() {
    _remoteDescriptionSet = false;
    _pendingCandidates.clear();
    try {
      _localStream?.getTracks().forEach((t) => t.stop());
      _localStream?.dispose();
    } catch (_) {}
    _localStream = null;

    try {
      _remoteStream?.getTracks().forEach((t) => t.stop());
      _remoteStream?.dispose();
    } catch (_) {}
    _remoteStream = null;

    try {
      _peerConnection?.close();
      _peerConnection?.dispose();
    } catch (_) {}
    _peerConnection = null;

    try {
      Helper.setSpeakerphoneOn(false);
    } catch (_) {}
  }

  int _parseInt(dynamic v) {
    if (v is int) return v;
    return int.tryParse(v?.toString() ?? '') ?? 0;
  }

  @override
  void dispose() {
    _wsSub?.cancel();
    _disposeMedia();
    super.dispose();
  }
}

