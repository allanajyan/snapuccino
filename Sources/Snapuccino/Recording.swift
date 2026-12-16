import AppKit
import ScreenCaptureKit
import AVFoundation

final class ScreenRecorder: NSObject, SCRecordingOutputDelegate, SCStreamDelegate {
    private var stream: SCStream?
    private var output: SCRecordingOutput?
    private var completion: ((String)->Void)?
    private var destination: URL?
    @MainActor func start(target:CaptureTarget, url:URL, mic:Bool, audio:Bool, completion:@escaping (String)->Void) async throws {
        guard CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess() else {
            throw NSError(domain:"Snapuccino",code:2,userInfo:[NSLocalizedDescriptionKey:"Allow Screen & System Audio Recording in System Settings and relaunch."])
        }
        if mic {
            let allowed = await AVCaptureDevice.requestAccess(for:.audio)
            guard allowed else { throw NSError(domain:"Snapuccino",code:3,userInfo:[NSLocalizedDescriptionKey:"Microphone permission denied."]) }
        }
        let (filter, config) = target.configuration(recording: true)
        config.minimumFrameInterval = CMTime(value:1,timescale:30)
        config.showsCursor = true; config.capturesAudio = audio; config.captureMicrophone = mic
        config.excludesCurrentProcessAudio = true
        let stream = SCStream(filter:filter,configuration:config,delegate:self)
        let file = SCRecordingOutputConfiguration()
        file.outputURL = url; file.outputFileType = .mp4; file.videoCodecType = .h264
        let output = SCRecordingOutput(configuration:file,delegate:self)
        self.stream = stream; self.output = output; self.destination = url; self.completion = completion
        do { try stream.addRecordingOutput(output); try await stream.startCapture() }
        catch { self.stream = nil; self.output = nil; self.completion = nil; try? FileManager.default.removeItem(at:url); throw error }
    }
    @MainActor func stop() async throws { if let stream { try await stream.stopCapture() } }
    func recordingOutputDidStartRecording(_ recordingOutput: SCRecordingOutput) {}
    func recordingOutputDidFinishRecording(_ recordingOutput: SCRecordingOutput) {
        finish(nil)
    }
    func recordingOutput(_ recordingOutput: SCRecordingOutput, didFailWithError error: Error) { finish(error) }
    func stream(_ stream: SCStream, didStopWithError error: Error) { finish(error) }
    private func finish(_ error: Error?) {
        DispatchQueue.main.async { [weak self] in
            guard let self, let completion = self.completion else { return }
            self.completion = nil; self.stream = nil; self.output = nil
            if let error { completion("Recording ended: " + error.localizedDescription) }
            else { completion("Saved " + (self.destination?.lastPathComponent ?? "recording")) }
        }
    }
}
