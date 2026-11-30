package com.markshawn.melo

import android.app.ActivityManager
import android.content.Context
import android.content.pm.PackageManager
import android.media.AudioAttributes
import android.media.AudioDeviceInfo
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioTrack
import android.os.Build
import java.util.Locale

/// 采集设备信息与音频输出能力，供设置页「设备」分类展示。
///
/// 字段结构与 PixelPlayer 的设备能力页保持一致：
/// `device` 为设备信息键值对，`playback` 为播放路径相关能力。
object DeviceInfoProvider {
    fun snapshot(context: Context): Map<String, Any?> {
        val audioManager = context.getSystemService(Context.AUDIO_SERVICE) as? AudioManager
        return linkedMapOf(
            "device" to deviceInfo(),
            "playback" to playbackInfo(context, audioManager),
        )
    }

    private fun deviceInfo(): Map<String, String> = linkedMapOf(
        "manufacturer" to Build.MANUFACTURER.replaceFirstChar { it.uppercase() },
        "model" to Build.MODEL,
        "brand" to Build.BRAND.replaceFirstChar { it.uppercase() },
        "device" to Build.DEVICE,
        "androidVersion" to Build.VERSION.RELEASE,
        "sdkVersion" to Build.VERSION.SDK_INT.toString(),
        "hardware" to Build.HARDWARE,
    )

    private fun playbackInfo(
        context: Context,
        audioManager: AudioManager?,
    ): Map<String, Any?> {
        val memory = memoryInfo(context)
        val packageManager = context.packageManager
        return linkedMapOf(
            "sampleRate" to audioManager
                ?.getProperty(AudioManager.PROPERTY_OUTPUT_SAMPLE_RATE)
                ?.toIntOrNull(),
            "framesPerBuffer" to audioManager
                ?.getProperty(AudioManager.PROPERTY_OUTPUT_FRAMES_PER_BUFFER)
                ?.toIntOrNull(),
            "pcmFloatSupported" to isPcmFloatSupported(),
            "lowLatencySupported" to
                packageManager.hasSystemFeature(PackageManager.FEATURE_AUDIO_LOW_LATENCY),
            "proAudioSupported" to
                packageManager.hasSystemFeature(PackageManager.FEATURE_AUDIO_PRO),
            "offloadFormats" to offloadSupportedFormats(),
            "outputs" to outputRoutes(audioManager),
            "availableRamBytes" to memory?.first,
            "totalRamBytes" to memory?.second,
            "engineVersion" to engineVersion(),
        )
    }

    /// 通过创建 PCM_FLOAT 音轨判断设备是否支持 32 位浮点输出。
    private fun isPcmFloatSupported(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) {
            return false
        }
        val minBuffer = runCatching {
            AudioTrack.getMinBufferSize(
                44_100,
                AudioFormat.CHANNEL_OUT_STEREO,
                AudioFormat.ENCODING_PCM_FLOAT,
            )
        }.getOrDefault(0)
        if (minBuffer <= 0) {
            return false
        }

        return runCatching {
            val track = AudioTrack.Builder()
                .setAudioFormat(
                    AudioFormat.Builder()
                        .setEncoding(AudioFormat.ENCODING_PCM_FLOAT)
                        .setSampleRate(44_100)
                        .setChannelMask(AudioFormat.CHANNEL_OUT_STEREO)
                        .build()
                )
                .setAudioAttributes(
                    AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_MEDIA)
                        .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
                        .build()
                )
                .setBufferSizeInBytes(minBuffer)
                .setTransferMode(AudioTrack.MODE_STREAM)
                .build()
            val initialized = track.state == AudioTrack.STATE_INITIALIZED
            track.release()
            initialized
        }.getOrDefault(false)
    }

    /// 当前系统支持硬件卸载（hardware offload）的压缩格式。
    private fun offloadSupportedFormats(): List<String> {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            return emptyList()
        }
        val attributes = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_MEDIA)
            .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
            .build()

        return formatCandidates().mapNotNull { (label, encoding) ->
            val targetEncoding = encoding ?: return@mapNotNull null
            val supported = runCatching {
                val format = AudioFormat.Builder()
                    .setEncoding(targetEncoding)
                    .setSampleRate(44_100)
                    .setChannelMask(AudioFormat.CHANNEL_OUT_STEREO)
                    .build()
                AudioManager.isOffloadedPlaybackSupported(format, attributes)
            }.getOrDefault(false)
            if (supported) label else null
        }
    }

    private fun formatCandidates(): List<Pair<String, Int?>> = buildList {
        add("MP3" to AudioFormat.ENCODING_MP3)
        add("AAC" to AudioFormat.ENCODING_AAC_LC)
        add("FLAC" to null)
        add("Vorbis" to null)
        add("WAV" to AudioFormat.ENCODING_PCM_16BIT)
        add("Opus" to if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            AudioFormat.ENCODING_OPUS
        } else {
            null
        })
        add("ALAC" to null)
        add("AIFF" to null)
        add("AC3" to null)
        add("DTS" to null)
        add("AMR-NB" to null)
        add("AMR-WB" to null)
        add("WMA" to null)
        add("EVRC" to null)
        add("QCELP" to null)
        add("IMA-ADPCM" to null)
    }

    private fun outputRoutes(audioManager: AudioManager?): List<Map<String, String>> {
        if (audioManager == null || Build.VERSION.SDK_INT < Build.VERSION_CODES.M) {
            return emptyList()
        }
        return audioManager.getDevices(AudioManager.GET_DEVICES_OUTPUTS)
            .map { device ->
                linkedMapOf(
                    "name" to (device.productName?.toString()?.takeIf { it.isNotBlank() } ?: ""),
                    "category" to device.type.toOutputCategory(),
                )
            }
            .distinctBy { it["category"] to it["name"]?.lowercase(Locale.US) }
            .sortedBy { outputCategoryOrder(it["category"]) }
    }

    private fun Int.toOutputCategory(): String = when (this) {
        AudioDeviceInfo.TYPE_BUILTIN_EARPIECE,
        AudioDeviceInfo.TYPE_BUILTIN_SPEAKER,
        AudioDeviceInfo.TYPE_BUILTIN_SPEAKER_SAFE -> "builtIn"

        AudioDeviceInfo.TYPE_BLUETOOTH_A2DP,
        AudioDeviceInfo.TYPE_BLUETOOTH_SCO,
        AudioDeviceInfo.TYPE_BLE_HEADSET,
        AudioDeviceInfo.TYPE_BLE_SPEAKER,
        AudioDeviceInfo.TYPE_BLE_BROADCAST -> "bluetooth"

        AudioDeviceInfo.TYPE_USB_ACCESSORY,
        AudioDeviceInfo.TYPE_USB_DEVICE,
        AudioDeviceInfo.TYPE_USB_HEADSET -> "usb"

        AudioDeviceInfo.TYPE_WIRED_HEADPHONES,
        AudioDeviceInfo.TYPE_WIRED_HEADSET,
        AudioDeviceInfo.TYPE_LINE_ANALOG,
        AudioDeviceInfo.TYPE_LINE_DIGITAL -> "wired"

        AudioDeviceInfo.TYPE_HDMI,
        AudioDeviceInfo.TYPE_HDMI_ARC,
        AudioDeviceInfo.TYPE_HDMI_EARC -> "digital"

        else -> "other"
    }

    private fun outputCategoryOrder(category: String?): Int = when (category) {
        "builtIn" -> 0
        "bluetooth" -> 1
        "usb" -> 2
        "wired" -> 3
        "digital" -> 4
        else -> 5
    }

    private fun memoryInfo(context: Context): Pair<Long, Long>? {
        val manager = context.getSystemService(Context.ACTIVITY_SERVICE) as? ActivityManager
            ?: return null
        val info = ActivityManager.MemoryInfo()
        manager.getMemoryInfo(info)
        return info.availMem to info.totalMem
    }

    /// just_audio 在 Android 上基于 media3 ExoPlayer，反射读取其版本号。
    private fun engineVersion(): String? = runCatching {
        val clazz = Class.forName("androidx.media3.common.MediaLibraryInfo")
        clazz.getField("VERSION").get(null) as? String
    }.getOrNull()
}
