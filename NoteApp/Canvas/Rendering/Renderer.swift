#if os(iOS)
import MetalKit
import simd

private let inFlightBufferCount = 3
private let maxQueuedPencilSamples = 4096
private let maxPersistentPencilPoints = 131_072

private struct FrameUniforms {
    var viewportSize: SIMD2<Float>
    var time: Float
    var brushTextureMix: Float
}

private struct PencilGPUPoint {
    var position: SIMD2<Float>
    var normalizedForce: Float
    var azimuthAngle: Float
    var altitudeAngle: Float
    var phase: UInt32
    var padding0: UInt32
    var padding1: UInt32
}

final class Renderer: NSObject, CanvasRendering {
    let device: MTLDevice

    private let commandQueue: MTLCommandQueue
    private var backgroundPipelineState: MTLRenderPipelineState?
    private var pointPipelineState: MTLRenderPipelineState?
    private var pipelinePixelFormat: MTLPixelFormat = .invalid

    private let inFlightSemaphore = DispatchSemaphore(value: inFlightBufferCount)
    private var currentFrameIndex = 0

    private let frameUniformBuffers: [MTLBuffer]
    private let pencilPointBuffer: MTLBuffer

    private var queuedSamples: [PencilSample] = []
    private var persistentPoints: [PencilGPUPoint] = []
    private var isPointBufferDirty = false
    private let sampleLock = NSLock()

    private var canvasSizeInPoints: CGSize = .zero

    init(device: MTLDevice) {
        self.device = device

        guard let commandQueue = device.makeCommandQueue() else {
            fatalError("Failed to create MTLCommandQueue")
        }
        self.commandQueue = commandQueue

        var buffers: [MTLBuffer] = []
        for _ in 0..<inFlightBufferCount {
            guard let buffer = device.makeBuffer(
                length: MemoryLayout<FrameUniforms>.stride,
                options: [.storageModeShared]
            ) else {
                fatalError("Failed to allocate frame uniform buffer")
            }
            buffers.append(buffer)
        }
        self.frameUniformBuffers = buffers

        guard let pencilBuffer = device.makeBuffer(
            length: MemoryLayout<PencilGPUPoint>.stride * maxPersistentPencilPoints,
            options: [.storageModeShared]
        ) else {
            fatalError("Failed to allocate pencil point buffer")
        }
        self.pencilPointBuffer = pencilBuffer

        super.init()
    }

    func attach(to mtkView: MTKView) {
        mtkView.device = device
        mtkView.colorPixelFormat = .bgra8Unorm
        mtkView.clearColor = MTLClearColor(red: 0.15, green: 0.18, blue: 0.22, alpha: 1.0)

        // Keep framebuffer readable for future texture compositing and compute passes.
        mtkView.framebufferOnly = false
        mtkView.preferredFramesPerSecond = 120
        mtkView.enableSetNeedsDisplay = false
        mtkView.isPaused = false

        if backgroundPipelineState == nil || pointPipelineState == nil || pipelinePixelFormat != mtkView.colorPixelFormat {
            buildPipeline(pixelFormat: mtkView.colorPixelFormat)
        }

        updateViewportSize(mtkView.bounds.size)
        mtkView.delegate = self
    }

    func updateViewportSize(_ size: CGSize) {
        canvasSizeInPoints = size
    }

    func receivePencilSamples(_ samples: [PencilSample]) {
        guard !samples.isEmpty else {
            return
        }

        sampleLock.lock()
        queuedSamples.append(contentsOf: samples)
        if queuedSamples.count > maxQueuedPencilSamples {
            let overflow = queuedSamples.count - maxQueuedPencilSamples
            queuedSamples.removeFirst(overflow)
        }
        sampleLock.unlock()
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        updateViewportSize(view.bounds.size)
    }

    func draw(in view: MTKView) {
        guard let renderPassDescriptor = view.currentRenderPassDescriptor,
              let drawable = view.currentDrawable,
              let backgroundPipelineState else {
            return
        }

        inFlightSemaphore.wait()
        guard let commandBuffer = commandQueue.makeCommandBuffer() else {
            inFlightSemaphore.signal()
            return
        }

        commandBuffer.addCompletedHandler { [weak self] _ in
            self?.inFlightSemaphore.signal()
        }

        currentFrameIndex = (currentFrameIndex + 1) % inFlightBufferCount
        let frameBuffer = frameUniformBuffers[currentFrameIndex]
        updateViewportSize(view.bounds.size)
        writeFrameUniforms(into: frameBuffer)
        let pointCount = stagePencilPoints(into: pencilPointBuffer)

        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: renderPassDescriptor) else {
            commandBuffer.commit()
            return
        }

        encoder.setRenderPipelineState(backgroundPipelineState)
        encoder.setVertexBuffer(frameBuffer, offset: 0, index: 0)
        encoder.setFragmentBuffer(frameBuffer, offset: 0, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)

        if pointCount > 0, let pointPipelineState {
            encoder.setRenderPipelineState(pointPipelineState)
            encoder.setVertexBuffer(frameBuffer, offset: 0, index: 0)
            encoder.setVertexBuffer(pencilPointBuffer, offset: 0, index: 1)
            encoder.drawPrimitives(type: .point, vertexStart: 0, vertexCount: pointCount)
        }
        encoder.endEncoding()

        commandBuffer.present(drawable)
        commandBuffer.commit()
    }

    private func writeFrameUniforms(into buffer: MTLBuffer) {
        var uniforms = FrameUniforms(
            viewportSize: SIMD2<Float>(Float(canvasSizeInPoints.width), Float(canvasSizeInPoints.height)),
            time: 0,
            brushTextureMix: 0
        )

        withUnsafeBytes(of: &uniforms) { rawBuffer in
            guard let source = rawBuffer.baseAddress else {
                return
            }
            buffer.contents().copyMemory(from: source, byteCount: rawBuffer.count)
        }
    }

    private func stagePencilPoints(into buffer: MTLBuffer) -> Int {
        let frameSamples: [PencilSample]
        sampleLock.lock()
        frameSamples = queuedSamples
        queuedSamples.removeAll(keepingCapacity: true)
        defer { sampleLock.unlock() }

        if !frameSamples.isEmpty {
            let maxWidth = max(canvasSizeInPoints.width, 1)
            let maxHeight = max(canvasSizeInPoints.height, 1)
            let cappedCount = min(frameSamples.count, maxQueuedPencilSamples)

            for index in 0..<cappedCount {
                let sample = frameSamples[index]
                let normalizedX = Float((sample.location.x / maxWidth) * 2 - 1)
                let normalizedY = Float((1 - (sample.location.y / maxHeight)) * 2 - 1)

                persistentPoints.append(
                    PencilGPUPoint(
                        position: SIMD2<Float>(normalizedX, normalizedY),
                        normalizedForce: Float(sample.normalizedForce),
                        azimuthAngle: Float(sample.azimuthAngle),
                        altitudeAngle: Float(sample.altitudeAngle),
                        phase: UInt32(sample.phase.rawValue),
                        padding0: 0,
                        padding1: 0
                    )
                )
            }

            if persistentPoints.count > maxPersistentPencilPoints {
                let overflow = persistentPoints.count - maxPersistentPencilPoints
                persistentPoints.removeFirst(overflow)
            }
            isPointBufferDirty = true
        }

        guard !persistentPoints.isEmpty else {
            return 0
        }

        if isPointBufferDirty {
            persistentPoints.withUnsafeBytes { rawBuffer in
                guard let source = rawBuffer.baseAddress else {
                    return
                }
                buffer.contents().copyMemory(from: source, byteCount: rawBuffer.count)
            }
            isPointBufferDirty = false
        }

        return persistentPoints.count
    }

    private func buildPipeline(pixelFormat: MTLPixelFormat) {
        guard let library = device.makeDefaultLibrary(),
              let vertexFunction = library.makeFunction(name: "canvasVertexMain"),
              let fragmentFunction = library.makeFunction(name: "canvasFragmentMain"),
              let pointVertexFunction = library.makeFunction(name: "pencilPointVertexMain"),
              let pointFragmentFunction = library.makeFunction(name: "pencilPointFragmentMain") else {
            assertionFailure("Missing default library or shader functions")
            return
        }

        do {
            let backgroundDescriptor = MTLRenderPipelineDescriptor()
            backgroundDescriptor.label = "Canvas.BackgroundPipeline"
            backgroundDescriptor.vertexFunction = vertexFunction
            backgroundDescriptor.fragmentFunction = fragmentFunction
            backgroundDescriptor.colorAttachments[0].pixelFormat = pixelFormat
            backgroundPipelineState = try device.makeRenderPipelineState(descriptor: backgroundDescriptor)

            let pointDescriptor = MTLRenderPipelineDescriptor()
            pointDescriptor.label = "Canvas.PencilPointPipeline"
            pointDescriptor.vertexFunction = pointVertexFunction
            pointDescriptor.fragmentFunction = pointFragmentFunction
            pointDescriptor.colorAttachments[0].pixelFormat = pixelFormat
            pointDescriptor.colorAttachments[0].isBlendingEnabled = true
            pointDescriptor.colorAttachments[0].rgbBlendOperation = .add
            pointDescriptor.colorAttachments[0].alphaBlendOperation = .add
            pointDescriptor.colorAttachments[0].sourceRGBBlendFactor = .sourceAlpha
            pointDescriptor.colorAttachments[0].sourceAlphaBlendFactor = .sourceAlpha
            pointDescriptor.colorAttachments[0].destinationRGBBlendFactor = .oneMinusSourceAlpha
            pointDescriptor.colorAttachments[0].destinationAlphaBlendFactor = .oneMinusSourceAlpha
            pointPipelineState = try device.makeRenderPipelineState(descriptor: pointDescriptor)

            pipelinePixelFormat = pixelFormat
        } catch {
            assertionFailure("Pipeline state creation failed: \(error)")
        }
    }
}
#endif
