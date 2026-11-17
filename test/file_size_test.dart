import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/data/file_size.dart';

void main() {
  test('FileSizeFmt.format 按字节/KB/MB 格式化并支持空值文案', () {
    expect(FileSizeFmt.format(0), '');
    expect(FileSizeFmt.format(-10, empty: '未知大小'), '未知大小');
    expect(FileSizeFmt.format(512), '512 B');
    expect(FileSizeFmt.format(2048), '2 KB');
    expect(FileSizeFmt.format(1536 * 1024), '1.5 MB');
  });
}
