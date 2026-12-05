import 'package:flutter_test/flutter_test.dart';
import 'package:aperturex/edit/retouch_patch.dart';

void main() {
  test('retouchPatchMode has remove heal clone fill', () {
    expect(RetouchMode.values, contains(RetouchMode.remove));
    expect(RetouchMode.values, contains(RetouchMode.heal));
    expect(RetouchMode.values, contains(RetouchMode.clone));
    expect(RetouchMode.values, contains(RetouchMode.fill));
  });
}
