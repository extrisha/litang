import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/data/jwc/academic_api.dart';

CreditCategory leaf({
  String name = '子分类',
  double earned = 0,
  double required = 0,
  bool passed = false,
}) {
  return CreditCategory(
    name: name,
    earned: earned,
    required: required,
    passed: passed,
  );
}

CreditCategory parent({
  String name = '父分类',
  double earned = 0,
  double required = 0,
  bool passed = false,
  required List<CreditCategory> children,
}) {
  return CreditCategory(
    name: name,
    earned: earned,
    required: required,
    passed: passed,
    children: children,
  );
}

void main() {
  group('父节点达标 = 子分类逐个达标', () {
    test('用户的例子：总学分拿满但只有一个子分类有学分 → 不达标', () {
      // 综合素养要求 8 学分：一门课拿满 8，另外两个子分类是 0
      final node = parent(
        name: '通识-综合素养类',
        earned: 8,
        required: 8,
        children: <CreditCategory>[
          leaf(name: '人文社科', earned: 8, required: 3),
          leaf(name: '艺术审美', earned: 0, required: 2.5),
          leaf(name: '创新创业', earned: 0, required: 2.5),
        ],
      );

      // 学分进度确实是满的
      expect(node.progress, 1);
      // 但培养方案没完成
      expect(node.satisfied, isFalse);
      expect(node.satisfiedChildren, 1);
    });

    test('三个子分类都达标才算达标', () {
      final node = parent(
        earned: 8,
        required: 8,
        children: <CreditCategory>[
          leaf(earned: 3, required: 3),
          leaf(earned: 2.5, required: 2.5),
          leaf(earned: 2.5, required: 2.5),
        ],
      );
      expect(node.satisfied, isTrue);
      expect(node.satisfiedChildren, 3);
    });

    test('接口说 passed 但子项没全达标 → 仍判不达标', () {
      // 教务侧可能只按总学分给 passed，这里以"子项全达标"为准
      final node = parent(
        earned: 10,
        required: 8,
        passed: true,
        children: <CreditCategory>[
          leaf(earned: 10, required: 4),
          leaf(earned: 0, required: 4),
        ],
      );
      expect(node.satisfied, isFalse);
    });

    test('多层嵌套：孙分类不达标会一路往上判不达标', () {
      final node = parent(
        children: <CreditCategory>[
          parent(
            children: <CreditCategory>[
              leaf(earned: 2, required: 2),
              leaf(earned: 0, required: 1),
            ],
          ),
        ],
      );
      expect(node.satisfied, isFalse);
    });
  });

  group('叶子节点达标', () {
    test('接口 passed 即可', () {
      expect(leaf(earned: 0, required: 3, passed: true).satisfied, isTrue);
    });

    test('接口没给 passed 时按学分判断', () {
      expect(leaf(earned: 3, required: 3).satisfied, isTrue);
      expect(leaf(earned: 3.2, required: 3).satisfied, isTrue);
      expect(leaf(earned: 2.9, required: 3).satisfied, isFalse);
    });

    test('不要求学分的环节视为达标', () {
      expect(leaf(earned: 0, required: 0).satisfied, isTrue);
    });

    test('浮点误差不会误判（2.9999999 / 3）', () {
      expect(leaf(earned: 2.9999999, required: 3).satisfied, isTrue);
    });
  });

  group('总览统计', () {
    AcademicProgress snapshot(List<CreditCategory> categories) =>
        AcademicProgress(
          majorName: '测试专业',
          earned: 16,
          required: 16,
          categories: categories,
          updatedAt: DateTime(2026, 11, 14),
        );

    test('分类达标数与全达标标志', () {
      final progress = snapshot(<CreditCategory>[
        parent(children: <CreditCategory>[leaf(earned: 3, required: 3)]),
        parent(children: <CreditCategory>[leaf(earned: 0, required: 3)]),
      ]);
      expect(progress.satisfiedCategories, 1);
      expect(progress.allSatisfied, isFalse);
    });

    test('全部达标', () {
      final progress = snapshot(<CreditCategory>[
        parent(children: <CreditCategory>[leaf(earned: 3, required: 3)]),
      ]);
      expect(progress.allSatisfied, isTrue);
    });

    test('没有分类时不算全达标', () {
      expect(snapshot(const <CreditCategory>[]).allSatisfied, isFalse);
    });
  });
}
