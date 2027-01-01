use sim_core::TimeUs;

pub fn crate_ready() -> TimeUs {
    0
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn smoke() {
        assert_eq!(crate_ready(), 0);
    }
}
