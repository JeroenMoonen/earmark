import CoreAudio
import Testing
@testable import EarmarkCore

@Suite struct AppPathTests {
    @Test func helperGroupsUnderOutermostApp() {
        let helper = "/Applications/Brave Browser.app/Contents/Frameworks/Brave Browser Framework.framework/Helpers/Brave Browser Helper.app/Contents/MacOS/Brave Browser Helper"
        #expect(appPath(helper) == "/Applications/Brave Browser.app")
    }
    @Test func mainExecutable() { #expect(appPath("/Applications/Spotify.app/Contents/MacOS/Spotify") == "/Applications/Spotify.app") }
    @Test func plainBinaryStaysAsIs() { #expect(appPath("/usr/bin/afplay") == "/usr/bin/afplay") }
    @Test func empty() { #expect(appPath("") == "") }
}

/// Runs `copy` from an interleaved stereo source into output buffers with the given channel counts.
func render(_ src: [Float]?, outputs: [Int], frames: Int, gain: Float = 1) -> [[Float]] {
    let outs = outputs.map { n in
        let p = UnsafeMutablePointer<Float>.allocate(capacity: frames * n)
        p.initialize(repeating: 9, count: frames * n)  // 9 = garbage that must be overwritten
        return p
    }
    let abl = AudioBufferList.allocate(maximumBuffers: outputs.count)
    defer { free(abl.unsafeMutablePointer); outs.forEach { $0.deallocate() } }
    for (i, n) in outputs.enumerated() {
        abl[i] = AudioBuffer(mNumberChannels: UInt32(n), mDataByteSize: UInt32(frames * n * 4), mData: outs[i])
    }
    var srcStore = src ?? []
    srcStore.withUnsafeMutableBytes { raw in
        let source = src.map { _ in AudioBuffer(mNumberChannels: 2, mDataByteSize: UInt32(raw.count), mData: raw.baseAddress) }
        copy(source, into: abl, gain: gain)
    }
    return outputs.indices.map { Array(UnsafeBufferPointer(start: outs[$0], count: frames * outputs[$0])) }
}

@Suite struct CopyTests {
    let stereo: [Float] = [0.1, 0.9, 0.2, 0.8, 0.3, 0.7]  // 3 frames of L,R

    @Test func stereoToStereo() { #expect(render(stereo, outputs: [2], frames: 3) == [stereo]) }

    @Test func monoOutputAveragesLeftAndRight() {  // AirPods during a call
        let out = render(stereo, outputs: [1], frames: 3)[0]
        #expect(out.map { ($0 * 100).rounded() } == [50, 50, 50])
    }

    @Test func extraChannelsAreSilent() {
        #expect(render(stereo, outputs: [4], frames: 3) == [[0.1, 0.9, 0, 0, 0.2, 0.8, 0, 0, 0.3, 0.7, 0, 0]])
    }

    @Test func nonInterleavedOutput() {
        #expect(render(stereo, outputs: [1, 1], frames: 3) == [[0.1, 0.2, 0.3], [0.9, 0.8, 0.7]])
    }

    @Test func noSourceMeansSilence() { #expect(render(nil, outputs: [2], frames: 3) == [[0, 0, 0, 0, 0, 0]]) }

    @Test func shortSourceZeroFillsTheRest() {
        #expect(render([0.5, 0.5], outputs: [2], frames: 3) == [[0.5, 0.5, 0, 0, 0, 0]])
    }
}

@Suite struct GainTests {
    @Test func halfVolume() {
        let out = render([0.4, 0.8], outputs: [2], frames: 1, gain: 0.5)
        #expect(out == [[0.2, 0.4]])
    }
    @Test func zeroIsSilent() { #expect(render([0.4, 0.8], outputs: [2], frames: 1, gain: 0) == [[0, 0]]) }
}
