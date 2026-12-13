/**
 * [INPUT]: QuickCalculation 已解析的十进制数和未消费的单位短语。只接受明确的换算方向。
 * [OUTPUT]: UnitConversion 统一度量、温标和数据量，返回可复制的数值与目标单位。非法组合交回普通搜索。
 * [POS]: Launcher 的本地换算表。命中分隔符后才载入。像素仅参与等分与缩放，不推测屏幕密度。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Foundation

enum UnitConversion {
    private enum Dimension { case length, area, mass, temperature, volume, data }

    private struct Measure {
        let dimension: Dimension
        let symbol: String
        let factor: Decimal
        let zero: Decimal
    }

    static func convert(_ number: Decimal, suffix: Substring) -> String? {
        let phrase = suffix.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        for separator in ["换算成", "换算为", "转换成", "转换为", "转为", "转", "到", "→", "=", " to ", " in "] {
            guard let marker = phrase.range(of: separator, options: .caseInsensitive) else { continue }
            guard let source = lookup(phrase[..<marker.lowerBound]),
                  let target = lookup(phrase[marker.upperBound...]), source.dimension == target.dimension,
                  source.dimension != .temperature || number >= source.zero else { return nil }
            let scaled = (number - source.zero) * source.factor
            let value = scaled / target.factor + target.zero
            guard !value.isNaN else { return nil }
            return format(value, unit: target.symbol)
        }
        return nil
    }

    private static func lookup(_ name: Substring) -> Measure? {
        let key = name.trimmingCharacters(in: .whitespaces)
        if let match = units[key] { return match }
        // 英文单词允许首字母大写。符号保持原样，避免把 Mb 当成 MB。
        guard key.count > 2 else { return nil }
        let word = key.lowercased()
        guard let match = units[word], word != match.symbol else { return nil }
        return match
    }

    // MARK: - 通常保留十位小数。小数点后的前导零不占精度，避免微小数据量舍入成零。
    static func format(_ value: Decimal, unit: String) -> String {
        var magnitude = abs(value)
        var scale = 10
        while magnitude > 0 && magnitude < Decimal(1) / 10 {
            magnitude *= 10
            scale += 1
        }
        var raw = value, rounded = Decimal()
        NSDecimalRound(&rounded, &raw, scale, .plain)
        let text = rounded == 0 ? "0" : NSDecimalString(&rounded, Locale(identifier: "en_US_POSIX"))
        return text + " " + unit
    }

    // MARK: - 全部常量由整数或十进制比值构造。质量、长度与容量分别以克、毫米和升为基准。
    private static let units: [String: Measure] = {
        var table = [String: Measure]()
        func add(_ dimension: Dimension, _ symbol: String, _ factor: Decimal, _ names: String = "",
                 zero: Decimal = 0) {
            let measure = Measure(dimension: dimension, symbol: symbol, factor: factor, zero: zero)
            table[symbol] = measure
            for name in names.split(separator: "|") { table[String(name)] = measure }
        }
        let inch = Decimal(254) / 10
        let foot = inch * 12
        add(.length, "mm", 1, "毫米|millimeter|millimeters|millimetre|millimetres")
        add(.length, "cm", 10, "厘米|公分|centimeter|centimeters|centimetre|centimetres")
        add(.length, "m", 1000, "米|公尺|meter|meters|metre|metres")
        add(.length, "km", 1_000_000, "公里|千米|kilometer|kilometers|kilometre|kilometres")
        add(.length, "in", inch, "英寸|inch|inches")
        add(.length, "ft", foot, "英尺|foot|feet")
        add(.length, "yd", foot * 3, "码|yard|yards")
        add(.length, "mi", foot * 5280, "英里|mile|miles")

        add(.area, "mm²", 1, "平方毫米|mm2|mm^2")
        add(.area, "cm²", 100, "平方厘米|cm2|cm^2")
        add(.area, "m²", 1_000_000, "平方米|平米|m2|m^2|sqm|square meters|square metres")
        add(.area, "km²", 1_000_000_000_000, "平方千米|平方公里|km2|km^2")
        add(.area, "in²", inch * inch, "平方英寸|in2|in^2|sq in|square inches")
        add(.area, "ft²", foot * foot, "平方英尺|ft2|ft^2|sq ft|sqft|square feet")
        add(.area, "ha", 10_000_000_000, "公顷|hectare|hectares")

        let pound = Decimal(45_359_237) / 100_000
        add(.mass, "mg", Decimal(1) / 1000, "毫克|milligram|milligrams")
        add(.mass, "g", 1, "克|gram|grams")
        add(.mass, "kg", 1000, "千克|公斤|kilogram|kilograms")
        add(.mass, "t", 1_000_000, "吨|公吨|tonne|tonnes")
        add(.mass, "lb", pound, "磅|英磅|lbs|pound|pounds")
        add(.mass, "oz", pound / 16, "盎司|ounce|ounces")

        // 温度从绝对零度起算。华氏一度为摄氏一度的 5/9。
        add(.temperature, "°C", 9, "℃|摄氏度|celsius", zero: Decimal(-27_315) / 100)
        add(.temperature, "°F", 5, "℉|华氏度|fahrenheit", zero: Decimal(-45_967) / 100)
        add(.temperature, "K", 9, "开尔文|kelvin")

        add(.volume, "mL", Decimal(1) / 1000, "毫升|ml|立方厘米|cm³|cm3|milliliter|milliliters")
        add(.volume, "L", 1, "升|公升|l|liter|liters|litre|litres")
        add(.volume, "m³", 1000, "立方米|m3|m^3")
        let gallon = 231 * inch * inch * inch / 1_000_000
        add(.volume, "US gal", gallon, "美制加仑|us gal|us gallon|us gallons")
        add(.volume, "US fl oz", gallon / 128, "美制液量盎司|us fl oz")

        add(.data, "bit", 1, "比特|位|b|bits")
        add(.data, "B", 8, "字节|byte|bytes")
        var si: Decimal = 1, binary: Decimal = 1
        for prefix in ["K", "M", "G", "T", "P"] {
            si *= 1000
            binary *= 1024
            let decimal = prefix == "K" ? "k" : prefix
            add(.data, decimal + "B", si * 8, prefix + "B")
            add(.data, decimal + "bit", si, decimal + "b|" + prefix + "b")
            add(.data, prefix + "iB", binary * 8)
            add(.data, prefix + "ibit", binary, prefix + "ib")
        }
        return table
    }()
}
