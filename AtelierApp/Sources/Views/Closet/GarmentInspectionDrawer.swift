import SwiftUI
#if canImport(AtelierCore)
import AtelierCore
#endif

/// Thin backward-compatible forwarding wrapper routing all v2.0/v3.0 inspection call sites
/// directly to the full-stage 3-chapter Z-axis `SpatialGarmentDossierView`.
public struct GarmentInspectionDrawer: View {
    @ObservedObject public var store: AtelierStore
    public let item: ItemRecord
    public let morphNamespace: Namespace.ID

    public init(store: AtelierStore, item: ItemRecord, morphNamespace: Namespace.ID) {
        self.store = store
        self.item = item
        self.morphNamespace = morphNamespace
    }

    public var body: some View {
        SpatialGarmentDossierView(
            store: store,
            item: item,
            morphNamespace: morphNamespace
        )
    }
}
