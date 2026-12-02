import 'dart:io';

/// Decides whether the on-device perf harness enforces its frame budget.
///
/// The harness exists to catch a regression on the *pinned* device, so the
/// 60 fps gate is enforced by default. A gate that is silently off in the
/// default invocation is not a gate: it prints a number nobody compares.
///
/// Set `PERF_STRICT=0` (or `false`) to downgrade the run to report-only —
/// useful when profiling on a device that is not the pinned one.
///
/// The `CI` environment variable is deliberately **not** consulted: CI hosts
/// and emulators are not the pinned device, so their frame timings say
/// nothing about the target hardware.
bool perfGateIsStrict({Map<String, String>? environment}) {
  final env = environment ?? Platform.environment;
  final raw = env['PERF_STRICT'];
  if (raw == null || raw.trim().isEmpty) return true;
  final value = raw.trim().toLowerCase();
  return value != '0' && value != 'false' && value != 'no';
}
