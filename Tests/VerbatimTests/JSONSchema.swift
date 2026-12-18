import Foundation

/// The subset of JSON Schema 2020-12 the CLI output schema uses: type, enum, const, required,
/// properties, additionalProperties false, items, minItems, minimum, maximum, exclusiveMinimum,
/// minLength, oneOf. An unknown keyword is an error, so the schema can't outgrow the validator unnoticed.
enum JSONSchema {
    static let known: Set<String> = ["$schema", "$id", "title", "description", "type", "enum", "const", "required", "properties",
        "additionalProperties", "items", "minItems", "minimum", "maximum", "exclusiveMinimum", "minLength", "oneOf"]

    static func validate(_ value: Any, against schema: [String: Any], path: String = "$") -> [String] {
        var errors: [String] = []
        for key in schema.keys where !known.contains(key) { errors.append("\(path): validator does not know keyword \(key)") }
        if let type = schema["type"] as? String, !matches(value, type) { errors.append("\(path): expected \(type)") }
        if let values = schema["enum"] as? [Any], !values.contains(where: { equal($0, value) }) { errors.append("\(path): not in enum") }
        if let c = schema["const"], !equal(c, value) { errors.append("\(path): not the constant \(c)") }
        if let options = schema["oneOf"] as? [[String: Any]] {
            let ok = options.filter { validate(value, against: $0, path: path).isEmpty }.count
            if ok != 1 { errors.append("\(path): matches \(ok) of oneOf, needs exactly 1") }
        }
        if let n = value as? NSNumber, !isBool(n) {
            if let m = schema["minimum"] as? Double, n.doubleValue < m { errors.append("\(path): below minimum \(m)") }
            if let m = schema["maximum"] as? Double, n.doubleValue > m { errors.append("\(path): above maximum \(m)") }
            if let m = schema["exclusiveMinimum"] as? Double, n.doubleValue <= m { errors.append("\(path): not above \(m)") }
        }
        if let s = value as? String, let m = schema["minLength"] as? Int, s.count < m { errors.append("\(path): shorter than \(m)") }
        if let array = value as? [Any] {
            if let m = schema["minItems"] as? Int, array.count < m { errors.append("\(path): fewer than \(m) items") }
            if let items = schema["items"] as? [String: Any] {
                for (i, item) in array.enumerated() { errors += validate(item, against: items, path: "\(path)[\(i)]") }
            }
        }
        if let object = value as? [String: Any] {
            let properties = schema["properties"] as? [String: [String: Any]] ?? [:]
            for key in schema["required"] as? [String] ?? [] where object[key] == nil { errors.append("\(path): missing \(key)") }
            for (key, item) in object {
                if let sub = properties[key] { errors += validate(item, against: sub, path: "\(path).\(key)") }
                else if schema["additionalProperties"] as? Bool == false { errors.append("\(path): unknown field \(key)") }
            }
        }
        return errors
    }

    static func matches(_ value: Any, _ type: String) -> Bool {
        switch type {
        case "object": return value is [String: Any]
        case "array": return value is [Any]
        case "string": return value is String
        case "number": return (value as? NSNumber).map { !isBool($0) } ?? false
        case "null": return value is NSNull
        default: return false
        }
    }

    /// `NSNumber(1) is Bool` is true in Swift, so the JSON `true` is told apart by its CoreFoundation type.
    static func isBool(_ n: NSNumber) -> Bool { CFGetTypeID(n) == CFBooleanGetTypeID() }

    static func equal(_ a: Any, _ b: Any) -> Bool {
        if let a = a as? String, let b = b as? String { return a == b }
        if a is NSNull, b is NSNull { return true }
        return false
    }
}
