import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:agora_rtc_engine/agora_rtc_engine.dart';
import 'package:cloud_functions/cloud_functions.dart';

enum AudioEngineType { agora, none }
enum AudioCallStatus { disconnected, connecting, connected, error, webUnsupported }

class AudioCallService extends ChangeNotifier {
  RtcEngine? _agoraEngine;
  AudioEngineType _currentEngine = AudioEngineType.none;
  AudioCallStatus _status = AudioCallStatus.disconnected;
  
  AudioEngineType get currentEngine => _currentEngine;
  AudioCallStatus get status => _status;
  
  bool _isMuted = false;
  bool get isMuted => _isMuted;

  bool get isJoined => _status == AudioCallStatus.connected;

  Future<void> initEngineAndJoin(
    String sessionId,
    int uid,
    String agoraAppId,
  ) async {
    if (_status == AudioCallStatus.connected || _status == AudioCallStatus.connecting) {
      return; // Already connecting or connected
    }
    
    if (kIsWeb) {
      _status = AudioCallStatus.webUnsupported;
      notifyListeners();
      return;
    }
    
    _status = AudioCallStatus.connecting;
    notifyListeners();

    try {
      if (agoraAppId.isNotEmpty) {
        final safeUid = uid & 0xFFFFFFFF;
        final callable = FirebaseFunctions.instanceFor(
          region: 'us-central1',
        ).httpsCallable('createAgoraRtcToken');
        final result = await callable.call({
          'sessionId': sessionId,
          'uid': safeUid,
        });
        final data = result.data;
        if (data is! Map) {
          throw StateError('Agora token response is invalid.');
        }

        final appId = data['appId'];
        final channelName = data['channelName'];
        final token = data['token'];
        final responseUid = data['uid'];
        if (appId is! String || appId.isEmpty) {
          throw StateError('Agora token response has no app ID.');
        }
        if (channelName is! String || channelName.isEmpty) {
          throw StateError('Agora token response has no channel name.');
        }
        if (token is! String || token.isEmpty) {
          throw StateError('Agora token response has no token.');
        }
        if (responseUid is! int || responseUid != safeUid) {
          throw StateError('Agora token response has an invalid UID.');
        }

        await _initAgora(appId);
        await _joinAgoraChannel(appId, channelName, responseUid, token);
        _currentEngine = AudioEngineType.agora;
      } else {
        throw Exception("Agora App ID is missing");
      }
    } catch (e) {
      debugPrint('Agora connection failed: $e');
      _status = AudioCallStatus.error;
      _currentEngine = AudioEngineType.none;
    }
    notifyListeners();
  }

  // --- Agora Setup ---
  Future<void> _initAgora(String appId) async {
    _agoraEngine = createAgoraRtcEngine();
    await _agoraEngine!.initialize(RtcEngineContext(appId: appId));
    
    _agoraEngine!.registerEventHandler(
      RtcEngineEventHandler(
        onJoinChannelSuccess: (RtcConnection connection, int elapsed) {
          debugPrint("Agora joined channel: ${connection.channelId}");
          _status = AudioCallStatus.connected;
          notifyListeners();
        },
        onUserJoined: (RtcConnection connection, int remoteUid, int elapsed) {
          debugPrint("Agora remote user joined: $remoteUid");
        },
        onUserOffline: (RtcConnection connection, int remoteUid, UserOfflineReasonType reason) {
          debugPrint("Agora remote user left: $remoteUid");
        },
        onError: (ErrorCodeType err, String msg) {
          debugPrint("Agora Error: $err, $msg");
          if (_status == AudioCallStatus.connecting) {
             throw Exception("Agora connection error: $msg");
          }
        },
      ),
    );
    await _agoraEngine!.enableAudio();
    await _agoraEngine!.setClientRole(role: ClientRoleType.clientRoleBroadcaster);
  }

  Future<void> _joinAgoraChannel(
    String appId,
    String channelName,
    int uid,
    String token,
  ) async {
    if (appId.isEmpty) {
      throw StateError('Agora App ID is missing.');
    }
    await _agoraEngine!.joinChannel(
      token: token,
      channelId: channelName,
      uid: uid,
      options: const ChannelMediaOptions(
        channelProfile: ChannelProfileType.channelProfileCommunication,
        clientRoleType: ClientRoleType.clientRoleBroadcaster,
      ),
    );
  }

  Future<void> toggleMute() async {
    _isMuted = !_isMuted;
    if (_currentEngine == AudioEngineType.agora && _agoraEngine != null) {
      await _agoraEngine!.muteLocalAudioStream(_isMuted);
    }
    notifyListeners();
  }

  Future<void> leaveChannel() async {
    if (_currentEngine == AudioEngineType.agora && _agoraEngine != null) {
      await _agoraEngine!.leaveChannel();
      await _agoraEngine!.release();
      _agoraEngine = null;
    }
    _status = AudioCallStatus.disconnected;
    _currentEngine = AudioEngineType.none;
    notifyListeners();
  }
  
  @override
  void dispose() {
    leaveChannel();
    super.dispose();
  }
}
