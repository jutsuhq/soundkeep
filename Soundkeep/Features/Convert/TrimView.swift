import Foundation
import SoundCore
import SwiftUI

struct TrimView: View {
    let job: Job
    @Environment(ConversionQueue.self) private var queue
    @Environment(\.dismiss) private var dismiss

    @State private var peaks: [Float] = []
    @State private var start: TimeInterval = 0
    @State private var length: TimeInterval = 0
    @State private var fadeIn = false
    @State private var fadeOut = false
    @State private var configured = false
    @State private var dragTarget: DragTarget?
    @State private var dragOriginStart: TimeInterval = 0
    @State private var dragOriginLength: TimeInterval = 0

    private enum DragTarget {
        case start, end, window
    }

    private var duration: TimeInterval {
        max(0, job.info?.duration ?? 0)
    }

    private var minLength: TimeInterval {
        min(1, duration)
    }

    private var maxRingtoneLength: TimeInterval? {
        queue.format.maxDuration
    }

    private var isRingtone: Bool {
        maxRingtoneLength != nil
    }

    var body: some View {
        ScrollView {
            VStack(spacing: Space.xl) {
                waveform
                if isRingtone {
                    Text("Ringtone mode. Drag the window — length stays at the 30 s iOS limit.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                values
                nudgeButtons
                fades
            }
            .padding(.horizontal, Space.margin)
            .padding(.vertical, Space.l)
        }
        .background {
            Glow(level: 0.25, palette: Theme.palette(queue.format))
                .ignoresSafeArea()
        }
        .navigationTitle("Trim")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden()
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel", role: .cancel) { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") { save() }
            }
        }
        .task(id: job.source) {
            guard let source = job.source else { return }
            configureIfNeeded()
            peaks = []
            if let loaded = try? await Converter.peaks(source, count: 120), !Task.isCancelled {
                peaks = loaded
            }
        }
    }

    private var waveform: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let bars = peaks
            let selectionStart = start
            let selectionEnd = start + length
            let total = duration
            ZStack(alignment: .leading) {
                Canvas { context, size in
                    guard !bars.isEmpty else { return }
                    let gap: CGFloat = 1
                    let barWidth = max(1, (size.width - gap * CGFloat(bars.count - 1)) / CGFloat(bars.count))
                    for (index, peak) in bars.enumerated() {
                        let x = CGFloat(index) * (barWidth + gap)
                        let height = max(2, CGFloat(min(max(peak, 0), 1)) * size.height)
                        let rect = CGRect(x: x, y: (size.height - height) / 2, width: barWidth, height: height)
                        let time = total > 0 ? total * (Double(index) + 0.5) / Double(bars.count) : 0
                        let selected = total > 0 && time >= selectionStart && time <= selectionEnd
                        context.fill(
                            Path(roundedRect: rect, cornerRadius: barWidth / 2),
                            with: .color(selected ? Color.primary : Color.secondary.opacity(0.35))
                        )
                    }
                }
                .frame(width: width, height: 120)

                if bars.isEmpty {
                    ProgressView()
                        .frame(width: width, height: 120)
                } else if total > 0 {
                    selectionWindow(width: width)
                }
            }
            .frame(width: width, height: 120, alignment: .leading)
        }
        .frame(height: 120)
    }

    private func selectionWindow(width: CGFloat) -> some View {
        let factor = width / CGFloat(max(duration, 0.001))
        let windowWidth = min(width, max(44, CGFloat(length) * factor))
        let x = min(max(0, CGFloat(start) * factor), max(0, width - windowWidth))
        return ZStack {
            RoundedRectangle(cornerRadius: Radius.small)
                .fill(Color.primary.opacity(0.08))
            RoundedRectangle(cornerRadius: Radius.small)
                .strokeBorder(Color.primary.opacity(0.65), lineWidth: 1.5)
            if !isRingtone {
                HStack {
                    handle
                        .gesture(dragGesture(.start, width: width))
                    Spacer()
                    handle
                        .gesture(dragGesture(.end, width: width))
                }
                .padding(.horizontal, -11)
            }
        }
        .frame(width: windowWidth, height: 120)
        .contentShape(.rect)
        .gesture(dragGesture(.window, width: width))
        .offset(x: x)
    }

    private var handle: some View {
        Capsule()
            .fill(Color.primary)
            .frame(width: 5, height: 40)
            .frame(width: 22, height: 56)
            .contentShape(.rect)
    }

    private var values: some View {
        HStack(spacing: 0) {
            VStack(spacing: Space.xs) {
                Text("Start")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(preciseClock(start))
                    .font(.body.weight(.semibold))
                    .monospacedDigit()
            }
            .frame(maxWidth: .infinity)

            VStack(spacing: Space.xs) {
                Text("Length")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(preciseClock(length))
                    .font(.body.weight(.semibold))
                    .monospacedDigit()
            }
            .frame(maxWidth: .infinity)

            VStack(spacing: Space.xs) {
                Text("End")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(preciseClock(start + length))
                    .font(.body.weight(.semibold))
                    .monospacedDigit()
            }
            .frame(maxWidth: .infinity)
        }
    }

    private var nudgeButtons: some View {
        HStack(spacing: Space.m) {
            Spacer()
            Button("−0.1 s") { nudgeStart(-0.1) }
                .buttonStyle(.chip)
            Button("+0.1 s") { nudgeStart(0.1) }
                .buttonStyle(.chip)
            Spacer()
        }
    }

    private var fades: some View {
        VStack(spacing: 0) {
            Toggle("Fade in", isOn: $fadeIn)
                .padding(.vertical, Space.s)
            Divider()
            Toggle("Fade out", isOn: $fadeOut)
                .padding(.vertical, Space.s)
        }
        .card(vertical: Space.xs)
    }

    private func preciseClock(_ seconds: TimeInterval) -> String {
        let tenths = Int((max(0, seconds) * 10).rounded())
        return String(format: "%d:%02d.%d", tenths / 600, tenths % 600 / 10, tenths % 10)
    }

    private func configureIfNeeded() {
        guard !configured else { return }
        configured = true
        fadeIn = job.fadeIn
        fadeOut = job.fadeOut
        let total = duration
        if let maxRingtoneLength {
            let fixed = min(total, maxRingtoneLength)
            if let range = job.range {
                start = min(max(0, range.lowerBound), max(0, total - fixed))
            } else {
                start = 0
            }
            length = fixed
        } else if let range = job.range {
            let lower = min(max(0, range.lowerBound), max(0, total - minLength))
            let upper = min(max(lower + minLength, range.upperBound), total)
            start = lower
            length = max(minLength, upper - lower)
        } else {
            start = 0
            length = total
        }
    }

    private func nudgeStart(_ delta: TimeInterval) {
        guard duration > 0 else { return }
        if isRingtone {
            moveWindow(to: start + delta)
        } else {
            let end = start + length
            let newStart = min(max(0, start + delta), max(0, end - minLength))
            start = newStart
            length = max(minLength, end - newStart)
        }
    }

    private func moveWindow(to proposedStart: TimeInterval) {
        guard duration > 0 else { return }
        if let maxRingtoneLength {
            let fixed = min(duration, maxRingtoneLength)
            start = min(max(0, proposedStart), max(0, duration - fixed))
            length = fixed
        } else {
            let maxStart = max(0, duration - length)
            start = min(max(0, proposedStart), maxStart)
        }
    }

    private func resizeStart(to proposedStart: TimeInterval, end: TimeInterval) {
        let lower = min(max(0, proposedStart), max(0, end - minLength))
        start = lower
        length = max(minLength, end - lower)
    }

    private func resizeEnd(to proposedEnd: TimeInterval, start originStart: TimeInterval) {
        let upper = min(max(originStart + minLength, proposedEnd), duration)
        start = originStart
        length = max(minLength, upper - originStart)
    }

    private func dragGesture(_ target: DragTarget, width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                guard duration > 0, width > 0 else { return }
                if dragTarget == nil {
                    dragTarget = target
                    dragOriginStart = start
                    dragOriginLength = length
                }
                let delta = TimeInterval(value.translation.width / width) * duration
                switch target {
                case .window:
                    moveWindow(to: dragOriginStart + delta)
                case .start:
                    resizeStart(to: dragOriginStart + delta, end: dragOriginStart + dragOriginLength)
                case .end:
                    resizeEnd(to: dragOriginStart + dragOriginLength + delta, start: dragOriginStart)
                }
            }
            .onEnded { _ in
                dragTarget = nil
            }
    }

    private func save() {
        job.fadeIn = fadeIn
        job.fadeOut = fadeOut
        if duration > 0 {
            let end = min(duration, start + length)
            if start <= 0.0001 && end >= duration - 0.0001 {
                job.range = nil
            } else {
                job.range = start..<end
            }
        }
        dismiss()
    }
}
