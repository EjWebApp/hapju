package com.example.hapju

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioTimestamp
import android.media.AudioTrack
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "hapju/audio")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "outputLatencyMs" -> Thread {
                        val ms = measuredLatencyMs() ?: reportedLatencyMs()
                        runOnUiThread { result.success(ms) }
                    }.start()
                    else -> result.notImplemented()
                }
            }
    }

    /// 앱이 낸 소리가 스피커나 이어폰에서 실제로 들리기까지 걸리는 시간(ms).
    /// 무음을 잠깐 틀고, 써 넣은 위치와 지금 들리는 위치의 차이를 잰다.
    /// 블루투스 이어폰이면 안드로이드가 이 위치에 이어폰 지연을 넣어 준다
    /// (동영상 앱이 화면과 소리를 맞추는 방법).
    private fun measuredLatencyMs(): Int? {
        val rate = 48000
        val minBuf = AudioTrack.getMinBufferSize(
            rate, AudioFormat.CHANNEL_OUT_STEREO, AudioFormat.ENCODING_PCM_16BIT
        )
        if (minBuf <= 0) return null
        val track = try {
            AudioTrack.Builder()
                .setAudioAttributes(
                    AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_MEDIA)
                        .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
                        .build()
                )
                .setAudioFormat(
                    AudioFormat.Builder()
                        .setSampleRate(rate)
                        .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                        .setChannelMask(AudioFormat.CHANNEL_OUT_STEREO)
                        .build()
                )
                .setBufferSizeInBytes(minBuf)
                .setTransferMode(AudioTrack.MODE_STREAM)
                .build()
        } catch (e: Throwable) {
            return null
        }
        return try {
            val silence = ByteArray(minBuf)
            val ts = AudioTimestamp()
            val values = mutableListOf<Double>()
            var written = 0L
            track.play()
            val start = System.nanoTime()
            while (System.nanoTime() - start < 1_500_000_000L && values.size < 12) {
                val n = track.write(silence, 0, silence.size)
                if (n < 0) break
                written += n / 4
                // 시작 직후의 위치는 흔들리므로 0.4초 뒤부터 쓴다.
                if (System.nanoTime() - start < 400_000_000L) continue
                if (!track.getTimestamp(ts) || ts.framePosition <= 0) continue
                val heardNow =
                    ts.framePosition + (System.nanoTime() - ts.nanoTime) * rate / 1e9
                values.add((written - heardNow) * 1000 / rate)
            }
            if (values.size < 3) null
            else values.sorted()[values.size / 2].toInt().takeIf { it in 1..1000 }
        } catch (e: Throwable) {
            null
        } finally {
            try {
                track.stop()
            } catch (_: Throwable) {
            }
            track.release()
        }
    }

    /// 장치가 알려 주는 값. 재지 못했을 때만 쓴다.
    private fun reportedLatencyMs(): Int? {
        return try {
            val am = getSystemService(Context.AUDIO_SERVICE) as AudioManager
            val m = AudioManager::class.java.getMethod("getOutputLatency", Int::class.javaPrimitiveType)
            (m.invoke(am, AudioManager.STREAM_MUSIC) as Int).takeIf { it in 1..1000 }
        } catch (e: Throwable) {
            null
        }
    }
}
