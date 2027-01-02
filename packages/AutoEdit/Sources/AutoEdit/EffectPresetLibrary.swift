import Foundation
import TimelineCore

/// Query and application surface for built-in effect presets. Pure lookups
/// return presets unchanged; `apply` always returns bounded effects that pass
/// `ClipEffect.isValid`, ready to hand to `set_clip_effects` or `Clip`.
public enum EffectPresetLibrary {
    public static let defaultPresetID = "cinematic"
    public static let builtIn: [EffectPreset] = EffectPresetCatalog.builtIn

    public static var defaultPreset: EffectPreset {
        builtIn.first { $0.id == defaultPresetID } ?? builtIn[0]
    }

    public static var categories: [EffectPresetCategory] {
        EffectPresetCategory.allCases
    }

    public static func all() -> [EffectPreset] {
        builtIn
    }

    public static func category(_ category: EffectPresetCategory) -> [EffectPreset] {
        builtIn.filter { $0.category == category }
    }

    /// Case-insensitive id lookup; surrounding whitespace is ignored.
    public static func preset(id: String) -> EffectPreset? {
        let normalized = id.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalized.isEmpty else {
            return nil
        }
        return builtIn.first { $0.id.lowercased() == normalized }
    }

    /// Matches preset id, name, category, or any contained effect kind. An
    /// empty or whitespace-only query returns the full catalog.
    public static func search(_ query: String) -> [EffectPreset] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !needle.isEmpty else {
            return builtIn
        }
        return builtIn.filter { preset in
            preset.id.lowercased().contains(needle)
                || preset.name.lowercased().contains(needle)
                || preset.category.rawValue.contains(needle)
                || preset.category.displayName.lowercased().contains(needle)
                || preset.effects.contains { $0.kind.rawValue.contains(needle) }
        }
    }

    /// Applies partial overrides to a preset's effects and clamps every
    /// parameter back into the range `ClipEffect` accepts. Overrides run in
    /// order; an override with a nil `kind` targets every effect.
    public static func apply(
        _ preset: EffectPreset,
        overrides: [EffectPresetOverride] = []
    ) -> [ClipEffect] {
        let base = Array(preset.effects.prefix(EffectPreset.maxEffects))
        guard !overrides.isEmpty else {
            return base
        }
        return base.map { effect in
            var amount = effect.amount
            var intensity = effect.intensity
            var angle = effect.angle
            var seed = effect.seed
            for override in overrides where override.kind == nil || override.kind == effect.kind {
                if let value = override.amount {
                    amount = value
                }
                if let value = override.intensity {
                    intensity = value
                }
                if let value = override.angle {
                    angle = value
                }
                if let value = override.seed {
                    seed = value
                }
            }
            let clamped = try? ClipEffect(
                id: effect.id,
                kind: effect.kind,
                amount: clamp(amount, to: effect.kind.amountRange, fallback: effect.amount),
                intensity: clamp(intensity, to: 0...4, fallback: effect.intensity),
                angle: clamp(angle, to: 0...360, fallback: effect.angle),
                seed: min(max(seed, 0), 100_000)
            )
            return clamped ?? effect
        }
    }

    /// Applies a preset by id; unknown ids fall back to `defaultPreset` so
    /// callers never receive an empty effect chain by accident.
    public static func apply(
        id: String,
        overrides: [EffectPresetOverride] = []
    ) -> [ClipEffect] {
        apply(preset(id: id) ?? defaultPreset, overrides: overrides)
    }

    private static func clamp(
        _ value: Double,
        to range: ClosedRange<Double>,
        fallback: Double
    ) -> Double {
        guard value.isFinite else {
            return fallback
        }
        return min(max(value, range.lowerBound), range.upperBound)
    }
}
