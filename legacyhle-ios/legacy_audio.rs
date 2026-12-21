// SPDX-License-Identifier: MPL-2.0
//! Resolve unspecified CoreAudio stream rates before submitting PCM to OpenAL.
/// Prefer the guest's explicit format over auxiliary and hardware rates.
/// CoreAudio can report 0 for an unspecified rate; OpenAL rejects 0 Hz.
pub(crate) fn effective_rate(candidates: &[f64]) -> f64 {
    candidates.iter().copied()
        .find(|rate| rate.is_finite() && *rate >= 1.0 && *rate <= 384_000.0)
        .unwrap_or(44_100.0)
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn unspecified_rate_prefers_explicit_format_or_hardware() {
        assert_eq!(effective_rate(&[0.0, 22_050.0, 48_000.0]), 22_050.0);
        assert_eq!(effective_rate(&[0.0, 0.0, 48_000.0]), 48_000.0);
        assert_eq!(effective_rate(&[0.0, 0.0]), 44_100.0);
    }
    #[test]
    fn preserves_valid_rates_and_rejects_invalid_rates() {
        assert_eq!(effective_rate(&[32_000.0, 48_000.0]), 32_000.0);
        assert_eq!(effective_rate(&[f64::NAN, f64::INFINITY, -1.0, 0.1, 1e12, 44_100.0]), 44_100.0);
    }
}
