import AppKit
import simd

/// What tools/export (Blender/export_assets.py) wrote: the skeleton, the parts and where they hang, and the matcaps.
struct BuddyAssetManifest: Decodable {
    struct Frame: Decodable {
        /// Width and height of the filmed square, in body units.
        let width: Float
        /// Where the ground is, as a part of the height from the bottom.
        let groundFraction: Float
        let tiltDegrees: Float
        let bodyHeight: Float
    }

    struct Bone: Decodable {
        let name: String
        let pivot: [Float]
        let parent: String?
    }

    struct Anchor: Decodable {
        /// Column-major 4x4, model space, rest pose.
        let matrix: [Float]
        let parent: String?
        /// "bone": hangs on a bone; "anchor": hangs on another anchor; "free": a loose prop.
        let kind: String
    }

    struct Slice: Decodable {
        let offset: Int
        let length: Int
    }

    struct Part: Decodable {
        let name: String
        let anchor: String
        let group: String?
        let shading: String
        let vertexCount: Int
        let triangleCount: Int
        let positions: Slice
        let normals: Slice
        let paint: Slice
        let triangles: Slice
        let boneIndices: Slice?
        let boneWeights: Slice?
        /// The outfit (`BuddySkin`) the part belongs to; nil for parts every outfit has (the face, the props).
        let outfit: String?
    }

    let frame: Frame
    let bones: [Bone]
    let anchors: [String: Anchor]
    let parts: [Part]
    let matcapCrop: Float
}

/// The exported character, loaded into memory.
final class BuddyAssets {
    let manifest: BuddyAssetManifest
    let data: Data
    let matcaps: [String: NSImage]

    init(directory: URL) throws {
        let json = try Data(contentsOf: directory.appendingPathComponent("buddy.json"))
        manifest = try JSONDecoder().decode(BuddyAssetManifest.self, from: json)
        data = try Data(contentsOf: directory.appendingPathComponent("buddy.bin"), options: .mappedIfSafe)
        var images: [String: NSImage] = [:]
        let folder = directory.appendingPathComponent("matcaps")
        for file in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
            where file.pathExtension == "png" {
            images[file.deletingPathExtension().lastPathComponent] = NSImage(contentsOf: file)
        }
        matcaps = images
    }

    func bytes(_ slice: BuddyAssetManifest.Slice) -> Data {
        data.subdata(in: slice.offset..<(slice.offset + slice.length))
    }

    func matrix(_ anchor: BuddyAssetManifest.Anchor) -> simd_float4x4 {
        let m = anchor.matrix
        return simd_float4x4(columns: (SIMD4(m[0], m[1], m[2], m[3]), SIMD4(m[4], m[5], m[6], m[7]),
                                       SIMD4(m[8], m[9], m[10], m[11]), SIMD4(m[12], m[13], m[14], m[15])))
    }
}
