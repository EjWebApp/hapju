import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:record/record.dart';

import 'beat_engine.dart';
import 'wav.dart';

/// 녹음한 소리와, 첫 샘플이 들어온 시각([BeatEngine.seconds] 기준)
class MicTake {
  const MicTake(this.pcm, this.startedAt);
  final Pcm pcm;
  final double startedAt;
}

/// 마이크. 테스트에서는 가짜로 바꿔 끼운다.
abstract class Mic {
  /// 마이크 권한을 확인하고, 없으면 물어본다.
  Future<bool> allow();
  Future<void> start();
  Future<MicTake?> stop();
}

class DeviceMic implements Mic {
  static const rate = 48000;

  /// 서버가 받는 파일 하나의 최대 크기(50MB, 약 8분 40초). 넘는 부분은 버린다.
  static const maxBytes = 50 * 1024 * 1024 - 44;

  AudioRecorder? _recorder;
  StreamSubscription<Uint8List>? _sub;
  var _data = BytesBuilder(copy: false);
  int _samples = 0;
  double _startedAt = double.infinity;

  @override
  Future<bool> allow() async {
    final r = AudioRecorder();
    try {
      return await r.hasPermission();
    } finally {
      unawaited(r.dispose());
    }
  }

  @override
  Future<void> start() async {
    // 마이크를 켜는 순간에는 오디오 출력 장치가 열리지 않을 수 있어서,
    // 박자 소리를 낼 엔진을 먼저 띄워 둔다.
    await BeatEngine.prepare();
    final r = _recorder = AudioRecorder();
    _data = BytesBuilder(copy: false);
    _samples = 0;
    _startedAt = double.infinity;
    final device = await _builtInMic(r);
    // 악기 소리가 깎이지 않게 에코·잡음 제거와 자동 볼륨은 끈다 (기본값).
    final stream = await r.startStream(RecordConfig(
      device: device,
      encoder: AudioEncoder.pcm16bits,
      sampleRate: rate,
      numChannels: 1,
      audioInterruption: AudioInterruptionMode.none,
      androidConfig: const AndroidRecordConfig(
        // 음성 인식용 입력은 갤럭시에서 소리가 아주 작게 들어온다.
        // 기본 녹음 앱과 같은 일반 마이크 입력을 쓴다.
        audioSource: AndroidAudioSource.mic,
        // 켜면 블루투스 이어폰이 통화 모드로 바뀌어 듣는 소리가 나빠진다.
        manageBluetooth: false,
      ),
    ));
    _sub = stream.listen(_onData);
  }

  /// 폰 본체 마이크. 이어폰을 꽂으면 기본 마이크가 이어폰 마이크로 바뀌는데,
  /// 이어폰 마이크는 악기 소리를 잘 담지 못한다. 없으면 null(기본 마이크).
  static Future<InputDevice?> _builtInMic(AudioRecorder r) async {
    try {
      final all = await r.listInputDevices();
      return all.where((d) => d.type == InputDeviceType.builtIn).firstOrNull;
    } catch (e) {
      return null;
    }
  }

  void _onData(Uint8List chunk) {
    final now = BeatEngine.seconds;
    _samples += chunk.length ~/ 2;
    // 조각은 늦게 올 수는 있어도 일찍 올 수는 없으므로 가장 이른 값이 실제에 가깝다.
    // 오래 재면 두 시계가 조금씩 벌어지므로 앞 10초만 본다.
    final at = _samples / rate;
    if (at < 10) _startedAt = min(_startedAt, now - at);
    if (_data.length + chunk.length <= maxBytes) _data.add(chunk);
  }

  @override
  Future<MicTake?> stop() async {
    final r = _recorder;
    _recorder = null;
    if (r == null) return null;
    try {
      await r.stop();
    } finally {
      await _sub?.cancel();
      _sub = null;
      unawaited(r.dispose());
    }
    final bytes = _data.takeBytes();
    if (bytes.length < 2) return null;
    return MicTake(
        Pcm(Int16List.sublistView(bytes, 0, bytes.length & ~1), rate),
        _startedAt);
  }
}
