#if os(iOS)
import SwiftUI
import MetalKit
import UIKit

struct MetalCanvasRepresentable: MetalCanvasViewWrapping {
    typealias UIViewType = UIView

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> UIView {
        guard let device = MTLCreateSystemDefaultDevice() else {
            return UnsupportedMetalView()
        }

        let container = MetalCanvasContainerView(device: device)
        context.coordinator.attach(mtkView: container.mtkView, inputView: container.pencilInputView)
        return container
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        guard let container = uiView as? MetalCanvasContainerView else {
            return
        }
        context.coordinator.attach(mtkView: container.mtkView, inputView: container.pencilInputView)
    }

    final class Coordinator: NSObject, MetalCanvasCoordinating {
        private var renderer: (any CanvasRendering)?

        func attach(mtkView: MTKView, inputView: PencilInputView) {
            guard let device = mtkView.device else {
                return
            }

            if renderer == nil {
                renderer = Renderer(device: device)
            }

            renderer?.attach(to: mtkView)
            inputView.sink = self
        }

        func receivePencilSamples(_ samples: [PencilSample]) {
            renderer?.receivePencilSamples(samples)
        }
    }
}

private final class UnsupportedMetalView: UIView {
    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .systemBackground

        let label = UILabel()
        label.translatesAutoresizingMaskIntoConstraints = false
        label.numberOfLines = 0
        label.textAlignment = .center
        label.text = "Metal device not available."

        addSubview(label)
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: centerXAnchor),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
            label.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 20),
            label.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -20),
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}
#endif
