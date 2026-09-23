import Foundation

protocol PreferencesBacking: AnyObject {
    func register(defaults: [String: Any])
    func bool(forKey key: String) -> Bool
    func integer(forKey key: String) -> Int
    func double(forKey key: String) -> Double
    func data(forKey key: String) -> Data?
    func set(_ value: Any?, forKey key: String)
    func removeObject(forKey key: String)
}

@MainActor
protocol LoginItemManaging: AnyObject {
    var statusText: String { get }
    func setEnabled(_ enabled: Bool) throws
}
