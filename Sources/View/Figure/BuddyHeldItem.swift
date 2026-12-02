import AppKit
import SceneKit
import simd

/// The files the buddy holds, as one picture in the scene: their icons, or previews of their contents.
/// The rig moves it between the hands and the ground; the stage view gives it the picture and hit-tests it.
@MainActor
final class BuddyHeldItem {
    /// Height of the picture in body units (the character is about 2.3 tall).
    let size: Float = 0.92

    private let _node = SCNNode()
    private let _material = SCNMaterial()

    init(parent: SCNNode) {
        _material.lightingModel = .constant
        _material.isDoubleSided = true
        _material.blendMode = .alpha
        _material.writesToDepthBuffer = false
        _material.diffuse.minificationFilter = .linear
        _material.diffuse.magnificationFilter = .linear
        _material.diffuse.mipFilter = .linear
        _material.diffuse.contents = NSColor.clear
        let plane = SCNPlane(width: CGFloat(size), height: CGFloat(size))
        plane.materials = [_material]
        _node.geometry = plane
        // Drawn after the body and tested against it: the little hands stay in front of the picture.
        _node.renderingOrder = 10
        _node.isHidden = true
        parent.addChildNode(_node)
    }

    /// Where the middle of the picture is in the scene, and how tall it shows in body units; nil while hidden.
    var placement: (centre: SIMD3<Float>, size: Float)? {
        _node.isHidden ? nil : (_node.simdWorldPosition, size * _node.simdScale.x)
    }

    func setPicture(_ image: CGImage) {
        _material.diffuse.contents = image
    }

    /// Position and turn in the space of the node it hangs on. Scale 0 hides it.
    func place(at position: SIMD3<Float>, orientation: simd_quatf, scale: Float) {
        _node.isHidden = scale <= 0.002
        guard !_node.isHidden else { return }
        _node.simdPosition = position
        _node.simdOrientation = orientation
        _node.simdScale = SIMD3(repeating: scale)
    }
}
