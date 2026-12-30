import CoreText
import Foundation

/// Registers every bundled font listed by the asset manifest exactly once per process.
public enum BundledFonts {
    private static let names: [String: String] = register()

    /// "font-inter@700" asks a variable font for a weight; plain ids keep the font's default.
    public static func font(id: String, size: Double) -> CTFont {
        let parts = id.split(separator: "@", maxSplits: 1).map(String.init)
        let base = parts.first ?? id
        let name = names[base] ?? (base == "DSEG7Classic-Bold" ? base : "Inter-Regular")
        let font = CTFontCreateWithName(name as CFString, CGFloat(size), nil)
        guard parts.count == 2, let weight = Double(parts[1]) else { return font }
        let axis = 0x77676874 as NSNumber // 'wght'
        let descriptor = CTFontDescriptorCreateWithAttributes([kCTFontVariationAttribute: [axis: weight]] as CFDictionary)
        return CTFontCreateCopyWithAttributes(font, CGFloat(size), nil, descriptor)
    }

    /// Every asset-manifest font id that registered successfully with Core Text, for tests that need to
    /// exercise the whole typography kit without duplicating `Bundle.module` asset-manifest lookup.
    public static var registeredIDs: [String] { names.keys.sorted() }

    private static func register() -> [String: String] {
        var names: [String: String] = [:]
        guard let manifestURL = Bundle.module.url(forResource: "manifest", withExtension: "json", subdirectory: "Assets"),
              let data = try? Data(contentsOf: manifestURL),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let assets = root["assets"] as? [[String: Any]] else { return names }
        for asset in assets where asset["assetType"] as? String == "font" {
            guard let id = asset["assetID"] as? String, let path = asset["relativePath"] as? String else { continue }
            let parts = path.split(separator: "/").map(String.init)
            guard let filename = parts.last else { continue }
            let subdirectory = "Assets/" + parts.dropLast().joined(separator: "/")
            guard let url = Bundle.module.url(forResource: (filename as NSString).deletingPathExtension,
                                              withExtension: (filename as NSString).pathExtension,
                                              subdirectory: subdirectory),
                  let data = try? Data(contentsOf: url),
                  let provider = CGDataProvider(data: data as CFData),
                  let cgFont = CGFont(provider) else { continue }
            var error: Unmanaged<CFError>?
            if CTFontManagerRegisterFontsForURL(url as CFURL, .process, &error) || error == nil {
                names[id] = CTFontCopyPostScriptName(CTFontCreateWithGraphicsFont(cgFont, 12, nil, nil)) as String
            }
        }
        return names
    }
}
