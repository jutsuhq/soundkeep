import CLAME
import Foundation

/// CBR MP3 through LAME. The first frame LAME writes is a placeholder; `finish` overwrites it with the info frame.
final class MP3Sink: AudioSink {
    private var gfp: OpaquePointer?
    private var handle: FileHandle?
    private var channels = 2
    private var out: [UInt8] = []
    private var isFinished = false

    init(url: URL, bitrate: Bitrate, sampleRate: Double, channels: Int) throws(ConversionError) {
        let rate = Int32(sampleRate.rounded())
        guard (1...2).contains(channels), rate > 0 else { throw .encoderFailed }

        FileManager.default.createFile(atPath: url.path, contents: nil)
        guard let handle = try? FileHandle(forWritingTo: url), let lame = lame_init() else {
            throw .encoderFailed
        }

        lame_set_num_channels(lame, Int32(channels))
        lame_set_in_samplerate(lame, rate)
        lame_set_out_samplerate(lame, rate)
        lame_set_brate(lame, Int32(bitrate.rawValue))
        lame_set_VBR(lame, vbr_off)
        // LAME's default: half the time of q2, which only refines noise shaping that CBR at 128+ kbps leaves inaudible.
        lame_set_quality(lame, 3)
        lame_set_mode(lame, channels == 2 ? JOINT_STEREO : MONO)
        lame_set_bWriteVbrTag(lame, 1)
        lame_set_write_id3tag_automatic(lame, 0)

        guard lame_init_params(lame) >= 0 else {
            lame_close(lame)
            try? handle.close()
            throw .encoderFailed
        }

        self.gfp = lame
        self.handle = handle
        self.channels = channels
    }

    func write(_ interleaved: [Float]) throws(ConversionError) {
        guard !isFinished, let gfp, let handle else { throw .encoderFailed }
        let frames = interleaved.count / channels
        guard frames > 0 else { return }

        let needed = Int(1.25 * Double(frames)) + 7200
        if out.count < needed {
            out = [UInt8](repeating: 0, count: needed)
        }

        let written = channels == 2
            ? lame_encode_buffer_interleaved_ieee_float(gfp, interleaved, Int32(frames), &out, Int32(out.count))
            : lame_encode_buffer_ieee_float(gfp, interleaved, interleaved, Int32(frames), &out, Int32(out.count))
        guard written >= 0 else { throw .encoderFailed }

        try emit(out, count: Int(written), to: handle)
    }

    func finish() throws(ConversionError) {
        guard !isFinished, let gfp, let handle else { throw .encoderFailed }
        isFinished = true

        if out.count < 7200 {
            out = [UInt8](repeating: 0, count: 7200)
        }
        let flushed = lame_encode_flush(gfp, &out, Int32(out.count))
        guard flushed >= 0 else { throw .encoderFailed }
        if flushed > 0 {
            try emit(out, count: Int(flushed), to: handle)
        }

        var tag = [UInt8](repeating: 0, count: 2880)
        let tagSize = lame_get_lametag_frame(gfp, &tag, tag.count)
        if tagSize > 0, tagSize <= tag.count {
            do {
                try handle.seek(toOffset: 0)
            } catch {
                throw .encoderFailed
            }
            try emit(tag, count: tagSize, to: handle)
        }

        self.handle = nil
        do {
            try handle.close()
        } catch {
            throw .encoderFailed
        }
    }

    deinit {
        if let gfp {
            lame_close(gfp)
        }
        try? handle?.close()
    }

    private func emit(_ bytes: [UInt8], count: Int, to handle: FileHandle) throws(ConversionError) {
        do {
            try bytes.withUnsafeBytes { try handle.write(contentsOf: UnsafeRawBufferPointer(rebasing: $0[..<count])) }
        } catch {
            throw .encoderFailed
        }
    }
}
