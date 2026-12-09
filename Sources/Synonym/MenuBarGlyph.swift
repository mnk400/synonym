import AppKit

extension NSImage {
    /// The S from the app icon (`Support/Synonym.icon/Assets/s.svg`), cropped to the glyph and 16 pt tall, as a template:
    /// only its shape counts. Drawn from its SVG here, not an asset catalog, so it shows in any build, `swift run` too.
    static let menuBarGlyph: NSImage = {
        let svg = """
            <svg xmlns="http://www.w3.org/2000/svg" width="12.55" height="16" viewBox="44 22 313 399">
            <path d="M195.39 417.83Q168.47 417.83 142.10 411.94Q115.74 406.05 94.42 395.39Q73.11 384.73 60.49 369.59Q47.87 354.44 47.87 335.37Q47.87 311.81 62.17 298.63Q76.47 285.45 97.23 285.45Q116.30 285.45 128.64 291.34Q140.98 297.23 151.36 303.12Q161.73 309.01 173.51 309.01Q192.03 309.01 192.03 294.42Q192.03 287.13 179.12 281.52Q166.22 275.91 146.03 268.34Q125.83 260.77 103.96 247.86Q71.42 228.23 59.64 205.51Q47.87 182.80 47.87 150.26Q47.87 117.17 68.62 88.56Q89.37 59.95 124.71 42.56Q160.05 25.17 203.80 25.17Q245.87 25.17 280.09 38.07Q314.31 50.98 334.22 72.57Q354.13 94.17 354.13 121.65Q354.13 144.09 344.88 157.55Q335.62 171.02 321.88 177.19Q308.14 183.36 295.24 183.36Q276.17 183.36 266.63 181.11Q257.09 178.87 251.76 176.34Q246.44 173.82 240.55 171.58Q234.66 169.33 222.88 169.33Q216.15 169.33 209.41 173.82Q202.68 178.31 202.68 187.28Q202.68 195.70 214.74 200.46Q226.80 205.23 240.27 210.28Q290.19 228.23 315.99 252.63Q341.79 277.03 341.79 316.86Q341.79 364.54 303.37 391.18Q264.95 417.83 195.39 417.83Z"/></svg>
            """
        let image = NSImage(data: Data(svg.utf8)) ?? NSImage(systemSymbolName: "s.circle", accessibilityDescription: nil)!
        image.isTemplate = true
        return image
    }()
}
