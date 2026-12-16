import 'package:flutter_test/flutter_test.dart';
import 'package:smartaisociety_app/theme.dart';

void main() {
  test('brand tokens match the website theme', () {
    expect(AppColors.cyan.toARGB32(), 0xFF06B6D4);
    expect(AppColors.blue.toARGB32(), 0xFF2563EB);
    expect(buildAppTheme().scaffoldBackgroundColor, AppColors.ink);
  });
}
