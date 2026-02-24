#if os(iOS)
import UIKit
import MetalKit

final class MetalCanvasContainerView: UIView {
    let mtkView: MTKView
    let pencilInputView: PencilInputView

    init(device: MTLDevice) {
        self.mtkView = MTKView(frame: .zero, device: device)
        self.pencilInputView = PencilInputView(frame: .zero)
        super.init(frame: .zero)
        configureHierarchy()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func configureHierarchy() {
        backgroundColor = .black

        mtkView.translatesAutoresizingMaskIntoConstraints = false
        pencilInputView.translatesAutoresizingMaskIntoConstraints = false

        addSubview(mtkView)
        addSubview(pencilInputView)

        NSLayoutConstraint.activate([
            mtkView.topAnchor.constraint(equalTo: topAnchor),
            mtkView.leadingAnchor.constraint(equalTo: leadingAnchor),
            mtkView.trailingAnchor.constraint(equalTo: trailingAnchor),
            mtkView.bottomAnchor.constraint(equalTo: bottomAnchor),

            pencilInputView.topAnchor.constraint(equalTo: topAnchor),
            pencilInputView.leadingAnchor.constraint(equalTo: leadingAnchor),
            pencilInputView.trailingAnchor.constraint(equalTo: trailingAnchor),
            pencilInputView.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }
}
#endif
