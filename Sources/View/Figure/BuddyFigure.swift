import AppKit
import SceneKit
import simd

/// The character built from the exported assets: a skeleton of nodes, the skinned body, and every part hung on
/// its bone or anchor. It faces +z and stands on the origin of `node`.
@MainActor
final class BuddyFigure {
    let node = SCNNode()
    /// Moves the body without turning it.
    let carrier = SCNNode()
    let ground = SCNNode()
    let pelvis = SCNNode()
    private(set) var bones: [String: SCNNode] = [:]
    private(set) var anchors: [String: SCNNode] = [:]
    /// Intermediate nodes that groups of parts hang on ("eyeOpenLeft", "mouth.smile"...).
    private(set) var groups: [String: SCNNode] = [:]
    private(set) var pivots: [String: SIMD3<Float>] = [:]
    /// The parts of each outfit (`BuddySkin`), shown only while the buddy wears it.
    private(set) var outfits: [String: [SCNNode]] = [:]
    let frame: BuddyAssetManifest.Frame

    private let _assets: BuddyAssets
    private let _materials: BuddyMatcapMaterials

    init(assets: BuddyAssets, materials: BuddyMatcapMaterials) {
        _assets = assets
        _materials = materials
        frame = assets.manifest.frame
        node.addChildNode(carrier)
        carrier.addChildNode(ground)
        ground.addChildNode(pelvis)
        buildSkeleton()
        buildAnchors()
        buildParts()
    }

    /// A loose prop part (e.g. "sparkle"), as a new node that can be placed anywhere in the scene.
    func makeProp(_ name: String, tint: NSColor? = nil) -> SCNNode {
        let holder = SCNNode()
        for part in _assets.manifest.parts where part.anchor == name {
            holder.addChildNode(SCNNode(geometry: geometry(for: part, tint: tint)))
        }
        return holder
    }

    // MARK: - Construction

    private func buildSkeleton() {
        for bone in _assets.manifest.bones {
            let pivot = SIMD3<Float>(bone.pivot[0], bone.pivot[1], bone.pivot[2])
            pivots[bone.name] = pivot
            let boneNode = SCNNode()
            boneNode.name = bone.name
            bones[bone.name] = boneNode
        }
        for bone in _assets.manifest.bones {
            guard let boneNode = bones[bone.name], let pivot = pivots[bone.name] else { continue }
            if let parent = bone.parent, let parentNode = bones[parent], let parentPivot = pivots[parent] {
                boneNode.simdPosition = pivot - parentPivot
                parentNode.addChildNode(boneNode)
            } else {
                boneNode.simdPosition = pivot
                pelvis.addChildNode(boneNode)
            }
        }
    }

    private func buildAnchors() {
        let all = _assets.manifest.anchors
        var pending = Array(all.keys).sorted()
        // Anchors that hang on other anchors need those first.
        while !pending.isEmpty {
            let before = pending.count
            pending.removeAll { name in
                guard let anchor = all[name] else { return true }
                let matrix = _assets.matrix(anchor)
                let anchorNode = SCNNode()
                anchorNode.name = name
                if anchor.kind == "bone" {
                    guard let bone = anchor.parent else {
                        anchorNode.simdTransform = matrix
                        anchors[name] = anchorNode
                        return true
                    }
                    guard let boneNode = bones[bone], let pivot = pivots[bone] else { return true }
                    var local = matrix
                    local.columns.3 -= SIMD4<Float>(pivot, 0)
                    anchorNode.simdTransform = local
                    boneNode.addChildNode(anchorNode)
                } else if anchor.kind == "anchor" {
                    guard let parent = anchor.parent, let parentAnchor = all[parent], let parentNode = anchors[parent] else {
                        return false
                    }
                    anchorNode.simdTransform = _assets.matrix(parentAnchor).inverse * matrix
                    parentNode.addChildNode(anchorNode)
                } else {
                    anchorNode.simdTransform = matrix
                }
                anchors[name] = anchorNode
                return true
            }
            if pending.count == before { break }
        }
    }

    private func buildParts() {
        let free = Set(_assets.manifest.anchors.filter { $0.value.kind == "free" && $0.key != "laptop" }.keys)
        for part in _assets.manifest.parts where !free.contains(part.anchor) {
            if part.boneIndices != nil {
                let skinNode = buildSkin(part)
                if let outfit = part.outfit, let skinNode { outfits[outfit, default: []].append(skinNode) }
                continue
            }
            guard let anchorNode = anchors[part.anchor] else { continue }
            let holder: SCNNode
            if let group = part.group {
                // A group may span several anchors (the laptop's base and lid): one holder per anchor.
                if let existing = anchorNode.childNodes.first(where: { $0.name == group }) {
                    holder = existing
                } else {
                    holder = SCNNode()
                    holder.name = group
                    anchorNode.addChildNode(holder)
                    if groups[group] == nil { groups[group] = holder }
                }
            } else {
                holder = anchorNode
            }
            let partNode = SCNNode(geometry: geometry(for: part, tint: nil))
            partNode.name = part.name
            holder.addChildNode(partNode)
            if let outfit = part.outfit { outfits[outfit, default: []].append(partNode) }
        }
    }

    private func sources(for part: BuddyAssetManifest.Part) -> [SCNGeometrySource] {
        let count = part.vertexCount
        return [
            SCNGeometrySource(data: _assets.bytes(part.positions), semantic: .vertex, vectorCount: count, usesFloatComponents: true,
                              componentsPerVector: 3, bytesPerComponent: 4, dataOffset: 0, dataStride: 12),
            SCNGeometrySource(data: _assets.bytes(part.normals), semantic: .normal, vectorCount: count, usesFloatComponents: true,
                              componentsPerVector: 3, bytesPerComponent: 4, dataOffset: 0, dataStride: 12),
            SCNGeometrySource(data: _assets.bytes(part.paint), semantic: .color, vectorCount: count, usesFloatComponents: true,
                              componentsPerVector: 4, bytesPerComponent: 4, dataOffset: 0, dataStride: 16),
            // SceneKit draws nothing with a texture argument when the mesh has no texture coordinates; these are unused.
            SCNGeometrySource(data: Data(count: count * 8), semantic: .texcoord, vectorCount: count, usesFloatComponents: true,
                              componentsPerVector: 2, bytesPerComponent: 4, dataOffset: 0, dataStride: 8),
        ]
    }

    private func geometry(for part: BuddyAssetManifest.Part, tint: NSColor?) -> SCNGeometry {
        let element = SCNGeometryElement(data: _assets.bytes(part.triangles), primitiveType: .triangles,
                                         primitiveCount: part.triangleCount, bytesPerIndex: 4)
        let geometry = SCNGeometry(sources: sources(for: part), elements: [element])
        geometry.materials = [_materials.material(for: part.shading, tint: tint)]
        return geometry
    }

    @discardableResult
    private func buildSkin(_ part: BuddyAssetManifest.Part) -> SCNNode? {
        guard let indexSlice = part.boneIndices, let weightSlice = part.boneWeights else { return nil }
        let geometry = self.geometry(for: part, tint: nil)
        let count = part.vertexCount
        let weights = SCNGeometrySource(data: _assets.bytes(weightSlice), semantic: .boneWeights, vectorCount: count,
                                        usesFloatComponents: true, componentsPerVector: 4, bytesPerComponent: 4,
                                        dataOffset: 0, dataStride: 16)
        let indices = SCNGeometrySource(data: _assets.bytes(indexSlice), semantic: .boneIndices, vectorCount: count,
                                        usesFloatComponents: false, componentsPerVector: 4, bytesPerComponent: 2,
                                        dataOffset: 0, dataStride: 8)
        let ordered = _assets.manifest.bones.compactMap { bones[$0.name] }
        // At rest every bone sits on its pivot with no turn, so the inverse bind is a plain shift back.
        let inverseBinds = _assets.manifest.bones.map { bone in
            NSValue(scnMatrix4: SCNMatrix4MakeTranslation(CGFloat(-bone.pivot[0]), CGFloat(-bone.pivot[1]), CGFloat(-bone.pivot[2])))
        }
        let skinNode = SCNNode(geometry: geometry)
        skinNode.name = part.name
        let skinner = SCNSkinner(baseGeometry: geometry, bones: ordered, boneInverseBindTransforms: inverseBinds,
                                 boneWeights: weights, boneIndices: indices)
        skinner.skeleton = carrier
        skinNode.skinner = skinner
        node.addChildNode(skinNode)
        return skinNode
    }
}
