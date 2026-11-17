/// 文件字节大小格式化。
class FileSizeFmt {
  FileSizeFmt._();

  /// 把字节数转成可读文本（B / KB / MB）。
  ///
  /// [bytes] <= 0 时返回 [empty]（默认空串；部分页面按语义传 `'未知大小'`）。
  static String format(int bytes, {String empty = ''}) {
    if (bytes <= 0) return empty;
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(0)} KB';
    }
    return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
  }
}
