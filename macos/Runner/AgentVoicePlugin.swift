import AVFoundation
import Cocoa
import CoreAudio
import FlutterMacOS
import Speech

/// Native macOS real-time speech recognition & expressive audio playback plugin for AI Agent voice interaction.
/// Uses Apple `SFSpeechRecognizer` + `AVAudioEngine` + `AVAudioPlayer` + `AVSpeechSynthesizer` with zero external dependencies.
final class AgentVoicePlugin: NSObject, FlutterPlugin, FlutterStreamHandler, AVSpeechSynthesizerDelegate, AVAudioPlayerDelegate {
    private static let methodChannelName = "com.hoangquoc.hub/agent_voice"
    private static let eventChannelName = "com.hoangquoc.hub/agent_voice_events"

    static let shared = AgentVoicePlugin()

    private var eventSink: FlutterEventSink?
    private var audioEngine = AVAudioEngine()
    private let speechSynthesizer = AVSpeechSynthesizer()
    private var audioPlayer: AVAudioPlayer?
    private var speechRecognizer: SFSpeechRecognizer?
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?

    private var isListening = false
    private var isStopping = false
    private var isSpeaking = false
    private var sessionToken: Int = 0
    private var ttsToken: Int = 0
    private var lastLevelEmitAt: CFTimeInterval = 0
    private var stopFallbackWorkItem: DispatchWorkItem?

    override init() {
        super.init()
        speechSynthesizer.delegate = self
    }

    static func register(with registrar: FlutterPluginRegistrar) {
        let instance = AgentVoicePlugin.shared
        let methodChannel = FlutterMethodChannel(
            name: methodChannelName,
            binaryMessenger: registrar.messenger
        )
        let eventChannel = FlutterEventChannel(
            name: eventChannelName,
            binaryMessenger: registrar.messenger
        )
        registrar.addMethodCallDelegate(instance, channel: methodChannel)
        eventChannel.setStreamHandler(instance)
    }

    // MARK: - FlutterStreamHandler

    func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
        self.eventSink = events
        return nil
    }

    func onCancel(withArguments arguments: Any?) -> FlutterError? {
        self.eventSink = nil
        return nil
    }

    // MARK: - Method Channel

    func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        switch call.method {
        case "startListening":
            let args = call.arguments as? [String: Any]
            let localeId = (args?["locale"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let resolvedLocale = (localeId?.isEmpty == false) ? localeId! : "vi-VN"
            guard hasUsableAudioInputDevice() else {
                result(FlutterError(
                    code: "NO_MICROPHONE_DEVICE",
                    message: "Không tìm thấy thiết bị Micro đầu vào trên máy Mac này. Hãy cắm Micro USB, đeo tai nghe Bluetooth/AirPods, bật Continuity Microphone từ iPhone — hoặc gõ câu hỏi ngay bên dưới để AI trả lời bằng giọng nói.",
                    details: nil
                ))
                return
            }
            requestPermissionsAndStart(localeId: resolvedLocale, result: result)

        case "stopListening":
            stopListening()
            result(["ok": true])

        case "cancelListening":
            cancelListening()
            result(["ok": true])

        case "speak":
            let args = call.arguments as? [String: Any]
            let text = (args?["text"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let localeId = (args?["locale"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let resolvedLocale = (localeId?.isEmpty == false) ? localeId! : "vi-VN"
            let rate = args?["rate"] as? Double
            speak(text: text, localeId: resolvedLocale, rate: rate, result: result)

        case "playAudio":
            let args = call.arguments as? [String: Any]
            guard let typed = args?["bytes"] as? FlutterStandardTypedData, !typed.data.isEmpty else {
                result(FlutterError(
                    code: "AUDIO_BYTES_EMPTY",
                    message: "Dữ liệu âm thanh trống.",
                    details: nil
                ))
                return
            }
            playAudio(data: typed.data, result: result)

        case "stopSpeaking":
            stopSpeaking(emitCancelled: true)
            result(["ok": true])

        case "openSettings":
            DispatchQueue.main.async {
                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") {
                    NSWorkspace.shared.open(url)
                }
            }
            result(["ok": true])

        default:
            result(FlutterMethodNotImplemented)
        }
    }

    // MARK: - Permissions & Lifecycle

    private func requestPermissionsAndStart(localeId: String, result: @escaping FlutterResult) {
        SFSpeechRecognizer.requestAuthorization { [weak self] speechStatus in
            DispatchQueue.main.async {
                guard let self = self else { return }
                switch speechStatus {
                case .authorized:
                    self.requestMicrophoneAndStart(localeId: localeId, result: result)
                case .denied:
                    result(FlutterError(
                        code: "PERMISSION_DENIED_SPEECH",
                        message: "Chưa cấp quyền Nhận diện giọng nói. Hãy bật trong Cài đặt hệ thống → Quyền riêng tư & Bảo mật → Nhận diện giọng nói.",
                        details: nil
                    ))
                case .restricted:
                    result(FlutterError(
                        code: "PERMISSION_RESTRICTED_SPEECH",
                        message: "Máy Mac đang hạn chế tính năng Nhận diện giọng nói.",
                        details: nil
                    ))
                case .notDetermined:
                    result(FlutterError(
                        code: "PERMISSION_NOT_DETERMINED",
                        message: "Chưa xác nhận quyền Nhận diện giọng nói.",
                        details: nil
                    ))
                @unknown default:
                    result(FlutterError(
                        code: "PERMISSION_UNKNOWN",
                        message: "Không thể xác minh quyền Nhận diện giọng nói.",
                        details: nil
                    ))
                }
            }
        }
    }

    private func requestMicrophoneAndStart(localeId: String, result: @escaping FlutterResult) {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            beginRecognition(localeId: localeId, result: result)
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .audio) { [weak self] granted in
                DispatchQueue.main.async {
                    guard let self = self else { return }
                    if granted {
                        self.beginRecognition(localeId: localeId, result: result)
                    } else {
                        result(FlutterError(
                            code: "PERMISSION_DENIED_MIC",
                            message: "Chưa cấp quyền Micro. Hãy bật trong Cài đặt hệ thống → Quyền riêng tư & Bảo mật → Micro.",
                            details: nil
                        ))
                    }
                }
            }
        default:
            result(FlutterError(
                code: "PERMISSION_DENIED_MIC",
                message: "Chưa cấp quyền Micro. Hãy bật trong Cài đặt hệ thống → Quyền riêng tư & Bảo mật → Micro.",
                details: nil
            ))
        }
    }

    /// Checks CoreAudio hardware directly for a usable default input device with >= 1 input channel.
    /// Prevents touching `AVAudioEngine.inputNode` on headless Macs (e.g. Mac mini without a mic),
    /// where `installTap` throws an uncaught Objective-C `NSException` (`SIGABRT`).
    private func hasUsableAudioInputDevice() -> Bool {
        var defaultDeviceID = AudioDeviceID(kAudioObjectUnknown)
        var propSize = UInt32(MemoryLayout<AudioDeviceID>.size)
        var propAddress = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &propAddress,
            0,
            nil,
            &propSize,
            &defaultDeviceID
        )
        guard status == noErr, defaultDeviceID != kAudioObjectUnknown else {
            return false
        }

        var streamAddress = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreamConfiguration,
            mScope: kAudioDevicePropertyScopeInput,
            mElement: kAudioObjectPropertyElementMain
        )
        var bufferListSize: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(defaultDeviceID, &streamAddress, 0, nil, &bufferListSize) == noErr,
              bufferListSize > 0 else {
            return false
        }

        let rawPtr = UnsafeMutableRawPointer.allocate(
            byteCount: Int(bufferListSize),
            alignment: MemoryLayout<AudioBufferList>.alignment
        )
        defer { rawPtr.deallocate() }

        guard AudioObjectGetPropertyData(defaultDeviceID, &streamAddress, 0, nil, &bufferListSize, rawPtr) == noErr else {
            return false
        }
        let bufferList = UnsafeMutableAudioBufferListPointer(rawPtr.assumingMemoryBound(to: AudioBufferList.self))
        var totalChannels: UInt32 = 0
        for buf in bufferList {
            totalChannels += buf.mNumberChannels
        }
        return totalChannels > 0
    }

    private func beginRecognition(localeId: String, result: @escaping FlutterResult) {
        if isSpeaking || speechSynthesizer.isSpeaking || (audioPlayer?.isPlaying == true) {
            stopSpeaking(emitCancelled: true)
        }
        teardownInternal()

        guard hasUsableAudioInputDevice() else {
            result(FlutterError(
                code: "NO_MICROPHONE_DEVICE",
                message: "Không tìm thấy thiết bị Micro đầu vào trên máy Mac này. Hãy cắm Micro USB, đeo tai nghe Bluetooth/AirPods, bật Continuity Microphone từ iPhone — hoặc gõ câu hỏi ngay bên dưới để AI trả lời bằng giọng nói.",
                details: nil
            ))
            return
        }

        let requestedRecognizer = SFSpeechRecognizer(locale: Locale(identifier: localeId))
        let recognizer = requestedRecognizer ?? SFSpeechRecognizer(locale: Locale.current)
        guard let speechRec = recognizer else {
            result(FlutterError(
                code: "RECOGNIZER_UNSUPPORTED",
                message: "macOS không hỗ trợ nhận diện giọng nói cho ngôn ngữ \(localeId).",
                details: nil
            ))
            return
        }
        guard speechRec.isAvailable else {
            result(FlutterError(
                code: "RECOGNIZER_UNAVAILABLE",
                message: "Dịch vụ nhận diện giọng nói macOS tạm thời chưa sẵn sàng. Hãy bật Dictation trong System Settings hoặc kiểm tra mạng.",
                details: nil
            ))
            return
        }

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        if #available(macOS 13.0, *) {
            request.addsPunctuation = true
        }

        // Recreate AVAudioEngine cleanly per session so device/sample-rate changes never leave a stale graph.
        let engine = AVAudioEngine()
        self.audioEngine = engine
        self.speechRecognizer = speechRec
        self.recognitionRequest = request
        self.sessionToken += 1
        let activeToken = self.sessionToken
        self.isStopping = false

        var inputFormatValid = false
        var tapError: NSError?
        var startError: Error?

        let setupOk = HQTryCatchObjCException({
            let inputNode = engine.inputNode
            let hwInputFormat = inputNode.inputFormat(forBus: 0)
            let busOutputFormat = inputNode.outputFormat(forBus: 0)
            guard hwInputFormat.sampleRate > 0,
                  hwInputFormat.channelCount > 0,
                  busOutputFormat.sampleRate > 0,
                  busOutputFormat.channelCount > 0 else {
                return
            }
            inputFormatValid = true
            inputNode.removeTap(onBus: 0)
            // Passing `format: nil` lets AVAudioEngine match the live hardware bus format safely.
            inputNode.installTap(onBus: 0, bufferSize: 1024, format: nil) { [weak self] buffer, _ in
                guard let self = self else { return }
                self.recognitionRequest?.append(buffer)
                self.emitAudioLevelIfNeeded(buffer: buffer)
            }
            engine.prepare()
            do {
                try engine.start()
            } catch {
                startError = error
            }
        }, &tapError)

        if !setupOk {
            teardownInternal()
            let reason = tapError?.localizedDescription ?? "Lỗi phần cứng âm thanh macOS"
            result(FlutterError(
                code: "NO_MICROPHONE_DEVICE",
                message: "Không thể kích hoạt Micro trên máy Mac (\(reason)). Hãy kiểm tra thiết bị Micro đầu vào hoặc gõ câu hỏi ngay bên dưới.",
                details: nil
            ))
            return
        }

        if !inputFormatValid {
            teardownInternal()
            result(FlutterError(
                code: "NO_MICROPHONE_DEVICE",
                message: "Không tìm thấy micro đầu vào khả dụng trên máy Mac. Hãy cắm Micro/tai nghe hoặc gõ câu hỏi ngay bên dưới.",
                details: nil
            ))
            return
        }

        if let err = startError {
            teardownInternal()
            result(FlutterError(
                code: "AUDIO_ENGINE_FAILED",
                message: "Không thể khởi động micro: \(err.localizedDescription)",
                details: nil
            ))
            return
        }

        self.isListening = true
        let resolvedLocale = speechRec.locale.identifier
        emit(["type": "status", "status": "listening", "locale": resolvedLocale])

        self.recognitionTask = speechRec.recognitionTask(with: request) { [weak self] recResult, error in
            DispatchQueue.main.async {
                guard let self = self, self.sessionToken == activeToken else { return }

                if let recResult = recResult {
                    let text = recResult.bestTranscription.formattedString
                    self.emit([
                        "type": "result",
                        "text": text,
                        "isFinal": recResult.isFinal,
                    ])
                    if recResult.isFinal {
                        self.teardownInternal()
                        self.emit(["type": "status", "status": "stopped"])
                    }
                }

                if let error = error {
                    let nsErr = error as NSError
                    let isBenignStop = self.isStopping || nsErr.code == 216 || nsErr.code == 203 || nsErr.code == 1110
                    self.teardownInternal()
                    if isBenignStop {
                        self.emit(["type": "status", "status": "stopped"])
                    } else {
                        self.emit([
                            "type": "error",
                            "code": "RECOGNITION_ERROR",
                            "message": error.localizedDescription,
                        ])
                        self.emit(["type": "status", "status": "stopped"])
                    }
                }
            }
        }

        result(["ok": true, "locale": resolvedLocale, "mode": "stream"])
    }

    private func stopListening() {
        guard isListening else { return }
        isStopping = true
        var stopErr: NSError?
        _ = HQTryCatchObjCException({
            if self.audioEngine.isRunning {
                self.audioEngine.stop()
                self.audioEngine.inputNode.removeTap(onBus: 0)
            }
        }, &stopErr)
        recognitionRequest?.endAudio()

        let activeToken = self.sessionToken
        stopFallbackWorkItem?.cancel()
        let workItem = DispatchWorkItem { [weak self] in
            guard let self = self, self.sessionToken == activeToken, self.isListening else { return }
            self.teardownInternal()
            self.emit(["type": "status", "status": "stopped"])
        }
        stopFallbackWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.85, execute: workItem)
    }

    private func cancelListening() {
        isStopping = true
        sessionToken += 1
        teardownInternal()
        emit(["type": "status", "status": "cancelled"])
    }

    private func teardownInternal() {
        stopFallbackWorkItem?.cancel()
        stopFallbackWorkItem = nil

        var teardownErr: NSError?
        _ = HQTryCatchObjCException({
            if self.audioEngine.isRunning {
                self.audioEngine.stop()
            }
            if self.isListening {
                self.audioEngine.inputNode.removeTap(onBus: 0)
            }
            self.audioEngine.reset()
        }, &teardownErr)
        recognitionRequest?.endAudio()
        recognitionRequest = nil
        recognitionTask?.cancel()
        recognitionTask = nil
        speechRecognizer = nil
        isListening = false
    }

    // MARK: - Native Audio Playback & Speech Synthesis

    private func playAudio(data: Data, result: @escaping FlutterResult) {
        if isListening {
            cancelListening()
        }
        if isSpeaking || speechSynthesizer.isSpeaking || (audioPlayer?.isPlaying == true) {
            stopSpeaking(emitCancelled: false)
        }

        do {
            let player = try AVAudioPlayer(data: data)
            player.delegate = self
            player.prepareToPlay()
            self.audioPlayer = player
            self.ttsToken += 1
            self.isSpeaking = true
            self.emit(["type": "tts", "status": "started"])
            if player.play() {
                result(["ok": true])
            } else {
                self.audioPlayer = nil
                self.isSpeaking = false
                self.emit(["type": "tts", "status": "finished"])
                result(FlutterError(code: "AUDIO_PLAY_FAILED", message: "Không thể phát tệp âm thanh.", details: nil))
            }
        } catch {
            self.audioPlayer = nil
            self.isSpeaking = false
            result(FlutterError(code: "AUDIO_DECODE_FAILED", message: "Lỗi giải mã âm thanh: \(error.localizedDescription)", details: nil))
        }
    }

    private func speak(text: String, localeId: String, rate: Double?, result: @escaping FlutterResult) {
        if text.isEmpty {
            result(["ok": true, "skipped": true])
            return
        }
        if isListening {
            cancelListening()
        }
        if isSpeaking || speechSynthesizer.isSpeaking || (audioPlayer?.isPlaying == true) {
            stopSpeaking(emitCancelled: false)
        }

        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: localeId) ?? AVSpeechSynthesisVoice(language: "vi-VN")
        if let rate = rate, rate > 0 {
            utterance.rate = Float(min(max(rate, 0.2), 0.75))
        } else {
            utterance.rate = AVSpeechUtteranceDefaultSpeechRate
        }
        self.ttsToken += 1
        self.isSpeaking = true
        self.emit(["type": "tts", "status": "started"])
        speechSynthesizer.speak(utterance)
        result(["ok": true])
    }

    private func stopSpeaking(emitCancelled: Bool) {
        let wasSpeaking = isSpeaking || speechSynthesizer.isSpeaking || (audioPlayer?.isPlaying == true)
        ttsToken += 1
        if let player = audioPlayer {
            player.delegate = nil
            player.stop()
            audioPlayer = nil
        }
        if speechSynthesizer.isSpeaking {
            speechSynthesizer.stopSpeaking(at: .immediate)
        }
        isSpeaking = false
        if emitCancelled && wasSpeaking {
            emit(["type": "tts", "status": "cancelled"])
        }
    }

    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self, self.audioPlayer === player else { return }
            self.audioPlayer = nil
            self.isSpeaking = false
            self.emit(["type": "tts", "status": "finished"])
        }
    }

    func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self, self.audioPlayer === player else { return }
            self.audioPlayer = nil
            self.isSpeaking = false
            self.emit(["type": "tts", "status": "finished"])
        }
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.isSpeaking = false
            self.emit(["type": "tts", "status": "finished"])
        }
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.isSpeaking = false
            self.emit(["type": "tts", "status": "cancelled"])
        }
    }

    // MARK: - Helpers

    private func emitAudioLevelIfNeeded(buffer: AVAudioPCMBuffer) {
        let now = CACurrentMediaTime()
        if now - lastLevelEmitAt < 0.06 { return }
        lastLevelEmitAt = now

        guard let channelData = buffer.floatChannelData?[0] else { return }
        let frameLength = Int(buffer.frameLength)
        if frameLength <= 0 { return }

        var sum: Float = 0
        for i in 0..<frameLength {
            let sample = channelData[i]
            sum += sample * sample
        }
        let rms = sqrt(sum / Float(frameLength))
        let level = min(max(Double(rms) * 6.0, 0.0), 1.0)
        DispatchQueue.main.async { [weak self] in
            guard let self = self, self.isListening else { return }
            self.emit(["type": "level", "level": level])
        }
    }

    private func emit(_ payload: [String: Any]) {
        DispatchQueue.main.async { [weak self] in
            self?.eventSink?(payload)
        }
    }
}
