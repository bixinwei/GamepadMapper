/* This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0. */

pub fn radial_stick(x: f32, y: f32, deadzone: f32, linear_weight: f32) -> (f32, f32) {
    let length = x.hypot(y);
    if length <= deadzone {
        return (0.0, 0.0);
    }
    let strength = (length.min(1.0) - deadzone) / (1.0 - deadzone);
    let shaped = strength * (linear_weight + (1.0 - linear_weight) * strength);
    (x * shaped / length, y * shaped / length)
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub enum LookEvent {
    Begin((f32, f32)),
    Move((f32, f32)),
    Cancel,
}

#[derive(Default)]
pub struct Look {
    point: Option<(f32, f32)>,
    pending: (f32, f32),
    at_edge: bool,
}

const ANCHOR: (f32, f32) = (0.72, 0.49);
const MIN: (f32, f32) = (0.55, 0.23);
const MAX: (f32, f32) = (0.90, 0.75);
const MIN_MOTION: f32 = 0.002;

impl Look {
    pub fn cancel(&mut self) -> Option<LookEvent> {
        self.pending = (0.0, 0.0);
        self.at_edge = false;
        self.point.take().map(|_| LookEvent::Cancel)
    }

    /// Emit at most one event per poll so the guest sees separate touch phases.
    pub fn advance(&mut self, stick: (f32, f32), elapsed: f32) -> Option<LookEvent> {
        if stick == (0.0, 0.0) {
            return self.cancel();
        }
        let dt = elapsed.clamp(0.0, 0.033);
        self.pending.0 += stick.0 * dt * 0.56;
        self.pending.1 += stick.1 * dt * 0.72;

        if self.at_edge {
            self.at_edge = false;
            self.point = None;
            return Some(LookEvent::Cancel);
        }
        if self.pending.0.abs().max(self.pending.1.abs()) < MIN_MOTION {
            return None;
        }
        let Some(from) = self.point else {
            self.point = Some(ANCHOR);
            return Some(LookEvent::Begin(ANCHOR));
        };

        // Clip the whole vector at the first boundary. Retain its undelivered
        // portion, including the other axis, across the touch handoff.
        let fraction = |pos: f32, delta: f32, min, max| {
            if delta > 0.0 {
                (max - pos) / delta
            } else if delta < 0.0 {
                (min - pos) / delta
            } else {
                1.0
            }
        };
        let t = fraction(from.0, self.pending.0, MIN.0, MAX.0)
            .min(fraction(from.1, self.pending.1, MIN.1, MAX.1))
            .clamp(0.0, 1.0);
        let to = (
            (from.0 + self.pending.0 * t).clamp(MIN.0, MAX.0),
            (from.1 + self.pending.1 * t).clamp(MIN.1, MAX.1),
        );
        if to == from {
            self.point = None;
            return Some(LookEvent::Cancel);
        }
        self.at_edge = t < 1.0;
        self.pending.0 -= to.0 - from.0;
        self.pending.1 -= to.1 - from.1;
        self.point = Some(to);
        Some(LookEvent::Move(to))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn radial_deadzone_preserves_direction_and_full_throw() {
        assert_eq!(radial_stick(0.05, 0.06, 0.14, 0.78), (0.0, 0.0));
        let diagonal = radial_stick(0.12, 0.12, 0.14, 0.78);
        assert!(diagonal.0 > 0.0 && diagonal.0 == diagonal.1);
        let diagonal = radial_stick(1.0, -1.0, 0.14, 0.78);
        assert!((diagonal.0.hypot(diagonal.1) - 1.0).abs() < 1e-6);
        assert_eq!(radial_stick(1.0, 0.0, 0.14, 0.78), (1.0, 0.0));
        assert!(radial_stick(0.5, 0.0, 0.14, 0.78).0 < radial_stick(0.5, 0.0, 0.14, 1.0).0);
    }

    #[test]
    fn edge_handoff_delivers_diagonal_motion_after_reanchoring() {
        let mut look = Look {
            point: Some((0.895, 0.49)),
            ..Look::default()
        };
        let Some(LookEvent::Move(edge)) = look.advance((0.8, 0.6), 0.033) else {
            panic!("must reach the edge before lifting");
        };
        assert!((edge.0 - MAX.0).abs() < 1e-6);
        assert!(edge.1 > 0.49);
        assert_eq!(look.advance((0.8, 0.6), 0.0), Some(LookEvent::Cancel));
        assert_eq!(
            look.advance((0.8, 0.6), 0.0),
            Some(LookEvent::Begin(ANCHOR))
        );
        let Some(LookEvent::Move(resumed)) = look.advance((0.8, 0.6), 0.0) else {
            panic!("the carry must produce motion even without another input sample");
        };
        assert!((edge.0 - 0.895 + resumed.0 - ANCHOR.0 - 0.8 * 0.033 * 0.56).abs() < 1e-6);
        assert!((edge.1 - 0.49 + resumed.1 - ANCHOR.1 - 0.6 * 0.033 * 0.72).abs() < 1e-6);
    }

    #[test]
    fn release_discards_unapplied_motion() {
        let mut look = Look::default();
        assert_eq!(look.advance((0.1, 0.0), 0.008), None);
        assert_eq!(look.advance((0.0, 0.0), 0.008), None);
        assert_eq!(
            look.advance((1.0, 0.0), 0.02),
            Some(LookEvent::Begin(ANCHOR))
        );
        assert_eq!(look.advance((0.0, 0.0), 0.0), Some(LookEvent::Cancel));
        assert_eq!(look.advance((0.1, 0.0), 0.008), None);
    }
}
