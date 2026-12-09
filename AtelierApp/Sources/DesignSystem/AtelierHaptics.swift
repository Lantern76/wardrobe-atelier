import AppKit

/// Force Touch trackpad micro-haptic detents for tactile physical-garment interactions on macOS.
@MainActor
public enum AtelierHaptics {
    /// Crisp alignment detent when logging `+1 Wear` on a garment or outfit.
    public static func wearLogged() {
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
    }

    /// Tactile level-change click when completing a garment or leather care task.
    public static func careTaskCompleted() {
        NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
    }

    /// Subtle generic detent when opening/closing the shared-element inspection drawer or scrubbing time.
    public static func drawerTransition() {
        NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
    }

    /// Confirmation detent when marking an incoming parcel delivered into the closet.
    public static func deliveryMarked() {
        NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
    }
}
