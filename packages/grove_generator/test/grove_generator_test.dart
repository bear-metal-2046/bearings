import 'package:build/build.dart';
import 'package:grove_generator/builder.dart';
import 'package:source_gen/source_gen.dart';
import 'package:test/test.dart';

void main() {
  test('groveBuilder creates a SharedPartBuilder', () {
    final builder = groveBuilder(BuilderOptions.empty);
    expect(builder, isA<SharedPartBuilder>());
  });
}
