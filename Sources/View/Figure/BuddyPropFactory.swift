import AppKit
import SceneKit

/// Builds drawable geometry from the exported parts, shaded by the matcaps: for the figure, and for loose props
/// (homes, finds, the easel) that are placed anywhere, in any scene.
@MainActor
final class BuddyPropFactory {
    private let _assets: BuddyAssets
    private let _materials: BuddyMatcapMaterials

    init(assets: BuddyAssets, materials: BuddyMatcapMaterials) {
        _assets = assets
        _materials = materials
    }

    /// A loose prop (every part hung on the free anchor `name`, e.g. "home.classic"), as a new node round its origin.
    /// Empty when the assets have no such prop.
    func prop(_ name: String, tint: NSColor? = nil) -> SCNNode {
        let holder = SCNNode()
        holder.name = name
        for part in _assets.manifest.parts where part.anchor == name {
            holder.addChildNode(SCNNode(geometry: geometry(for: part, tint: tint)))
        }
        return holder
    }

    func geometry(for part: BuddyAssetManifest.Part, tint: NSColor?) -> SCNGeometry {
        let element = SCNGeometryElement(data: _assets.bytes(part.triangles), primitiveType: .triangles,
                                         primitiveCount: part.triangleCount, bytesPerIndex: 4)
        let geometry = SCNGeometry(sources: sources(for: part), elements: [element])
        geometry.materials = [_materials.material(for: part.shading, tint: tint)]
        return geometry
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
}
