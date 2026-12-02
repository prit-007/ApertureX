import 'dart:io';

import 'package:aperturex/src/rust/frb_generated.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';
import 'package:flutter_test/flutter_test.dart';

/// Absolute path of the debug cdylib the Dart↔Rust bridge loads in tests.
String get rustEngineDylibPath =>
    '${Directory.current.path}/rust/target/debug/librust_lib_aperturex.so';

/// Whether the debug cdylib has been built.
bool get rustEngineAvailable => File(rustEngineDylibPath).existsSync();

/// Whether the environment demands the Rust engine be present.
///
/// CI sets `APERTUREX_REQUIRE_RUST=1`. A test that silently returns instead
/// of asserting is indistinguishable from a passing test — that is how three
/// real defects (the RAW preview extraction, the AVIF container branding and
/// the HEIC grey placeholder) survived several releases: the Dart tests that
/// cover them were skipped because `flutter test` ran before `cargo build`.
bool get rustEngineRequired =>
    Platform.environment['APERTUREX_REQUIRE_RUST'] == '1';

/// The `skip:` reason for tests that need the Rust engine.
///
/// Returns `null` when the engine is available (the test runs). When it is
/// not and the environment does not require it, the test is visibly skipped
/// rather than silently passing.
String? get rustEngineSkipReason =>
    rustEngineAvailable ? null : 'Rust engine not built (cargo build in app/rust)';

/// Initialises the flutter_rust_bridge runtime when the engine is present.
///
/// Fails the suite when [rustEngineRequired] is set and the engine is missing,
/// so CI can never green a build whose bridge tests never executed.
Future<void> initRustEngine() async {
  if (!rustEngineAvailable) {
    if (rustEngineRequired) {
      fail(
        'Rust engine missing at $rustEngineDylibPath. '
        'Run `cargo build` in app/rust before `flutter test`.',
      );
    }
    return;
  }
  try {
    await RustLib.init(
      externalLibrary: ExternalLibrary.open(rustEngineDylibPath),
      forceSameCodegenVersion: false,
    );
  } catch (e) {
    if (rustEngineRequired) {
      fail('Rust engine failed to initialise: $e');
    }
  }
}
