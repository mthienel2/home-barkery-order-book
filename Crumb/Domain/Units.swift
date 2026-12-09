import Foundation

/// Kitchen unit conversion for recipe costing. Weights convert to grams, volumes to millilitres;
/// "each" only converts to itself. Returns nil when the units are incompatible.
enum Units {
    static let weight: [String: Decimal] = ["g": 1, "kg": 1000, "oz": Decimal(string: "28.3495")!, "lb": Decimal(string: "453.592")!]
    static let volume: [String: Decimal] = [
        "ml": 1, "l": 1000,
        "tsp": Decimal(string: "4.92892")!, "tbsp": Decimal(string: "14.7868")!,
        "cup": Decimal(string: "236.588")!, "fl oz": Decimal(string: "29.5735")!,
    ]
    static let count: Set<String> = ["each", "dozen"]

    static let all: [String] = ["g", "kg", "oz", "lb", "ml", "l", "tsp", "tbsp", "cup", "fl oz", "each", "dozen"]

    static func convert(_ qty: Decimal, from: String, to: String) -> Decimal? {
        let from = from.lowercased(), to = to.lowercased()
        if from == to { return qty }
        if let a = weight[from], let b = weight[to] { return qty * a / b }
        if let a = volume[from], let b = volume[to] { return qty * a / b }
        if from == "dozen", to == "each" { return qty * 12 }
        if from == "each", to == "dozen" { return qty / 12 }
        return nil
    }
}
