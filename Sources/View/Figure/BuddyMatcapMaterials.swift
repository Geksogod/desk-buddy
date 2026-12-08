import AppKit
import SceneKit

/// Materials that shade a surface by looking its facing direction up in a matcap: a ball of the same material
/// rendered by Cycles under the studio lights. Up to three matcaps are blended by the vertex paint
/// (red: A to B, green: towards C) and darkened by the baked occlusion in the paint's alpha.
@MainActor
final class BuddyMatcapMaterials {
    private let _assets: BuddyAssets
    private var _cache: [String: SCNMaterial] = [:]

    private let _geometryModifier = """
    #pragma varyings
    float4 paint;
    float height;
    #pragma body
    out.paint = _geometry.color;
    out.height = _geometry.position.y;
    """

    private let _fragmentModifier = """
    #pragma arguments
    texture2d<float, access::sample> matcapA;
    texture2d<float, access::sample> matcapB;
    texture2d<float, access::sample> matcapC;
    float occlusionStrength;
    float crop;
    float eyeGlow;
    float eyeRed;
    float blushBoost;
    float albedoPaint;
    float4 tint;
    #pragma varyings
    float4 paint;
    float height;
    #pragma body
    constexpr sampler linearSampler(filter::linear, address::clamp_to_edge);
    float3 n = normalize(_surface.normal);
    float2 q = n.xy / crop;
    float reach = length(q);
    if (reach > 0.995) { q *= 0.995 / reach; }
    float2 uv = float2(q.x, -q.y) * 0.5 + 0.5;
    float4 a = matcapA.sample(linearSampler, uv);
    float4 b = matcapB.sample(linearSampler, uv);
    float4 c = matcapC.sample(linearSampler, uv);
    float4 p = in.paint;
    // Meals carry their colours in the paint, over a white matcap.
    float4 base = albedoPaint > 0.0 ? float4(a.rgb * p.rgb * albedoPaint, a.a) : mix(mix(a, b, p.r), c, clamp(p.g * blushBoost, 0.0, 1.0));
    float occlusion = mix(1.0, p.a, occlusionStrength);
    float3 colour = base.rgb * occlusion * tint.rgb;
    if (eyeGlow > 0.0) {
        float h = clamp((in.height / 0.142 + 1.0) * 0.5, 0.0, 1.0);
        float3 warm = mix(float3(0.95, 0.42, 0.10), float3(1.0, 0.16, 0.12), eyeRed);
        float3 plum = mix(float3(0.30, 0.10, 0.30), float3(0.42, 0.02, 0.05), eyeRed);
        float3 glow = h < 0.30 ? mix(warm, plum, h / 0.30) : mix(plum, float3(0.0), clamp((h - 0.30) / 0.25, 0.0, 1.0));
        colour += glow * eyeGlow;
    }
    float alpha = base.a * tint.a;
    _output.color = float4(colour * alpha, alpha);
    """

    init(assets: BuddyAssets) {
        _assets = assets
    }

    /// One material per kind of surface ("skin", "scarf", "eye"...). Materials are shared between parts.
    func material(for shading: String, tint: NSColor? = nil) -> SCNMaterial {
        let key = tint.map { "\(shading)#\($0)" } ?? shading
        if let cached = _cache[key] { return cached }
        let material = SCNMaterial()
        material.lightingModel = .constant
        material.isDoubleSided = true
        material.shaderModifiers = [.geometry: _geometryModifier, .fragment: _fragmentModifier]
        let (a, b, c, occlusion) = recipe(for: shading)
        setTexture(material, "matcapA", a)
        setTexture(material, "matcapB", b ?? a)
        setTexture(material, "matcapC", c ?? b ?? a)
        material.setValue(NSNumber(value: occlusion), forKey: "occlusionStrength")
        material.setValue(NSNumber(value: _assets.manifest.matcapCrop), forKey: "crop")
        material.setValue(NSNumber(value: shading == "eye" || shading == "eyeRuby" ? 1.6 : 0), forKey: "eyeGlow")
        material.setValue(NSNumber(value: shading == "eyeRuby" ? 1 : 0), forKey: "eyeRed")
        material.setValue(NSNumber(value: 1), forKey: "blushBoost")
        material.setValue(NSNumber(value: shading == "food" || shading == "foodGloss" ? 1.16 : 0), forKey: "albedoPaint")
        let colour = (tint ?? flatColour(for: shading) ?? .white).usingColorSpace(.sRGB) ?? .white
        material.setValue(NSValue(scnVector4: SCNVector4(colour.redComponent.linear, colour.greenComponent.linear,
                                                         colour.blueComponent.linear, colour.alphaComponent)),
                          forKey: "tint")
        if shading == "bubble" || shading == "wing" {
            material.blendMode = .alpha
            material.writesToDepthBuffer = false
            material.transparencyMode = .singleLayer
        }
        _cache[key] = material
        return material
    }

    /// Pinker cheeks while the buddy is being petted: 0 is normal, 1 is fully flushed.
    func setBlush(_ amount: Float) {
        // Only when it changes: setting a shader value makes the material be sent to the GPU again.
        guard abs(amount - _blush) > 0.004 || (amount == 0 && _blush != 0) else { return }
        _blush = amount
        for skin in ["skin", "skinFairy", "skinBellplume", "skinDragon"] {
            _cache[skin]?.setValue(NSNumber(value: 1 + amount * 0.8), forKey: "blushBoost")
        }
    }

    private var _blush: Float = 0

    /// Matcaps A, B, C and how strongly the baked occlusion darkens it.
    private func recipe(for shading: String) -> (String, String?, String?, Float) {
        switch shading {
        case "skin": return ("skinWhite", "skinCool", "skinBlush", 0.75)
        case "skinFairy": return ("skinWhite", "skinCream", "skinBlush", 0.75)
        case "skinBellplume": return ("skinWhite", "skinWhite", "skinBlush", 0.75)
        case "skinDragon": return ("skinWhite", "skinWhite", "skinBlush", 0.75)
        case "hair": return ("hairPink", "hairPeach", "hairGold", 0)
        case "hairDragon": return ("hairSilver", "hairShade", nil, 0)
        case "crimson": return ("crimson", "crimsonDark", nil, 0)
        case "wingMembrane": return ("wingRuby", "wingShadow", nil, 0)
        case "plume": return ("plumeGold", "plumeLight", nil, 0)
        case "leaf": return ("leafDark", "leafLight", nil, 0)
        case "wing": return ("wingFilm", "wingGlow", nil, 0)
        case "wingVein": return ("matte", nil, nil, 0)
        case "scarf": return ("scarfBlue", "scarfViolet", nil, 0)
        case "tail": return ("tailPink", "tailViolet", "tailBlue", 0)
        case "white", "screen", "sparkle": return ("matte", nil, nil, 0)
        default: return (shading, nil, nil, 0)
        }
    }

    /// Glowing surfaces: a flat colour over the white matte ball, washed out to read as light.
    private func flatColour(for shading: String) -> NSColor? {
        switch shading {
        case "white": return NSColor(white: 1.25, alpha: 1)
        case "screen": return NSColor(srgbRed: 0.80, green: 0.90, blue: 1.0, alpha: 1)
        case "sparkle": return NSColor(srgbRed: 1.0, green: 0.88, blue: 0.48, alpha: 1)
        // The wings are thin film: mostly see-through, the veins a warm glow.
        case "wing": return NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 0.42)
        case "wingVein": return NSColor(srgbRed: 1.2, green: 1.1, blue: 0.82, alpha: 1)
        default: return nil
        }
    }

    private func setTexture(_ material: SCNMaterial, _ key: String, _ name: String) {
        let property = SCNMaterialProperty(contents: _assets.matcaps[name] ?? NSColor.magenta)
        property.minificationFilter = .linear
        property.magnificationFilter = .linear
        property.mipFilter = .linear
        material.setValue(property, forKey: key)
    }
}

private extension CGFloat {
    /// sRGB component to linear light: the shader works in linear light.
    var linear: CGFloat {
        self <= 0.04045 ? self / 12.92 : pow((self + 0.055) / 1.055, 2.4)
    }
}
