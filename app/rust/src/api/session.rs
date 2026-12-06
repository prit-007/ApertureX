//! Bridge re-exports for [`crate::session`] and memory-budget telemetry (Gaps D4, D5).

/// Resident store memory telemetry for the Settings / Diagnostics UI.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct MemoryStats {
    pub used_bytes: u64,
    pub budget_bytes: u64,
    pub resident_count: u32,
}

/// Returns current resident preview memory usage and configured budget.
pub fn session_memory_stats() -> MemoryStats {
    let (used, budget, count) = crate::preview::memory_stats();
    MemoryStats {
        used_bytes: used as u64,
        budget_bytes: budget as u64,
        resident_count: count as u32,
    }
}

/// Updates the resident store memory budget (MB), enforcing eviction immediately.
pub fn session_set_memory_budget(megabytes: u32) -> u32 {
    crate::session::set_memory_budget(megabytes)
}

/// Returns the active photo handle in the engine session, if any.
pub fn session_active_photo() -> Option<u64> {
    crate::session::lock_session().active_photo
}
