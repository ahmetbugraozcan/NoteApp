import Foundation
import SwiftUI

protocol CanvasScreen: View {}

#if os(iOS)
import UIKit
import MetalKit

protocol MetalCanvasViewWrapping: UIViewRepresentable where UIViewType == UIView, Coordinator: MetalCanvasCoordinating {}

protocol MetalCanvasCoordinating: AnyObject, PencilSampleSink {
    func attach(mtkView: MTKView, inputView: PencilInputView)
}

protocol PencilSampleSink: AnyObject {
    func receivePencilSamples(_ samples: [PencilSample])
}

protocol CanvasRendering: AnyObject, MTKViewDelegate, PencilSampleSink {
    var device: MTLDevice { get }

    func attach(to mtkView: MTKView)
    func updateViewportSize(_ size: CGSize)
}

struct PencilSample {
    let location: CGPoint
    let timestamp: TimeInterval
    let normalizedForce: CGFloat
    let azimuthAngle: CGFloat
    let altitudeAngle: CGFloat
    let phase: UITouch.Phase
}
#endif
