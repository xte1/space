import Vision
import ARKit
import Speech
import AVFoundation

/// تتبع اليد: مؤشر + قرصة (إبهام مع سبابة)
final class HandTracker {
    private let queue = DispatchQueue(label: "hand")
    private var busy = false
    private var pinching = false
    /// النقطة بإحداثيات Vision (0...1، الأصل أسفل اليسار)
    var onUpdate: ((CGPoint?, Bool) -> Void)?

    func process(_ buffer: CVPixelBuffer) {
        guard !busy else { return }
        busy = true
        queue.async { [weak self] in
            guard let self else { return }
            let request = VNDetectHumanHandPoseRequest()
            request.maximumHandCount = 1
            try? VNImageRequestHandler(cvPixelBuffer: buffer, orientation: .up).perform([request])
            var point: CGPoint?
            if let hand = request.results?.first,
               let index = try? hand.recognizedPoint(.indexTip),
               let thumb = try? hand.recognizedPoint(.thumbTip),
               let knuckle = try? hand.recognizedPoint(.indexMCP),
               let wrist = try? hand.recognizedPoint(.wrist),
               index.confidence > 0.4, thumb.confidence > 0.4 {
                // المسافة نسبةً لحجم اليد
                let palm = max(0.02, hypot(knuckle.location.x - wrist.location.x,
                                           knuckle.location.y - wrist.location.y))
                let gap = hypot(index.location.x - thumb.location.x, index.location.y - thumb.location.y) / palm
                self.pinching = self.pinching ? gap < 0.55 : gap < 0.35
                // مفصل السبابة أثبت من طرفها أثناء القرص
                point = knuckle.confidence > 0.4 ? knuckle.location : index.location
            } else {
                self.pinching = false
            }
            let pinch = self.pinching
            DispatchQueue.main.async {
                self.onUpdate?(point, pinch)
                self.busy = false
            }
        }
    }
}

/// الإدخال الصوتي بالعربية
final class VoiceInput {
    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "ar-SA"))
    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var active = false

    func listen(seconds: Double = 5, done: @escaping (String) -> Void) {
        guard !active else { return }
        active = true
        SFSpeechRecognizer.requestAuthorization { [weak self] status in
            AVAudioSession.sharedInstance().requestRecordPermission { granted in
                DispatchQueue.main.async {
                    guard status == .authorized, granted else { self?.active = false; return }
                    self?.start(seconds, done)
                }
            }
        }
    }

    private func start(_ seconds: Double, _ done: @escaping (String) -> Void) {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetooth])
        try? session.setActive(true)
        let req = SFSpeechAudioBufferRecognitionRequest()
        request = req
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, let recognizer, recognizer.isAvailable else { active = false; return }
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in req.append(buffer) }
        engine.prepare()
        do { try engine.start() } catch { input.removeTap(onBus: 0); active = false; return }

        var text = ""
        var finished = false
        let finish = { [weak self] in
            guard !finished else { return }
            finished = true
            self?.task?.cancel()
            self?.active = false
            try? session.setCategory(.playback)
            if !text.isEmpty { done(text) }
        }
        task = recognizer.recognitionTask(with: req) { result, error in
            DispatchQueue.main.async {
                if let result { text = result.bestTranscription.formattedString }
                if error != nil || result?.isFinal == true { finish() }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in
            self?.engine.stop()
            input.removeTap(onBus: 0)
            req.endAudio()
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { finish() }
        }
    }
}
