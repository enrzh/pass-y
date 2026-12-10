import Foundation

extension String {
    func leftPadding(toLength: Int, withPad character: Character) -> String {
        let currentLength = count
        if currentLength < toLength {
            return String(repeatElement(character, count: toLength - currentLength)) + self
        } else {
            return String(suffix(toLength))
        }
    }
}
