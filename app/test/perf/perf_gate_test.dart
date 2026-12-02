import 'package:aperturex/core/perf/perf_gate.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('perfGateIsStrict', () {
    test('is strict by default', () {
      expect(perfGateIsStrict(environment: const <String, String>{}), isTrue);
    });

    test('PERF_STRICT=0 downgrades the run to report-only', () {
      expect(
        perfGateIsStrict(environment: const <String, String>{'PERF_STRICT': '0'}),
        isFalse,
      );
    });

    test('PERF_STRICT=false downgrades the run to report-only', () {
      expect(
        perfGateIsStrict(
          environment: const <String, String>{'PERF_STRICT': 'false'},
        ),
        isFalse,
      );
    });

    test('PERF_STRICT=1 keeps the gate on', () {
      expect(
        perfGateIsStrict(environment: const <String, String>{'PERF_STRICT': '1'}),
        isTrue,
      );
    });

    test('the CI variable does not silently turn the gate on or off', () {
      expect(
        perfGateIsStrict(environment: const <String, String>{'CI': 'true'}),
        isTrue,
      );
      expect(
        perfGateIsStrict(
          environment: const <String, String>{'CI': 'true', 'PERF_STRICT': '0'},
        ),
        isFalse,
      );
    });
  });
}
