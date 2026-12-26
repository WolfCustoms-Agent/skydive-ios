import AVFoundation
import CoreML
import Foundation
import PhoneProbeCore
@preconcurrency import Speech
import Vision

extension MessageComposer {
    // Vision returns bottom-left boxes. Preserve the captured frame's coordinate
    // system and do not retain recognized text after picking the target.
    static func read(_ image: CGImage) async throws -> [Label] {
        try await Task.detached(priority:.userInitiated) { () -> [Label] in
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.minimumTextHeight = 0.006
            request.usesLanguageCorrection = false
            request.recognitionLanguages = ["en-US"]
            request.customWords = ["iMessage","Text Message","RCS","SMS","Aa"]
            // Messages is in front while this runs. Avoid GPU work in the
            // background, as in CalculatorOCR.
            for (stage, devices) in try request.supportedComputeStageDevices {
                if let cpu = devices.first(where: { if case .cpu = $0 { true } else { false } }) {
                    request.setComputeDevice(cpu, for:stage)
                }
            }
            try VNImageRequestHandler(cgImage:image).perform([request])
            return (request.results ?? []).compactMap { item -> Label? in
                guard let candidate = item.topCandidates(1).first else { return nil }
                let b = item.boundingBox
                return Label(text:candidate.string,confidence:candidate.confidence,
                             box:CGRect(x:b.minX,y:1-b.maxY,width:b.width,height:b.height))
            }
        }.value
    }

    static func caret(in image: CGImage, near box: CGRect) -> Bool {
        let h = min(0.064,max(0.04,box.height * 2.5))
        let area = CGRect(x:box.minX-0.035,y:box.midY-h/2,width:0.07,height:h)
            .applying(CGAffineTransform(scaleX:CGFloat(image.width),y:CGFloat(image.height))).integral
        guard let crop = image.cropping(to:area) else { return false }
        let width = crop.width, height = crop.height
        var bytes = [UInt8](repeating:0,count:width*height*4)
        let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data:buffer.baseAddress,width:width,height:height,
                bitsPerComponent:8,bytesPerRow:width*4,space:CGColorSpaceCreateDeviceRGB(),
                bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue)
            else { return false }
            context.draw(crop,in:CGRect(x:0,y:0,width:width,height:height))
            return true
        }
        return drawn && hasCaret(rgba:bytes,width:width,height:height)
    }
}

// The local recognizer only checks a second utterance. It cannot originate
// taps. An independent, ordinary live click still has to pass the same checks.
@MainActor final class VoicemailCheck {
    static let preference = "voicemail.voiceApproval"
    static func askPermission() async -> Bool {
        await withCheckedContinuation { reply in
            SFSpeechRecognizer.requestAuthorization { @Sendable status in
                reply.resume(returning:status == .authorized)
            }
        }
    }
    static var available: Bool {
        SFSpeechRecognizer.authorizationStatus() == .authorized &&
            SFSpeechRecognizer(locale:Locale(identifier:"en-US"))?.supportsOnDeviceRecognition == true
    }
    static var enabled: Bool {
        UserDefaults.standard.bool(forKey:preference) && available
    }

    private var source: SkydiveAudio?
    private var engine: SFSpeechRecognizer?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var recognition: SFSpeechRecognitionTask?
    private var reader: Task<Void,Never>?
    private var expiry: Task<Void,Never>?
    private var id = UUID()
    private var answer: Bool?
    private(set) var pending: VoicemailRequest?
    private var reference: ScreenMatch.Signature?
    private let format = AVAudioFormat(commonFormat:.pcmFormatInt16,sampleRate:48000,channels:1,interleaved:false)

    func invalidate() {
        // An expired or interrupted question must not convert a late reply
        // into an ordinary unguarded tap.
        let current = pending
        cancel()
        pending = current
    }

    func cancel() {
        id = UUID()
        reader?.cancel(); reader = nil
        expiry?.cancel(); expiry = nil
        source?.endVoiceCheck(); source = nil
        recognition?.cancel(); recognition = nil
        request = nil; engine = nil
        reference = nil; pending = nil; answer = nil
    }

    func begin(_ target: VoicemailRequest, audio: SkydiveAudio, screen: CGImage) -> Bool {
        cancel()
        guard Self.enabled, let engine = SFSpeechRecognizer(locale:Locale(identifier:"en-US")),
              engine.supportsOnDeviceRecognition, engine.isAvailable, format != nil,
              let image = ScreenMatch.signature(screen), ScreenMatch.compare(image,image).matches,
              audio.beginVoiceCheck() else { return false }
        source = audio
        pending = target
        reference = image
        self.engine = engine
        let input = SFSpeechAudioBufferRecognitionRequest()
        input.requiresOnDeviceRecognition = true
        input.shouldReportPartialResults = false
        input.taskHint = .confirmation
        request = input
        let token = id
        let handle: @Sendable (SFSpeechRecognitionResult?, Error?) -> Void = { [weak self] result,error in
            guard error != nil || result?.isFinal == true else { return }
            let ok = error == nil && VoicemailRequest.affirmative(result?.bestTranscription.formattedString ?? "")
            Task { @MainActor [weak self] in
                guard let self, self.id == token, self.answer == nil else { return }
                self.answer = ok
            }
        }
        recognition = engine.recognitionTask(with:input,resultHandler:handle)
        reader = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for:.milliseconds(60)) } catch { return }
                guard let self, self.id == token, self.answer == nil else { return }
                guard self.feed() else { self.answer = false; self.source?.endVoiceCheck(); return }
            }
        }
        expiry = Task { [weak self] in
            do { try await Task.sleep(for:.seconds(VoicemailRequest.duration)) } catch { return }
            guard let self, self.id == token else { return }
            self.invalidate()
        }
        return true
    }

    private func feed() -> Bool {
        guard let source, let request, let format,
              let buffer = AVAudioPCMBuffer(pcmFormat:format,frameCapacity:48000),
              let data = buffer.int16ChannelData else { return false }
        let n = source.readVoiceSamples(data[0],capacity:48000)
        guard n >= 0 else { return false }
        if n > 0 {
            buffer.frameLength = AVAudioFrameCount(n)
            request.append(buffer)
        }
        return true
    }

    func finishVoice() async -> Bool {
        let token = id
        guard pending != nil, let request, answer != false, Self.enabled else { return false }
        reader?.cancel()
        if answer == nil {
            guard feed() else { return false }
            source?.endVoiceCheck()
            request.endAudio()
            for _ in 0..<50 {
                if id != token || answer != nil { break }
                do { try await Task.sleep(for:.milliseconds(40)) } catch { return false }
            }
        }
        return id == token && answer == true && !Task.isCancelled
    }

    func matches(_ screen: CGImage) -> Bool {
        guard let reference, let image = ScreenMatch.signature(screen) else { return false }
        return ScreenMatch.compare(reference,image).matches
    }
}
