import Foundation

enum TextZoom {
    static let levels = [75, 90, 100, 110, 125, 150, 175, 200, 250, 300, 350, 400]
    static let standard = 100

    static func step(_ current: Int, by offset: Int) -> Int {
        guard let index = levels.firstIndex(of: current) else { return standard }
        return levels[min(max(0, index + offset), levels.count - 1)]
    }
}
