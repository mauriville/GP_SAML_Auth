import SwiftUI

struct AccountSidebar: View {
    @ObservedObject var store: AccountStore
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            Button {
                store.selectedID = nil
                model.portal = ""
                model.samlUsername = ""
            } label: {
                Label("New Account", systemImage: "plus")
            }
            .padding(8)
            .buttonStyle(.bordered)

            if store.accounts.isEmpty {
                ContentUnavailableView(
                    "No Accounts",
                    systemImage: "person.crop.rectangle.stack",
                    description: Text("Save a portal and email from the main form to see it here.")
                )
            } else {
                List(selection: Binding(
                    get: { store.selectedID },
                    set: { id in
                        store.selectedID = id
                        if let account = store.accounts.first(where: { $0.id == id }) {
                            model.apply(account: account)
                        }
                    }
                )) {
                    ForEach(store.accounts) { account in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(account.label)
                                .font(.headline)
                            Text(account.portal)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            if !account.email.isEmpty {
                                Text(account.email)
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                            }
                        }
                        .padding(.vertical, 2)
                        .contextMenu {
                            Button("Delete", role: .destructive) {
                                store.remove(account)
                            }
                        }
                    }
                }
            }
        }
        .navigationSplitViewColumnWidth(min: 180, ideal: 200)
    }
}
