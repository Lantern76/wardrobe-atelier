import SwiftUI

// MARK: - AnalyticsDashboardView -> v3.0 AtelierArchiveView Bridge

public struct AnalyticsDashboardView: View {
    @ObservedObject public var store: AtelierStore

    public init(store: AtelierStore) {
        self.store = store
    }

    public var body: some View {
        AtelierArchiveView(store: store)
    }
}
