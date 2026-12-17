import 'dart:async';

import 'package:flutter/material.dart';
import 'package:youtube_player_iframe/youtube_player_iframe.dart';

import '../audio/beat_engine.dart';

/// 유튜브 영상 패널. youtube_player_iframe 사용 부분을 이 파일에만 모아 두었다.
/// 패키지가 바뀌어 API 가 달라지면 이 파일만 고치면 된다.
class VideoPanel extends StatefulWidget {
  const VideoPanel(
      {super.key, required this.videoId, this.showControls = true});

  final String videoId;
  final bool showControls;

  /// 유튜브 링크에서 영상 id 를 꺼낸다. 형식이 아니면 null.
  static String? idFrom(String url) =>
      YoutubePlayerController.convertUrlToId(url);

  @override
  State<VideoPanel> createState() => VideoPanelState();
}

class VideoPanelState extends State<VideoPanel> {
  late YoutubePlayerController _controller = _create();

  YoutubePlayerController _create() => YoutubePlayerController.fromVideoId(
        videoId: widget.videoId,
        params: YoutubePlayerParams(
          showControls: widget.showControls,
          showFullscreenButton: false,
          strictRelatedVideos: true,
        ),
      );

  @override
  void didUpdateWidget(covariant VideoPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.videoId != widget.videoId) {
      unawaited(_controller.close());
      _controller = _create();
    }
  }

  Future<void> playFrom(double sec) async {
    final c = _controller;
    await c.unMute();
    await c.seekTo(seconds: sec, allowSeekAhead: true);
    await c.playVideo();
  }

  Future<void> pause() => _controller.pauseVideo();

  /// 지금 재생 위치(초). 아직 준비되지 않았으면 null.
  Future<double?> position() => _read(() => _controller.currentTime);

  /// 재생 중인 영상이 시각 at([BeatEngine.seconds])에 pos 초였다. 오차는 최대 error 초.
  /// 재생 중이 아니면 null.
  Future<({double at, double pos, double error})?> clock() async {
    if (!playing) return null;
    final before = BeatEngine.seconds;
    final pos = await position();
    final after = BeatEngine.seconds;
    if (pos == null || !mounted || !playing) return null;
    return (at: (before + after) / 2, pos: pos, error: (after - before) / 2);
  }

  /// 영상 길이(초)
  Future<double?> duration() => _read(() => _controller.duration);

  Future<double?> _read(Future<double> Function() get) async {
    try {
      return await get().timeout(const Duration(seconds: 1));
    } catch (_) {
      return null;
    }
  }

  bool get playing => _controller.value.playerState == PlayerState.playing;

  bool get ended => _controller.value.playerState == PlayerState.ended;

  @override
  void dispose() {
    unawaited(_controller.close());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // 플레이어 안의 LayoutBuilder 는 고유 높이를 계산하지 못해서,
    // SliverFillRemaining 안에 그대로 넣으면 화면 전체가 그려지지 않는다.
    // 높이를 정해 주면 그 계산이 플레이어까지 내려가지 않는다.
    return SizedBox(
      height: MediaQuery.sizeOf(context).width * 9 / 16,
      child: YoutubePlayer(
          key: ObjectKey(_controller),
          controller: _controller,
          aspectRatio: 16 / 9),
    );
  }
}
