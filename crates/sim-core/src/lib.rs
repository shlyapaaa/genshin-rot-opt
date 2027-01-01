pub type TimeUs = u64;

/// Округляет временную метку вверх до ближайшего кадра для заданного FPS.
pub fn snap_to_frame(time_us: TimeUs, target_fps: u32) -> TimeUs {
    if target_fps == 0 {
        return time_us;
    }
    let frame_us = ((1_000_000.0 / f64::from(target_fps)).round() as u64).max(1);
    time_us.div_ceil(frame_us) * frame_us
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn snaps_correctly_at_60_fps() {
        // 1 кадр при 60 FPS = 16_667 мкс
        assert_eq!(snap_to_frame(0, 60), 0);
        assert_eq!(snap_to_frame(16_667, 60), 16_667);
        assert_eq!(snap_to_frame(16_668, 60), 33_334);
    }

    #[test]
    fn snaps_correctly_at_120_fps() {
        // 1 кадр при 120 FPS = 8_333 мкс
        assert_eq!(snap_to_frame(10_000, 120), 16_666);
    }
}
