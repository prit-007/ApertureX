import 'dart:convert' show utf8;
import 'dart:typed_data';

import 'package:aperturex/color/imported_lut.dart';
import 'package:aperturex/engine/engine.dart';
import 'package:aperturex/src/rust/api/advanced.dart' as rust_advanced;
import 'package:aperturex/ui/common/camera_profile_import_sheet.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/rust_engine.dart';

void main() {
  test(
    'AxEngine.parseCubeLut and parseDcpProfile parse valid files and reject invalid bytes',
    () async {
      await initRustEngine();
      final cube = StringBuffer('LUT_3D_SIZE 2\n');
      for (var b = 0; b < 2; b++) {
        for (var g = 0; g < 2; g++) {
          for (var r = 0; r < 2; r++) {
            cube.writeln('$r.0 $g.0 $b.0');
          }
        }
      }
      final parsedCube = await AxEngine.parseCubeLut(cube.toString());
      expect(parsedCube.size, 2);
      expect(parsedCube.rgbTriples.length, 24);
      await expectLater(AxEngine.parseCubeLut('bad cube'), throwsA(anything));

      final dcpBytes = Uint8List.fromList([0x49, 0x49, 42, 0, 8, 0, 0, 0]);
      final parsedDcp = await AxEngine.parseDcpProfile(dcpBytes);
      expect(parsedDcp.name, isNotEmpty);
      expect(parsedDcp.colorMatrix.length, 9);
      await expectLater(
        AxEngine.parseDcpProfile(Uint8List.fromList([1, 2, 3])),
        throwsA(anything),
      );
    },
    skip: rustEngineSkipReason,
  );

  testWidgets('CameraProfileImportSheet imports .cube and .dcp and surfaces errors', (
    tester,
  ) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    var mode = 'cube';
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(
            body: CameraProfileImportSheet(
              pickFile: () async {
                if (mode == 'cube') {
                  return (
                    name: 'film.cube',
                    bytes: Uint8List.fromList(utf8.encode('LUT_3D_SIZE 2\n0 0 0\n')),
                  );
                }
                if (mode == 'dcp') {
                  return (
                    name: 'canon.dcp',
                    bytes: Uint8List.fromList([0x49, 0x49, 42, 0, 8, 0, 0, 0]),
                  );
                }
                return (
                  name: 'broken.dcp',
                  bytes: Uint8List.fromList([0, 0, 0]),
                );
              },
              parseCube: (_) async => rust_advanced.ParsedCubeLut(
                size: 2,
                rgbTriples: Float32List(24),
              ),
              parseDcp: (bytes) async {
                if (bytes.length < 4) throw const FormatException('invalid DCP');
                return rust_advanced.ParsedDcpProfile(
                  name: 'Canon R5 Standard',
                  colorMatrix: Float32List.fromList(List.filled(9, 1.0)),
                );
              },
            ),
          ),
        ),
      ),
    );

    // Import .cube
    await tester.tap(find.byKey(const Key('camera-profile-import-btn')));
    await tester.pumpAndSettle();
    expect(container.read(importedCameraProfileProvider)?.kind, 'cube');
    expect(container.read(importedLutProvider)?.size, 2);
    expect(find.byKey(const Key('camera-profile-active')), findsOneWidget);

    // Import .dcp
    mode = 'dcp';
    await tester.tap(find.byKey(const Key('camera-profile-import-btn')));
    await tester.pumpAndSettle();
    expect(container.read(importedCameraProfileProvider)?.name, 'Canon R5 Standard');

    // Invalid bytes show error
    mode = 'bad';
    await tester.tap(find.byKey(const Key('camera-profile-import-btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('camera-profile-error')), findsOneWidget);
  });
}
