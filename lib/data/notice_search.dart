import 'dart:math' as math;
import 'dart:typed_data';

import 'models.dart';

/// 搜索过滤条件。null 表示不限制。
class SearchFilter {
  const SearchFilter({this.kind, this.dept, this.since});

  final String? kind;
  final String? dept;
  final DateTime? since;

  bool matches(Notice notice) {
    if (kind != null && kind!.isNotEmpty && notice.kind != kind) {
      return false;
    }
    if (dept != null && dept!.isNotEmpty && notice.dept != dept) {
      return false;
    }
    final since = this.since;
    if (since != null) {
      final at = notice.publishedAt;
      if (at == null || at.isBefore(since)) {
        return false;
      }
    }
    return true;
  }
}

/// 一条搜索结果。
class SearchHit {
  const SearchHit({
    required this.notice,
    required this.score,
    required this.terms,
  });

  final Notice notice;
  final double score;

  /// 用来在标题里做高亮的原始查询词（越长越靠前）。
  final List<String> terms;
}

/// 通知搜索：倒排索引 + BM25 + 校园同义词 + 覆盖率门槛。
///
/// 不依赖服务端，也不“训练模型”。7k 多条标题在手机上建一次索引就够了。
class NoticeSearchIndex {
  NoticeSearchIndex._({
    required this._notices,
    required this._postings,
    required this._docNorm,
    required this._normalizedTitles,
    required this._looseTitles,
  }) : _seenEpoch = Int32List(_notices.length),
       _docScores = Float64List(_notices.length),
       _docCovered = Int32List(_notices.length),
       _docSynMatched = Int8List(_notices.length);

  final List<Notice> _notices;
  final Map<String, Uint32List> _postings;
  final Float64List _docNorm;
  final List<String> _normalizedTitles;
  final List<String> _looseTitles;

  // 单次搜索内复用的按文档暂存缓冲（仅同步调用，通过 _epoch 递增零成本重置）。
  final Int32List _seenEpoch;
  final Float64List _docScores;
  final Int32List _docCovered;
  final Int8List _docSynMatched;
  int _epoch = 0;
  final List<int> _candidates = <int>[];

  static const double _k1 = 1.2;
  static const double _b = 0.75;

  /// 同义词只在查询侧生效：原词权重 1.0，同义词 0.35。
  static const Map<String, List<String>> _synonyms = <String, List<String>>{
    '放假': <String>['寒假', '暑假', '校历'],
    '寒假': <String>['放假', '校历'],
    '暑假': <String>['放假', '校历'],
    '四六级': <String>['四级', '六级', 'cet'],
    '四级': <String>['四六级'],
    '六级': <String>['四六级'],
    '补考': <String>['缓考'],
    '缓考': <String>['补考'],
    '奖学金': <String>['助学金', '评奖', '公示'],
    '助学金': <String>['奖学金', '资助'],
    '转专业': <String>['转专业考核'],
    '选课': <String>['退改选', '补选'],
    '推免': <String>['保研', '免试'],
    '保研': <String>['推免'],
    '考试': <String>['考务', '监考', '巡考'],
    '期末': <String>['期末考试'],
    '培养计划': <String>['教学计划'],
    '校历': <String>['教学日历'],
    '医保': <String>['医疗保险'],
    '体测': <String>['体质测试'],
    '军训': <String>['军事训练'],
    '校园卡': <String>['一卡通'],
    '空教室': <String>['空闲教室'],
    '电费': <String>['水电', '缴费'],
    '成绩': <String>['绩点', '成绩单'],
    '成绩单': <String>['学业证明', '在读证明'],
    '在读证明': <String>['学业证明'],
    '食堂': <String>['餐饮', '餐厅'],
    '校车': <String>['班车', '通勤'],
    '学生证': <String>['补办学生证'],
  };

  /// 问句里的填充词，查询侧去掉；标题里保留也没关系。
  static const List<String> _stopPhrases = <String>[
    '什么时候',
    '什么时间',
    '几点钟',
    '几点',
    '哪天',
    '怎么样',
    '怎么',
    '如何',
    '怎样',
    '哪些',
    '哪个',
    '多少',
    '请问',
    '想问',
    '想知道',
    '告诉我',
    '一下',
    '可以',
    '需要',
    '是否',
    '开始',
    '结束',
    '时间',
    '日期',
    '多久',
    '现在',
    '今年',
    '明年',
    '这学期',
    '本学期',
    '关于',
    '麻烦',
    '帮忙',
    '帮我',
    '吗',
    '呢',
    '啊',
    '呀',
    '吧',
  ];

  static const Map<String, double> _kindBoost = <String, double>{
    '竞赛': 0.6,
    '教学': 0.5,
    '通知': 0.45,
    '讲座': 0.3,
    '学工': 0.25,
    '就业': 0.25,
    '科研': 0.1,
    '招生': 0.1,
    '新闻': -0.4,
    '党群': -0.6,
  };

  /// 标题里的“文体词”。用户搜“暑假放假安排”时，
  /// 带“安排”的通知应该比只带“暑假”的短讯更相关。
  static const List<String> _typeWords = <String>[
    '安排',
    '方案',
    '通知',
    '公示',
    '名单',
    '办法',
    '指南',
    '规定',
    '细则',
    '计划',
    '报名',
    '结果',
    '公告',
    '要求',
  ];

  /// 查询分词用的校园词典。
  ///
  /// 只用于“把一句话切成几个概念”，不参与建索引；索引那边仍然是
  /// bigram，所以词典没收录的新词也能靠 bigram 搜到。
  static final Set<String> _dictionary = <String>{
    ..._synonyms.keys,
    for (final values in _synonyms.values) ...values,
    '通知',
    '公告',
    '公示',
    '名单',
    '安排',
    '方案',
    '办法',
    '指南',
    '规定',
    '细则',
    '考试',
    '报名',
    '成绩',
    '选课',
    '退改选',
    '补选',
    '重修',
    '缓考',
    '补考',
    '监考',
    '巡考',
    '期末',
    '期中',
    '期末考试',
    '寒假',
    '暑假',
    '放假',
    '校历',
    '教学日历',
    '转专业',
    '推免',
    '保研',
    '免试',
    '奖学金',
    '助学金',
    '评奖',
    '资助',
    '培养计划',
    '教学计划',
    '学分',
    '绩点',
    '排名',
    '学籍',
    '毕业',
    '学位',
    '论文',
    '答辩',
    '实习',
    '就业',
    '招聘',
    '宣讲',
    '竞赛',
    '大创',
    '创新创业',
    '讲座',
    '报告',
    '论坛',
    '食堂',
    '宿舍',
    '公寓',
    '校园卡',
    '一卡通',
    '水电',
    '电费',
    '缴费',
    '医保',
    '医疗',
    '体测',
    '体质',
    '军训',
    '军事训练',
    '校车',
    '班车',
    '通勤',
    '图书馆',
    '档案馆',
    '成绩单',
    '在读证明',
    '学业证明',
    '学生证',
    '补办学生证',
    '补办',
    '教室',
    '空教室',
    '智慧教室',
    '录取',
    '招生',
    '研究生',
    '本科',
    '硕士',
    '博士',
    '国际交流',
    '留学',
    '签证',
    '户籍',
    '户口',
    '档案',
    '社团',
    '志愿',
    '献血',
    '体检',
    '疫苗',
    '消防',
    '安全',
    '实验室',
    '采购',
    '招标',
    '比价',
    '询价',
    '项目',
    '申报',
    '科研',
    '基金',
    '成果',
    '会议',
    '培训',
    '教学',
    '教务',
    '学工',
    '团委',
    '党委',
    '宣传',
    '统战',
    '工会',
    '校友',
    '基金会',
    '信息公开',
    '规章制度',
    '上海理工大学',
    '上理',
    '全校',
    '车辆',
  };

  static final RegExp _brackets = RegExp(r'[（(【\[][^）)】\]]*[）)】\]]');

  static final Map<String, List<String>> _normalizedSynonyms =
      <String, List<String>>{
        for (final entry in _synonyms.entries)
          entry.key: <String>[
            for (final synonym in entry.value) normalize(synonym),
          ],
      };

  static final Map<String, List<String>> _synonymTokens =
      <String, List<String>>{
        for (final entry in _normalizedSynonyms.entries)
          entry.key: <String>[
            for (final synonym in entry.value) ...tokenize(synonym),
          ],
      };

  static bool _hasBracket(String text) {
    for (var i = 0; i < text.length; i++) {
      final c = text.codeUnitAt(i);
      if (c == 0x28 /* ( */ ||
          c == 0x5B /* [ */ ||
          c == 0xFF08 /* （ */ ||
          c == 0x3010 /* 【 */ ) {
        return true;
      }
    }
    return false;
  }

  static bool _isAsciiAlnum(int code) =>
      (code >= 0x30 && code <= 0x39) || (code >= 0x61 && code <= 0x7A);

  static bool _isCjk(int code) => code >= 0x4E00 && code <= 0x9FFF;

  static bool _isPureCjk(String text) {
    if (text.isEmpty) return false;
    for (var i = 0; i < text.length; i++) {
      if (!_isCjk(text.codeUnitAt(i))) return false;
    }
    return true;
  }

  /// 把标题/查询归一化成只含中文 + 小写英文 + 数字的串。
  ///
  /// 这样“四、六级”和“四六级”能对上；“关于2026年寒假安排的通知”
  /// 去标点后也更容易做整句匹配。
  static String normalize(String input, {bool dropBrackets = false}) {
    var text = input;
    if (dropBrackets && _hasBracket(text)) {
      text = text.replaceAll(_brackets, '');
    }
    final len = text.length;
    if (len == 0) return '';
    final out = Uint16List(len);
    var write = 0;
    for (var i = 0; i < len; i++) {
      var code = text.codeUnitAt(i);
      // 全角 ASCII -> 半角
      if (code >= 0xFF01 && code <= 0xFF5E) {
        code -= 0xFEE0;
      } else if (code == 0x3000) {
        code = 0x20;
      }
      // 大写 -> 小写
      if (code >= 0x41 && code <= 0x5A) {
        code += 0x20;
      }
      if (_isAsciiAlnum(code) || _isCjk(code)) {
        out[write++] = code;
      }
    }
    return String.fromCharCodes(out, 0, write);
  }

  /// 中文没有空格：这里用 bigram 切（“奖学金” -> 奖学 / 学金），
  /// 再补上整段短词。这样不需要 jieba，也能匹配大部分校园词。
  static List<String> tokenize(String normalized) {
    final out = <String>[];
    final length = normalized.length;
    var i = 0;
    while (i < length) {
      final code = normalized.codeUnitAt(i);
      if (_isAsciiAlnum(code)) {
        var j = i + 1;
        while (j < length && _isAsciiAlnum(normalized.codeUnitAt(j))) {
          j++;
        }
        out.add(normalized.substring(i, j));
        i = j;
      } else if (_isCjk(code)) {
        var j = i + 1;
        while (j < length && _isCjk(normalized.codeUnitAt(j))) {
          j++;
        }
        final runLen = j - i;
        if (runLen <= 8) {
          out.add(normalized.substring(i, j));
        }
        if (runLen == 1) {
          out.add(normalized.substring(i, j));
        } else {
          for (var k = i; k + 1 < j; k++) {
            out.add(normalized.substring(k, k + 2));
          }
        }
        i = j;
      } else {
        i++;
      }
    }
    return out;
  }

  /// 建索引专用：直接把切词写进去重集合，避免 RegExp 与临时列表分配。
  static void _collectTokens(String normalized, Set<String> out) {
    final length = normalized.length;
    var i = 0;
    while (i < length) {
      final code = normalized.codeUnitAt(i);
      if (_isAsciiAlnum(code)) {
        var j = i + 1;
        while (j < length && _isAsciiAlnum(normalized.codeUnitAt(j))) {
          j++;
        }
        out.add(normalized.substring(i, j));
        i = j;
      } else if (_isCjk(code)) {
        var j = i + 1;
        while (j < length && _isCjk(normalized.codeUnitAt(j))) {
          j++;
        }
        final runLen = j - i;
        if (runLen <= 8) {
          out.add(normalized.substring(i, j));
        }
        if (runLen > 1) {
          for (var k = i; k + 1 < j; k++) {
            out.add(normalized.substring(k, k + 2));
          }
        }
        i = j;
      } else {
        i++;
      }
    }
  }

  static String _cleanQuery(String normalized) {
    var core = normalized;
    for (final phrase in _stopPhrases) {
      core = core.replaceAll(phrase, '');
    }
    return core.isEmpty ? normalized : core;
  }

  /// 用校园词典把查询切成“概念”。
  ///
  /// 这一步只用于判断“这句 query 的核心词是什么”，
  /// 比如“暑假放假安排”切成 暑假 / 放假 / 安排，
  /// 后面挑最稀有的“暑假”当锚点，避免被“放假安排”带偏。
  static List<String> _segment(String text) {
    final out = <String>[];
    var i = 0;
    while (i < text.length) {
      String? found;
      final maxLen = math.min(8, text.length - i);
      for (var len = maxLen; len >= 2; len--) {
        final sub = text.substring(i, i + len);
        if (_dictionary.contains(sub)) {
          found = sub;
          break;
        }
      }
      if (found != null) {
        out.add(found);
        i += found.length;
        continue;
      }
      final code = text.codeUnitAt(i);
      if (code < 0x80) {
        var j = i;
        while (j < text.length && text.codeUnitAt(j) < 0x80) {
          j++;
        }
        out.add(text.substring(i, j));
        i = j;
      } else {
        // 词典没收录的字直接跳过，不硬切。
        i++;
      }
    }
    return out;
  }

  /// 上一次建好的索引。同一份通知列表（identical）反复打开搜索页时直接复用。
  static NoticeSearchIndex? _cached;
  static List<Notice>? _cachedSource;

  /// 取索引：同一份通知列表只构建一次。
  static NoticeSearchIndex forNotices(List<Notice> notices) {
    final cached = _cached;
    if (cached != null && identical(_cachedSource, notices)) {
      return cached;
    }
    final index = build(notices);
    _cachedSource = notices;
    _cached = index;
    return index;
  }

  /// 清掉缓存（例如退出登录时）。
  static void clearCache() {
    _cached = null;
    _cachedSource = null;
  }

  static NoticeSearchIndex build(List<Notice> notices) {
    final count = notices.length;
    final postingsBuilder = <String, List<int>>{};
    final docLengths = Int32List(count);
    final normalizedTitles = List<String>.filled(count, '', growable: false);
    final looseTitles = List<String>.filled(count, '', growable: false);
    final seen = <String>{};
    var totalLength = 0;

    for (var i = 0; i < count; i++) {
      final rawTitle = notices[i].title;
      final full = normalize(rawTitle);
      final String loose;
      if (!_hasBracket(rawTitle)) {
        loose = full;
      } else {
        final candidate = normalize(rawTitle, dropBrackets: true);
        loose = candidate == full ? full : candidate;
      }
      normalizedTitles[i] = full;
      looseTitles[i] = loose;

      seen.clear();
      _collectTokens(full, seen);
      if (!identical(full, loose)) {
        _collectTokens(loose, seen);
      }
      final docLen = seen.length;
      docLengths[i] = docLen;
      totalLength += docLen;
      for (final token in seen) {
        (postingsBuilder[token] ??= <int>[]).add(i);
      }
    }

    final avgdl = count == 0 ? 0.0 : totalLength / count;
    final denomAvg = avgdl <= 0 ? 1.0 : avgdl;
    final docNorm = Float64List(count);
    for (var i = 0; i < count; i++) {
      docNorm[i] =
          (_k1 + 1) / (1 + _k1 * (1 - _b + _b * docLengths[i] / denomAvg));
    }
    final postings = <String, Uint32List>{
      for (final entry in postingsBuilder.entries)
        entry.key: Uint32List.fromList(entry.value),
    };

    return NoticeSearchIndex._(
      notices: notices,
      postings: postings,
      docNorm: docNorm,
      normalizedTitles: normalizedTitles,
      looseTitles: looseTitles,
    );
  }

  static bool _binaryContains(Uint32List sorted, int target) {
    var low = 0;
    var high = sorted.length - 1;
    while (low <= high) {
      final mid = (low + high) >> 1;
      final value = sorted[mid];
      if (value == target) return true;
      if (value < target) {
        low = mid + 1;
      } else {
        high = mid - 1;
      }
    }
    return false;
  }

  bool _titleHasAnchor(int docId, String anchorValue, int anchorDf) {
    final titleFull = _normalizedTitles[docId];
    final titleLoose = _looseTitles[docId];
    final hasAnchorText =
        titleFull.contains(anchorValue) ||
        (!identical(titleFull, titleLoose) && titleLoose.contains(anchorValue));
    if (!hasAnchorText) return false;
    if (anchorDf > 200) return true;
    // 稀有词可能是更长词的一部分（“校车” vs “全校车辆”），
    // 只在候选很少时才做一次词典切分，避免建索引时切 7000 条。
    final fullSegments = _segment(titleFull);
    for (final segment in fullSegments) {
      if (segment == anchorValue ||
          segment.startsWith(anchorValue) ||
          segment.endsWith(anchorValue)) {
        return true;
      }
    }
    if (!identical(titleFull, titleLoose)) {
      for (final segment in _segment(titleLoose)) {
        if (segment == anchorValue ||
            segment.startsWith(anchorValue) ||
            segment.endsWith(anchorValue)) {
          return true;
        }
      }
    }
    return false;
  }

  int _nextEpoch() {
    if (_epoch >= 0x7FFFFFF0) {
      _seenEpoch.fillRange(0, _seenEpoch.length, 0);
      _epoch = 0;
    }
    return ++_epoch;
  }

  List<SearchHit> search(
    String raw, {
    SearchFilter? filter,
    String? college,
    int limit = 40,
  }) {
    final query = _buildQuery(raw);
    if (query.terms.isEmpty || _notices.isEmpty) {
      return const <SearchHit>[];
    }

    // 词典切出来的概念里，挑“最稀有且真的出现过”的一个当锚点。
    // 如果所有概念都没出现过，就留一个当兜底（通常会返回空，
    // 比如“空教室”“学生证”这种库里没有的词）。
    String? anchor;
    String? missingAnchor;
    var anchorDf = 1 << 30;
    for (final segment in query.segments) {
      final df = _postings[segment]?.length ?? 0;
      if (df > 0 && df < anchorDf) {
        anchorDf = df;
        anchor = segment;
      } else if (df == 0 && missingAnchor == null) {
        missingAnchor = segment;
      }
    }
    anchor ??= missingAnchor;

    final epoch = _nextEpoch();
    _candidates.clear();
    final n = _notices.length.toDouble();

    // 当存在确定且无同义词兜底的纯中文锚点时，先用锚点的 bigram 倒排交集锁住极小候选集，
    // 避免再遍历“通知 / 安排”这类高频词的数千条记录。
    final canNarrowByAnchor =
        anchor != null &&
        _isPureCjk(anchor) &&
        anchor.length >= 2 &&
        !(query.segments.length == 1 &&
            _normalizedSynonyms.containsKey(anchor));

    var anchorAlreadyChecked = false;
    if (canNarrowByAnchor) {
      final anchorLists = <Uint32List>[];
      var shortestIdx = 0;
      var shortestLen = 0x7fffffff;
      for (var k = 0; k + 1 < anchor.length; k++) {
        final list = _postings[anchor.substring(k, k + 2)];
        if (list == null || list.isEmpty) {
          return const <SearchHit>[];
        }
        if (list.length < shortestLen) {
          shortestLen = list.length;
          shortestIdx = anchorLists.length;
        }
        anchorLists.add(list);
      }
      final base = anchorLists[shortestIdx];
      // 两字纯中文且 df > 200 时，出现在 _postings[anchor] 中即必然命中标题且无需切分校验
      final needTitleAnchorCheck = !(anchor.length == 2 && anchorDf > 200);
      for (var j = 0; j < base.length; j++) {
        final docId = base[j];
        if (anchorLists.length > 1) {
          var ok = true;
          for (var l = 0; l < anchorLists.length; l++) {
            if (l == shortestIdx) continue;
            if (!_binaryContains(anchorLists[l], docId)) {
              ok = false;
              break;
            }
          }
          if (!ok) continue;
        }
        if (filter != null && !filter.matches(_notices[docId])) continue;
        if (needTitleAnchorCheck && !_titleHasAnchor(docId, anchor, anchorDf)) {
          continue;
        }
        _seenEpoch[docId] = epoch;
        _docScores[docId] = 0.0;
        _docCovered[docId] = 0;
        _docSynMatched[docId] = 0;
        _candidates.add(docId);
      }
      if (_candidates.isEmpty) {
        return const <SearchHit>[];
      }
      anchorAlreadyChecked = true;

      final m = _candidates.length;
      for (final entry in query.terms.entries) {
        final list = _postings[entry.key];
        if (list == null) continue;
        final df = list.length;
        final idf = math.log(1 + (n - df + 0.5) / (df + 0.5));
        final contrib = entry.value * idf;
        final isOriginal = query.originalTerms.contains(entry.key) ? 1 : 0;
        final isSynonym = entry.value < 1.0 ? 1 : 0;

        if (list.length <= m * 6) {
          for (var j = 0; j < list.length; j++) {
            final docId = list[j];
            if (_seenEpoch[docId] == epoch) {
              _docScores[docId] += contrib;
              _docCovered[docId] += isOriginal;
              if (isSynonym != 0) _docSynMatched[docId] = 1;
            }
          }
        } else {
          for (var j = 0; j < m; j++) {
            final docId = _candidates[j];
            if (_binaryContains(list, docId)) {
              _docScores[docId] += contrib;
              _docCovered[docId] += isOriginal;
              if (isSynonym != 0) _docSynMatched[docId] = 1;
            }
          }
        }
      }
    } else {
      for (final entry in query.terms.entries) {
        final list = _postings[entry.key];
        if (list == null) continue;
        final df = list.length;
        final idf = math.log(1 + (n - df + 0.5) / (df + 0.5));
        final contrib = entry.value * idf;
        final isOriginal = query.originalTerms.contains(entry.key) ? 1 : 0;
        final isSynonym = entry.value < 1.0 ? 1 : 0;

        for (var j = 0; j < list.length; j++) {
          final docId = list[j];
          if (_seenEpoch[docId] != epoch) {
            _seenEpoch[docId] = epoch;
            if (filter != null && !filter.matches(_notices[docId])) {
              _docScores[docId] = -1.0;
              continue;
            }
            _candidates.add(docId);
            _docScores[docId] = contrib;
            _docCovered[docId] = isOriginal;
            _docSynMatched[docId] = isSynonym;
          } else if (_docScores[docId] >= 0) {
            _docScores[docId] += contrib;
            _docCovered[docId] += isOriginal;
            if (isSynonym != 0) _docSynMatched[docId] = 1;
          }
        }
      }
    }

    if (_candidates.isEmpty) {
      return const <SearchHit>[];
    }

    final nowUs = DateTime.now().microsecondsSinceEpoch;
    final scored = <SearchHit>[];
    final originalTermCount = query.originalTerms.length;
    final segmentCount = query.segments.length;
    final singleSegmentSynonyms = anchor != null && segmentCount == 1
        ? (_normalizedSynonyms[anchor] ?? const <String>[])
        : const <String>[];

    for (var k = 0; k < _candidates.length; k++) {
      final i = _candidates[k];
      final rawScore = _docScores[i];
      if (rawScore <= 0) continue;

      final titleFull = _normalizedTitles[i];
      final titleLoose = _looseTitles[i];
      final sameTitles = identical(titleFull, titleLoose);

      if (!anchorAlreadyChecked && anchor != null) {
        var anchorOk = _titleHasAnchor(i, anchor, anchorDf);
        // 只有一个概念时允许走同义词，比如“放假” -> 寒假/暑假/校历。
        if (!anchorOk && singleSegmentSynonyms.isNotEmpty) {
          for (final normalizedSynonym in singleSegmentSynonyms) {
            if (titleFull.contains(normalizedSynonym) ||
                (!sameTitles && titleLoose.contains(normalizedSynonym))) {
              anchorOk = true;
              break;
            }
          }
        }
        if (!anchorOk) continue;
      }

      var score = rawScore * _docNorm[i];
      final exact =
          query.core.isNotEmpty &&
          (titleFull.contains(query.core) ||
              (!sameTitles && titleLoose.contains(query.core)));

      final coverage = originalTermCount == 0
          ? 0.0
          : _docCovered[i] / originalTermCount;
      final synonymMatched = _docSynMatched[i] != 0;

      // 没有词典锚点的 query（生词、缩写）才用覆盖率兜底。
      if (anchor == null && !exact && coverage < 0.5) {
        if (!(coverage == 0 && synonymMatched)) {
          continue;
        }
      }

      final double segmentCoverage;
      if (segmentCount == 0) {
        segmentCoverage = 0.0;
      } else if (segmentCount == 1 && anchorAlreadyChecked) {
        segmentCoverage = 1.0;
      } else {
        var matchedSegments = 0;
        for (final segment in query.segments) {
          if (titleFull.contains(segment) ||
              (!sameTitles && titleLoose.contains(segment))) {
            matchedSegments++;
          }
        }
        segmentCoverage = matchedSegments / segmentCount;
      }

      if (exact) {
        score *= 1.8;
      } else if (coverage >= 0.99) {
        score *= 1.25;
      }
      score *= 0.8 + 0.4 * coverage;
      // 命中的“概念”越多越相关：搜“暑假放假安排”时，
      // “暑假+安排”应该排在只有“暑假”的短讯前面。
      score *= 1 + 0.6 * segmentCoverage;

      // 查询里带了“安排/公示/报名”这类文体词，标题里也有，
      // 说明文档类型对得上。
      for (final typeWord in query.typeWords) {
        if (titleFull.contains(typeWord) ||
            (!sameTitles && titleLoose.contains(typeWord))) {
          score += 6;
          break;
        }
      }

      final notice = _notices[i];
      final boost = _kindBoost[notice.kind];
      if (boost != null) {
        score += boost;
      }
      if (college != null && college.isNotEmpty && notice.dept == college) {
        score += 1.2;
      }
      final date = notice.publishedAt;
      if (date != null) {
        final hours =
            (nowUs - date.microsecondsSinceEpoch) ~/
            Duration.microsecondsPerHour;
        final days = hours / 24.0;
        if (days >= 0) {
          score += 0.8 * math.exp(-days / 365);
        }
      }

      scored.add(
        SearchHit(notice: notice, score: score, terms: query.highlightTerms),
      );
    }

    if (scored.isEmpty) {
      return const <SearchHit>[];
    }
    scored.sort((a, b) {
      final byScore = b.score.compareTo(a.score);
      if (byScore != 0) {
        return byScore;
      }
      final ad = a.notice.publishedAt;
      final bd = b.notice.publishedAt;
      if (ad == null && bd == null) return 0;
      if (ad == null) return 1;
      if (bd == null) return -1;
      return bd.compareTo(ad);
    });

    final top = scored.first.score;
    final minScore = math.max(0.8, top * 0.12);
    final out = <SearchHit>[];
    for (final hit in scored) {
      if (hit.score < minScore) {
        continue;
      }
      out.add(hit);
      if (out.length >= limit) {
        break;
      }
    }
    return out;
  }

  static _Query _buildQuery(String raw) {
    final normalized = normalize(raw);
    final core = _cleanQuery(normalized);
    final terms = <String, double>{};

    void add(String token, double weight) {
      final old = terms[token];
      if (old == null || weight > old) {
        terms[token] = weight;
      }
    }

    final fullTokens = tokenize(core);
    final looseTokens = _hasBracket(core)
        ? tokenize(normalize(core, dropBrackets: true))
        : fullTokens;
    for (final token in fullTokens) {
      add(token, 1.0);
    }
    if (!identical(looseTokens, fullTokens)) {
      for (final token in looseTokens) {
        add(token, 1.0);
      }
    }

    for (final entry in _synonymTokens.entries) {
      if (!core.contains(entry.key)) {
        continue;
      }
      for (final token in entry.value) {
        add(token, 0.35);
      }
    }

    final originalTerms = <String>{...fullTokens, ...looseTokens};
    final segments = _segment(core);
    final typeWords = <String>[
      for (final typeWord in _typeWords)
        if (core.contains(typeWord)) typeWord,
    ];
    final highlight = <String>[
      if (core.length >= 2) core,
      ...segments,
      ...originalTerms.where((t) => t.length >= 2),
    ];
    // 去重，长的放前面；高亮不需要太多碎片。
    final seen = <String>{};
    final highlightTerms = <String>[];
    for (final term
        in highlight..sort((a, b) => b.length.compareTo(a.length))) {
      if (seen.add(term)) {
        highlightTerms.add(term);
      }
      if (highlightTerms.length >= 8) {
        break;
      }
    }

    return _Query(
      core: core,
      terms: terms,
      originalTerms: originalTerms,
      segments: segments,
      typeWords: typeWords,
      highlightTerms: highlightTerms,
    );
  }
}

class _Query {
  const _Query({
    required this.core,
    required this.terms,
    required this.originalTerms,
    required this.segments,
    required this.typeWords,
    required this.highlightTerms,
  });

  final String core;
  final Map<String, double> terms;
  final Set<String> originalTerms;
  final List<String> segments;
  final List<String> typeWords;
  final List<String> highlightTerms;
}
