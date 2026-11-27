import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/widgets/app_scanner.dart';

void main() {
  group('AppScannerView.computeZoomUi', () {
    test('放大与缩小对称：从 1.0 单次捏合可归零到 0.0', () {
      expect(AppScannerView.computeZoomUi(0.0, 2.0), closeTo(0.85, 0.001));
      expect(AppScannerView.computeZoomUi(0.85, 0.5), closeTo(0.0, 0.001));
      expect(AppScannerView.computeZoomUi(1.0, 0.4), 0.0);
    });

    test('结果始终钳制在 [0.0, 1.0]，非法 scale 安全兜底', () {
      expect(AppScannerView.computeZoomUi(0.5, 10.0), 1.0);
      expect(AppScannerView.computeZoomUi(0.5, 0.01), 0.0);
      expect(AppScannerView.computeZoomUi(0.4, 0.0), 0.4);
      expect(AppScannerView.computeZoomUi(0.4, -1.0), 0.4);
      expect(AppScannerView.computeZoomUi(0.4, double.nan), 0.4);
    });
  });
}
