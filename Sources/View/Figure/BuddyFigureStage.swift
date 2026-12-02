import AppKit
import SceneKit

/// The scene the figure is filmed in: the orthographic camera the matcaps were rendered for, and the soft
/// shadow on the ground.
@MainActor
final class BuddyFigureStage {
    let scene = SCNScene()
    let camera = SCNNode()
    let figure: BuddyFigure
    let shadow: SCNNode
    private let _distance: Float = 14

    init(figure: BuddyFigure) {
        self.figure = figure
        let frame = figure.frame
        let tilt = frame.tiltDegrees * .pi / 180
        let centreY = (frame.width / 2 - frame.groundFraction * frame.width) / cos(tilt)
        let lens = SCNCamera()
        lens.usesOrthographicProjection = true
        lens.orthographicScale = Double(frame.width / 2)
        lens.zNear = 1
        lens.zFar = 40
        camera.camera = lens
        camera.simdPosition = SIMD3(0, centreY + _distance * sin(tilt), _distance * cos(tilt))
        camera.simdLook(at: SIMD3(0, centreY, 0))

        let plane = SCNPlane(width: 2.3, height: 2.3)
        let material = SCNMaterial()
        material.lightingModel = .constant
        material.diffuse.contents = BuddyFigureStage.shadowImage()
        material.blendMode = .alpha
        material.writesToDepthBuffer = false
        plane.materials = [material]
        shadow = SCNNode(geometry: plane)
        shadow.eulerAngles.x = -.pi / 2
        shadow.position = SCNVector3(0, 0.003, 0)
        shadow.scale = SCNVector3(1.0, 0.78, 1)
        shadow.renderingOrder = -10

        scene.background.contents = NSColor.clear
        scene.rootNode.addChildNode(shadow)
        scene.rootNode.addChildNode(figure.node)
        scene.rootNode.addChildNode(camera)
    }

    /// A soft spot that fades out towards its rim, like the contact shadow in the Blender render.
    private static func shadowImage() -> CGImage? {
        let size = 128
        guard let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let steps = 24
        var colours: [CGColor] = []
        var locations: [CGFloat] = []
        for step in 0...steps {
            let radius = CGFloat(step) / CGFloat(steps)
            locations.append(radius)
            colours.append(CGColor(srgbRed: 0.05, green: 0.04, blue: 0.16, alpha: 0.55 * pow(1 - radius, 1.6)))
        }
        guard let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: colours as CFArray,
                                        locations: locations) else { return nil }
        let centre = CGPoint(x: size / 2, y: size / 2)
        context.drawRadialGradient(gradient, startCenter: centre, startRadius: 0, endCenter: centre,
                                   endRadius: CGFloat(size) / 2, options: [])
        return context.makeImage()
    }
}
