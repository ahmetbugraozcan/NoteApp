#if os(iOS)
import UIKit

final class PencilInputView: UIView {
    weak var sink: PencilSampleSink?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        backgroundColor = .clear
        isMultipleTouchEnabled = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        forward(touches: touches, event: event, phase: .began)
        super.touchesBegan(touches, with: event)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        forward(touches: touches, event: event, phase: .moved)
        super.touchesMoved(touches, with: event)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        forward(touches: touches, event: event, phase: .ended)
        super.touchesEnded(touches, with: event)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        forward(touches: touches, event: event, phase: .cancelled)
        super.touchesCancelled(touches, with: event)
    }

    private func forward(touches: Set<UITouch>, event: UIEvent?, phase: UITouch.Phase) {
        for touch in touches where touch.type == .pencil {
            let coalesced = event?.coalescedTouches(for: touch) ?? [touch]
            let samples = coalesced.map {
                PencilSample(
                    location: $0.location(in: self),
                    timestamp: $0.timestamp,
                    normalizedForce: normalizeForce($0),
                    azimuthAngle: $0.azimuthAngle(in: self),
                    altitudeAngle: $0.altitudeAngle,
                    phase: phase
                )
            }
            sink?.receivePencilSamples(samples)
        }
    }

    private func normalizeForce(_ touch: UITouch) -> CGFloat {
        let maximum = max(touch.maximumPossibleForce, 1)
        return touch.force / maximum
    }
}
#endif
