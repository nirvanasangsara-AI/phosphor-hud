import Foundation
import Security

struct SyncStore {
    private let group = Bundle.main.object(forInfoDictionaryKey: "PhosphorAppGroup") as? String ?? ""

    private var keychainQuery: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccessGroup as String: group,
            kSecAttrService as String: "Phosphor Phone Sync",
            kSecAttrAccount as String: "desktop",
        ]
    }

    func pairing() throws -> DesktopPairing? {
        var query = keychainQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = item as? Data,
              let pairing = try? JSONDecoder().decode(DesktopPairing.self, from: data) else {
            throw SyncError.storage
        }
        return pairing
    }

    func setPairing(_ pairing: DesktopPairing) throws {
        let previous = try self.pairing()
        let data = try JSONEncoder().encode(pairing)
        let values = [kSecValueData as String: data]
        var status = SecItemUpdate(keychainQuery as CFDictionary, values as CFDictionary)
        if status == errSecItemNotFound {
            var item = keychainQuery
            item[kSecValueData as String] = data
            item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            status = SecItemAdd(item as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw SyncError.storage }
        if let previous, previous.id != pairing.id { removeSnapshot(for: previous) }
    }

    func forget() throws {
        let previous = try pairing()
        let status = SecItemDelete(keychainQuery as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw SyncError.storage }
        if let previous { removeSnapshot(for: previous) }
    }

    func snapshot(for pairing: DesktopPairing) -> PhoneSnapshot? {
        guard let file = snapshotFile(for: pairing), let data = try? Data(contentsOf: file) else { return nil }
        return try? JSONDecoder().decode(PhoneSnapshot.self, from: data)
    }

    func save(_ snapshot: PhoneSnapshot, for pairing: DesktopPairing) throws {
        guard let file = snapshotFile(for: pairing) else { throw SyncError.storage }
        guard try self.pairing()?.id == pairing.id else { return }
        do {
            try JSONEncoder().encode(snapshot).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            if try self.pairing()?.id != pairing.id { removeSnapshot(for: pairing) }
        } catch {
            throw SyncError.storage
        }
    }

    private func snapshotFile(for pairing: DesktopPairing) -> URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)?
            .appendingPathComponent("snapshot-\(pairing.id.uuidString).json")
    }

    private func removeSnapshot(for pairing: DesktopPairing) {
        if let file = snapshotFile(for: pairing) { try? FileManager.default.removeItem(at: file) }
    }
}
