import SwiftUI

/// The logo, from the brand kit's SVG files.
enum Logo {
    static let symbolSize = CGSize(width: 207, height: 176)
    static let lockupSize = CGSize(width: 1406, height: 182)

    static let symbol = path(symbolData)
    static let lockup: Path = {
        var both = symbol
        both.addPath(path(wordData).applying(.init(translationX: 256, y: 0)))
        return both
    }()

    /// For the menu bar. macOS colours it.
    static let menuBarImage: NSImage = {
        let height: CGFloat = 14
        let scale = height / symbolSize.height
        let image = NSImage(size: NSSize(width: symbolSize.width * scale, height: height), flipped: true) { _ in
            NSColor.black.setFill()
            NSBezierPath(cgPath: symbol.applying(.init(scaleX: scale, y: scale)).cgPath).fill()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Loudmouth"
        return image
    }()

    /// Reads the few commands these files use: M, L, H, V, Q and Z, all absolute.
    private static func path(_ data: String) -> Path {
        var path = Path()
        var at = CGPoint.zero
        let scanner = Scanner(string: data)
        scanner.charactersToBeSkipped = CharacterSet(charactersIn: " ,\n")
        var command: Character = "M"
        func number() -> CGFloat { CGFloat(scanner.scanDouble() ?? 0) }
        while !scanner.isAtEnd {
            if let letter = scanner.scanCharacters(from: .letters)?.last { command = letter }
            switch command {
            case "M":
                at = CGPoint(x: number(), y: number())
                path.move(to: at)
                command = "L"
            case "L":
                at = CGPoint(x: number(), y: number())
                path.addLine(to: at)
            case "H":
                at.x = number()
                path.addLine(to: at)
            case "V":
                at.y = number()
                path.addLine(to: at)
            case "Q":
                let control = CGPoint(x: number(), y: number())
                at = CGPoint(x: number(), y: number())
                path.addQuadCurve(to: at, control: control)
            default:
                path.closeSubpath()
            }
        }
        return path
    }

    private static let symbolData = """
        M1 36L207 0V51L183 68V45L139 80V54L93 85V58L46 90V62L1 92Z M0 129L23 109V134L71 102V128L117 98V124L162 95V121 \
        L206 91V141L0 176Z
        """
    private static let wordData = """
        M14.1 1.5V175.0H48.6V1.5ZM94.4 112.3Q94.4 104.8 95.9 97.5Q97.35 90.2 100.9 84.6Q104.4 79.0 110.2 75.5 \
        Q116.1 72.0 124.8 72.0Q133.6 72.0 139.5 75.5Q145.5 79.0 149.0 84.6Q152.5 90.2 154.0 97.5 \
        Q155.4 104.8 155.4 112.3Q155.4 119.8 154.0 127.0Q152.5 134.2 149.0 139.9Q145.5 145.6 139.5 149.0 \
        Q133.6 152.4 124.8 152.4Q116.1 152.4 110.2 149.0Q104.4 145.6 100.9 139.9Q97.35 134.2 95.9 127.0 \
        Q94.4 119.8 94.4 112.3ZM59.9 112.3Q59.9 127.4 64.5 139.5Q69.2 151.7 77.7 160.3Q86.2 168.9 98.1 173.5 \
        Q110.0 178.2 124.8 178.2Q139.6 178.2 151.7 173.5Q163.7 168.9 172.2 160.3Q180.7 151.7 185.3 139.5 \
        Q189.9 127.4 189.9 112.3Q189.9 97.2 185.3 85.0Q180.7 72.7 172.2 64.1Q163.7 55.4 151.7 50.7 \
        Q139.6 46.0 124.8 46.0Q110.0 46.0 98.1 50.7Q86.2 55.4 77.7 64.1Q69.2 72.7 64.5 85.0Q59.9 97.2 59.9 112.3Z \
        M318.1 175.0V49.4H283.6V115.2Q283.6 134.4 277.3 142.8Q271.0 151.2 256.9 151.2Q244.5 151.2 239.7 143.5 \
        Q234.8 135.9 234.8 120.3V49.4H200.3V126.6Q200.3 138.3 202.4 147.9Q204.4 157.5 209.5 164.2 \
        Q214.6 170.9 223.5 174.5Q232.4 178.2 246.2 178.2Q257.2 178.2 267.6 173.3Q278.0 168.4 284.6 157.5H285.3V175.0Z \
        M421.6 111.82Q421.6 119.6 420.1 126.9Q418.7 134.2 415.3 139.9Q411.8 145.6 406.1 149.0Q400.4 152.4 391.9 152.4 \
        Q383.9 152.4 378.2 148.9Q372.5 145.4 368.7 139.6Q364.9 133.9 363.2 126.6Q361.5 119.4 361.5 112.1 \
        Q361.5 104.3 363.1 97.1Q364.7 89.95 368.2 84.4Q371.8 78.8 377.6 75.37Q383.4 72.0 391.9 72.0 \
        Q400.4 72.0 406.0 75.37Q411.6 78.8 415.1 84.2Q418.7 89.7 420.1 96.9Q421.6 104.0 421.6 111.82ZM422.1 159.0 \
        V175.0H454.9V1.5H420.4V64.7H419.9Q414.0 55.4 404.0 50.7Q393.9 46.0 382.7 46.0Q368.8 46.0 358.4 51.4 \
        Q347.9 56.9 341.0 65.9Q334.1 74.9 330.6 86.7Q327.0 98.5 327.0 111.1Q327.0 124.2 330.6 136.4 \
        Q334.1 148.5 341.0 157.9Q347.9 167.2 358.6 172.7Q369.3 178.2 383.4 178.2Q395.8 178.2 405.7 173.7 \
        Q415.5 169.2 421.6 159.0ZM469.8 49.4V175.0H504.3V102.1Q504.3 92.9 507.0 87.2Q509.7 81.4 513.5 78.4 \
        Q517.2 75.37 521.2 74.3Q525.2 73.2 527.7 73.2Q535.9 73.2 540.2 76.0Q544.4 78.8 546.3 83.4 \
        Q548.1 88.0 548.3 93.5Q548.6 98.9 548.6 104.53V175.0H583.1V105.0Q583.1 99.2 583.9 93.5Q584.8 87.8 587.3 83.3 \
        Q589.9 78.8 594.4 76.0Q598.9 73.2 606.2 73.2Q613.4 73.2 617.7 75.6Q622.0 78.0 624.1 82.2Q626.3 86.3 626.8 91.9 \
        Q627.3 97.5 627.3 103.8V175.0H661.8V90.9Q661.8 78.8 658.4 70.1Q655.0 61.5 648.9 56.2Q642.8 50.8 634.3 48.4 \
        Q625.8 46.0 615.9 46.0Q602.8 46.0 593.2 52.3Q583.6 58.6 578.0 66.9Q572.9 55.2 563.0 50.6Q553.2 46.0 541.3 46.0 \
        Q528.9 46.0 519.3 51.3Q509.7 56.7 502.9 66.4H502.4V49.4ZM707.6 112.3Q707.6 104.8 709.1 97.5 \
        Q710.6 90.2 714.1 84.6Q717.6 79.0 723.4 75.5Q729.3 72.0 738.0 72.0Q746.76 72.0 752.7 75.5 \
        Q758.7 79.0 762.2 84.6Q765.7 90.2 767.2 97.5Q768.6 104.8 768.6 112.3Q768.6 119.8 767.2 127.0 \
        Q765.7 134.2 762.2 139.9Q758.7 145.6 752.7 149.0Q746.76 152.4 738.0 152.4Q729.3 152.4 723.4 149.0 \
        Q717.6 145.6 714.1 139.9Q710.6 134.2 709.1 127.0Q707.6 119.8 707.6 112.3ZM673.1 112.3Q673.1 127.4 677.7 139.5 \
        Q682.4 151.7 690.9 160.3Q699.4 168.9 711.3 173.5Q723.2 178.2 738.0 178.2Q752.8 178.2 764.9 173.5 \
        Q776.9 168.9 785.4 160.3Q793.9 151.7 798.5 139.5Q803.1 127.4 803.1 112.3Q803.1 97.2 798.5 85.0 \
        Q793.9 72.7 785.4 64.1Q776.9 55.4 764.9 50.7Q752.8 46.0 738.0 46.0Q723.2 46.0 711.3 50.7Q699.4 55.4 690.9 64.1 \
        Q682.4 72.7 677.7 85.0Q673.1 97.2 673.1 112.3ZM931.3 175.0V49.4H896.8V115.2Q896.8 134.4 890.5 142.8 \
        Q884.2 151.2 870.1 151.2Q857.7 151.2 852.9 143.5Q848.0 135.9 848.0 120.3V49.4H813.5V126.6 \
        Q813.5 138.3 815.6 147.9Q817.6 157.5 822.7 164.2Q827.8 170.9 836.7 174.5Q845.6 178.2 859.4 178.2 \
        Q870.4 178.2 880.8 173.3Q891.3 168.4 897.8 157.5H898.5V175.0ZM989.3 49.4V11.7H954.8V49.4H933.9V72.5H954.8 \
        V146.6Q954.8 156.0 958.0 161.9Q961.1 167.71 966.6 170.9Q972.1 174.0 979.2 175.1Q986.4 176.2 994.4 176.2 \
        Q999.5 176.2 1004.9 176.0Q1010.2 175.7 1014.6 175.0V148.27Q1012.2 148.8 1009.5 149.0Q1006.8 149.2 1003.9 149.2 \
        Q995.2 149.2 992.2 146.3Q989.3 143.41 989.3 134.7V72.5H1014.6V49.4ZM1019.1 1.5V175.0H1053.6V109.1 \
        Q1053.6 89.95 1060.0 81.6Q1066.3 73.2 1080.4 73.2Q1092.8 73.2 1097.6 80.8Q1102.5 88.5 1102.5 104.0V175.0 \
        H1137.0V97.7Q1137.0 86.1 1134.9 76.5Q1132.9 66.9 1127.7 60.2Q1122.6 53.5 1113.8 49.7Q1104.9 46.0 1091.1 46.0 \
        Q1081.3 46.0 1071.1 50.9Q1060.9 55.9 1054.4 66.9H1053.6V1.5Z
        """
}

/// Draws one of the shapes above at a height.
struct LogoView: View {
    let shape: Path
    let size: CGSize
    let height: CGFloat

    var body: some View {
        let scale = height / size.height
        shape.applying(.init(scaleX: scale, y: scale))
            .fill()
            .frame(width: size.width * scale, height: height)
            .accessibilityElement()
            .accessibilityLabel("Loudmouth")
    }
}
