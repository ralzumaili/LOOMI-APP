import AVFoundation
import Foundation
import SwiftData
import Testing
import UIKit
@testable import LOOMI

/// The ten clips that are really in this build, and the player that shows them.
@MainActor @Suite(.serialized) struct ClipTests {
    private func steps() throws -> [ActivityStep] {
        try BundledActivityRepository(context: LoomiStore.inMemory().mainContext).steps(for: "ADL01")
    }
    private func wait(_ limit: Duration = .seconds(8), until done: () -> Bool) async -> Bool {
        let end = ContinuousClock.now + limit
        while !done(), ContinuousClock.now < end { try? await Task.sleep(for: .milliseconds(20)) }
        return done()
    }

    @Test func everyStepHasItsOwnClipAndKeepsItsPicture() throws {
        let steps = try steps()
        #expect(steps.count == 10)
        for step in steps {
            #expect(step.videoAsset == step.imageAsset && step.imageAsset.hasPrefix(String(format: "adl01_%02d_", step.number)), "\(step.stepID)")
            #expect(UIImage(named: step.imageAsset) != nil, "\(step.stepID) keeps the still picture")
        }
        // VoiceOver: the approved words for the picture, and own words where the clip shows LOOMI and not only the hands.
        #expect(steps.filter { $0.videoDescription != nil }.map(\.number) == [2, 3, 9])
        #expect(steps.compactMap(\.videoDescription).allSatisfy { $0.ar.hasPrefix("لومي") && $0.en.hasPrefix("LOOMI") })
        let inTheApp = Set((Bundle.main.urls(forResourcesWithExtension: "mov", subdirectory: nil) ?? []).map { $0.deletingPathExtension().lastPathComponent })
        #expect(inTheApp == Set(steps.compactMap(\.videoAsset)))
    }
    @Test func clipsAreSilentTransparentAndReadableToTheEnd() async throws {
        for step in try steps() {
            let url = try #require(Bundle.main.url(forResource: step.videoAsset, withExtension: "mov"))
            let asset = AVURLAsset(url: url)
            #expect(try await asset.loadTracks(withMediaType: .audio).isEmpty, "a clip never competes with the voice")
            let track = try #require(try await asset.loadTracks(withMediaType: .video).first)
            #expect(try await track.load(.mediaCharacteristics).contains(.containsAlphaChannel))
            let reader = try AVAssetReader(asset: asset)
            let output = AVAssetReaderTrackOutput(track: track, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
            reader.add(output); reader.startReading()
            var frames = 0, corner: UInt8 = 255
            while let sample = output.copyNextSampleBuffer() {
                guard let image = CMSampleBufferGetImageBuffer(sample) else { continue }
                frames += 1
                CVPixelBufferLockBaseAddress(image, .readOnly)
                corner = CVPixelBufferGetBaseAddress(image)!.load(fromByteOffset: 3, as: UInt8.self)
                CVPixelBufferUnlockBaseAddress(image, .readOnly)
            }
            #expect(reader.status == .completed && frames == 136 && corner == 0, "\(step.stepID): \(frames) frames")
        }
    }
    @Test func itMovesHoldsStillAndGoesOnFromTheSamePicture() async throws {
        let clip = StepClipPlayer(name: "adl01_02_open_toothpaste")
        clip.move(true)
        #expect(await wait { clip.state == .ready && clip.player.currentTime().seconds > 0.3 })
        clip.move(false)
        try await Task.sleep(for: .milliseconds(100))
        let held = clip.player.currentTime()
        try await Task.sleep(for: .milliseconds(400))
        #expect(clip.player.currentTime() == held && clip.player.rate == 0)
        clip.restart()
        #expect(clip.player.rate == 0, "a paused step stays still, also after Replay")
        clip.move(true)
        #expect(await wait { clip.player.currentTime() > held })
        clip.close()
    }
    @Test func itBeginsAgainAfterAShortRest() async throws {
        let clip = StepClipPlayer(name: "adl01_07_spit")
        clip.move(true)
        #expect(await wait { clip.rounds == 1 })
        #expect(clip.player.currentTime().seconds > 4, "it rests on the last picture")
        #expect(await wait { clip.player.rate > 0 && clip.player.currentTime().seconds < 2 })
        clip.close()
        #expect(clip.player.currentItem == nil)
    }
    @Test func aMissingOrBrokenClipGivesWayToThePicture() async throws {
        #expect(StepClipPlayer(name: "unknown").state == .failed)
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".bundle")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("no clip".utf8).write(to: folder.appending(path: "broken.mov"))
        let broken = StepClipPlayer(name: "broken", bundle: try #require(Bundle(url: folder)))
        #expect(await wait { broken.state == .failed })
    }
    @Test func theClipNeverTakesTheAudioSession() async throws {
        let session = AVAudioSession.sharedInstance(), before = (session.category, session.mode)
        let clip = StepClipPlayer(name: "adl01_01_collect_supplies")
        clip.move(true)
        #expect(await wait { clip.player.currentTime().seconds > 0.2 })
        #expect(clip.player.isMuted && !clip.player.allowsExternalPlayback)
        #expect(session.category == before.0 && session.mode == before.1)
        clip.close()
    }
}
