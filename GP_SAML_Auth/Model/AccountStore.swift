import Combine
import Foundation

struct SavedAccount: Codable, Identifiable, Equatable {
    var id = UUID()
    var label: String
    var portal: String
    var email: String
}

@MainActor
final class AccountStore: ObservableObject {
    @Published var accounts: [SavedAccount] = []

    private let key = "saved_accounts"

    init() {
        load()
    }

    func add(label: String, portal: String, email: String) {
        let account = SavedAccount(label: label, portal: portal, email: email)
        accounts.append(account)
        save()
    }

    func remove(_ account: SavedAccount) {
        accounts.removeAll { $0.id == account.id }
        save()
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(accounts) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: key),
              let decoded = try? JSONDecoder().decode([SavedAccount].self, from: data) else { return }
        accounts = decoded
    }
}
