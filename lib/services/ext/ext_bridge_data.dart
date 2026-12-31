part of 'ext_bridge.dart';

extension _ExtBridgeData on ExtBridge {
  bool _canReadProfile(ExtPackage pkg) =>
      pkg.hasPermission(ExtPermission.dataProfile);

  Future<Map<String, dynamic>> _hostInfo(ExtPackage pkg) async {
    final canProfile = _canReadProfile(pkg);
    if (hostInfoOverride != null) {
      final info = Map<String, dynamic>.from(await hostInfoOverride!());
      if (!canProfile) {
        info['studentId'] = '';
      }
      return info;
    }
    var appVersion = '';
    try {
      final info = await PackageInfo.fromPlatform();
      appVersion = '${info.version}+${info.buildNumber}';
    } catch (_) {
      appVersion = '';
    }
    return <String, dynamic>{
      'apiVersion': kExtHostApiVersion,
      'schemaVersion': kExtSchemaVersion,
      'platform': defaultTargetPlatform.name,
      'appVersion': appVersion,
      'loggedIn': JwglAuth.instance.isLoggedIn,
      'studentId': canProfile ? JwglAuth.instance.activeAccount : '',
    };
  }

  Future<Map<String, dynamic>> _handleDataProfile() async {
    if (hostInfoOverride != null) {
      final info = await hostInfoOverride!();
      return <String, dynamic>{
        'loggedIn': info['loggedIn'] == true,
        'studentId': '${info['studentId'] ?? ''}',
      };
    }
    return <String, dynamic>{
      'loggedIn': JwglAuth.instance.isLoggedIn,
      'studentId': JwglAuth.instance.activeAccount,
    };
  }

  Future<Map<String, dynamic>> _handleDataCalendar() async {
    final override = calendarOverride;
    if (override != null) return override();
    if (CalendarService.instance.calendar == null) {
      await CalendarService.instance.load(refreshRemote: false);
    }
    final cal = CalendarService.instance.calendar;
    final term = cal?.currentTerm;
    final vacation = term?.vacation;
    return <String, dynamic>{
      'academicYear': cal?.academicYear ?? '',
      'currentWeek': cal?.currentWeek,
      'periods': <Map<String, dynamic>>[
        for (final p in JwglSchedule.periods)
          <String, dynamic>{'period': p.period, 'start': p.start, 'end': p.end},
      ],
      'term': term == null
          ? null
          : <String, dynamic>{
              'id': term.id,
              'label': term.label,
              'startDate': term.week1Monday.toIso8601String(),
              'endDate': term.endDate.toIso8601String(),
              'weeks': term.totalWeeks,
            },
      'vacation': vacation == null
          ? null
          : <String, dynamic>{
              'name': vacation.name,
              'startDate': vacation.start.toIso8601String(),
              'endDate': vacation.end.toIso8601String(),
            },
    };
  }

  Future<Map<String, dynamic>> _handleDataSchedule(
    Map<String, dynamic> params,
  ) async {
    final syncIfMissing = params['syncIfMissing'] == true;
    final override = scheduleOverride;
    if (override != null) {
      return override(syncIfMissing: syncIfMissing);
    }
    final snapshot = await ScheduleExportService.instance.collectCurrentTerm(
      syncIfMissing: syncIfMissing,
    );
    final rawGroups = params['groups'];
    final allowedGroups = <ScheduleExportGroup>{};
    if (rawGroups is List) {
      for (final g in rawGroups) {
        final name = '$g'.trim();
        for (final value in ScheduleExportGroup.values) {
          if (value.name == name) allowedGroups.add(value);
        }
      }
    }
    final fullBundle = snapshot.bundle;
    final academicBundle = fullBundle.forGroup(ScheduleExportGroup.academic);
    final deadlineBundle = fullBundle.forGroup(ScheduleExportGroup.deadline);
    final bundle = allowedGroups.length == 1
        ? fullBundle.forGroup(allowedGroups.first)
        : fullBundle;
    final term = snapshot.term;
    return <String, dynamic>{
      'loggedIn': snapshot.loggedIn,
      'generatedAt': bundle.generatedAt.toIso8601String(),
      'term': <String, dynamic>{
        'id': bundle.termId,
        'label': bundle.termLabel,
        'startDate': term?.week1Monday.toIso8601String(),
        'endDate': term?.endDate.toIso8601String(),
        'weeks': bundle.totalWeeks,
      },
      'periods': <Map<String, dynamic>>[
        for (final p in JwglSchedule.periods)
          <String, dynamic>{'period': p.period, 'start': p.start, 'end': p.end},
      ],
      'summary': <String, dynamic>{
        'courseCount': bundle.courseCount,
        'examCount': bundle.examCount,
        'deadlineCount': bundle.deadlineCount,
        'eventCount': bundle.events.length,
        'contentHash': bundle.contentHash,
        'academicHash': academicBundle.contentHash,
        'deadlineHash': deadlineBundle.contentHash,
      },
      'events': <Map<String, dynamic>>[
        for (final e in bundle.events) e.toPluginJson(),
      ],
    };
  }

  Future<Map<String, dynamic>> _handleDataPlaces(
    Map<String, dynamic> params,
  ) async {
    final query = '${params['query'] ?? ''}'.trim().toLowerCase();
    final limit = ((params['limit'] as num?)?.toInt() ?? 100).clamp(1, 250);
    final matched = query.isEmpty
        ? kCampusPlaces
        : kCampusPlaces
              .where((p) => p.name.toLowerCase().contains(query))
              .toList(growable: false);
    final items = matched.take(limit).toList(growable: false);
    return <String, dynamic>{
      'total': matched.length,
      'items': <Map<String, dynamic>>[
        for (final p in items)
          <String, dynamic>{'name': p.name, 'x': p.anchor.dx, 'y': p.anchor.dy},
      ],
    };
  }

  Future<Map<String, dynamic>> _handleDataNotices(
    Map<String, dynamic> params,
  ) async {
    final feed =
        await (noticesOverride?.call() ?? RemoteNoticeSource.readCachedFeed());
    if (feed == null) {
      return <String, dynamic>{
        'total': 0,
        'updatedAt': null,
        'items': const <Map<String, dynamic>>[],
      };
    }
    final query = '${params['query'] ?? ''}'.trim().toLowerCase();
    final kind = '${params['kind'] ?? ''}'.trim();
    final offset = ((params['offset'] as num?)?.toInt() ?? 0).clamp(0, 100000);
    final limit = ((params['limit'] as num?)?.toInt() ?? 20).clamp(1, 50);
    final filtered = feed.notices
        .where((n) {
          if (kind.isNotEmpty && kind != '全部' && n.kind != kind) return false;
          if (query.isEmpty) return true;
          return n.title.toLowerCase().contains(query) ||
              n.dept.toLowerCase().contains(query) ||
              n.kind.toLowerCase().contains(query);
        })
        .toList(growable: false);
    final slice = filtered.skip(offset).take(limit);
    return <String, dynamic>{
      'total': filtered.length,
      'updatedAt': feed.fetchedAt?.toIso8601String(),
      'items': <Map<String, dynamic>>[
        for (final n in slice)
          <String, dynamic>{
            'title': n.title,
            'dept': n.dept,
            'kind': n.kind,
            'scope': n.scope,
            'date': n.publishedAt?.toIso8601String(),
            'url': n.url,
          },
      ],
    };
  }

  Future<Map<String, dynamic>> _handleDataCourses(
    ExtPackage pkg,
    Map<String, dynamic> params,
  ) async {
    final syncIfMissing = params['syncIfMissing'] == true;
    final forceSync = params['forceSync'] == true;
    final includeHistory = params['includeHistory'] == true;
    if (includeHistory) {
      _requirePermission(pkg, ExtPermission.dataCourseHistory);
    }
    final canProfile = _canReadProfile(pkg);
    final override = coursesOverride;
    if (override != null) {
      final result = Map<String, dynamic>.from(
        await override(
          syncIfMissing: syncIfMissing,
          forceSync: forceSync,
          includeHistory: includeHistory,
        ),
      );
      if (!canProfile) result['studentId'] = '';
      if (!includeHistory) result['grades'] = const <Map<String, dynamic>>[];
      return result;
    }

    final studentId = JwglAuth.instance.activeAccount.trim();
    if (!SchoolScheduleRepository.instance.hasData) {
      await SchoolScheduleRepository.instance.loadCachedOnly().catchError(
        (Object _) {},
      );
    }

    var enrolled = await CourseRepository.loadCache(
      username: studentId.isEmpty ? null : studentId,
    ).catchError((Object _) => null);
    var grades = includeHistory
        ? await GradeRepository.loadCache().catchError((Object _) => null)
        : null;

    if ((forceSync ||
            (syncIfMissing &&
                (enrolled == null || (includeHistory && grades == null)))) &&
        studentId.isNotEmpty) {
      var client = JwglAuth.instance.client;
      if (client == null) {
        await JwglAuth.instance.restore().catchError((Object _) => false);
        client = JwglAuth.instance.client;
      }
      if (client != null) {
        if (forceSync || enrolled == null) {
          try {
            enrolled = await CourseRepository.refresh(client);
          } catch (_) {}
        }
        if (includeHistory && (forceSync || grades == null)) {
          try {
            grades = await GradeRepository.refresh(client);
          } catch (_) {}
        }
      }
    }

    final schoolCourses = SchoolScheduleRepository.instance.courses;
    final schoolByName = <String, List<SchoolCourse>>{};
    for (final sc in schoolCourses) {
      final key = sc.courseName.trim().toLowerCase();
      (schoolByName[key] ??= <SchoolCourse>[]).add(sc);
    }
    SchoolCourse? matchSchool(String name, String teacher) {
      final candidates = schoolByName[name.trim().toLowerCase()];
      if (candidates == null || candidates.isEmpty) return null;
      final cleanTeacher = teacher.trim().toLowerCase();
      if (cleanTeacher.isNotEmpty) {
        for (final sc in candidates) {
          if (sc.teacherName.trim().toLowerCase() == cleanTeacher) {
            return sc;
          }
        }
      }
      return candidates.first;
    }

    return <String, dynamic>{
      'loggedIn': JwglAuth.instance.isLoggedIn,
      'studentId': canProfile ? studentId : '',
      'enrolled': enrolled == null
          ? null
          : <String, dynamic>{
              'termLabel': enrolled.termLabel,
              'courses': <Map<String, dynamic>>[
                for (final c in enrolled.courses)
                  (() {
                    final teacher = (c.teacher ?? '').trim();
                    final sc =
                        (c.courseCode.isEmpty ||
                            c.courseKind.isEmpty ||
                            c.credit == null)
                        ? matchSchool(c.name, teacher)
                        : null;
                    return <String, dynamic>{
                      'name': c.name,
                      'teacher': teacher,
                      'courseCode': c.courseCode.isNotEmpty
                          ? c.courseCode
                          : (sc?.courseCode ?? ''),
                      'courseKind': c.courseKind.isNotEmpty
                          ? c.courseKind
                          : (sc?.courseType ?? ''),
                      'credit': c.credit ?? double.tryParse(sc?.credit ?? ''),
                      'room': c.room.trim(),
                      'day': c.day,
                      'start': c.start,
                      'span': c.span,
                      'weeks': c.weeks,
                      'weeksText': c.weeksText.trim(),
                    };
                  })(),
              ],
            },
      'grades': <Map<String, dynamic>>[
        if (grades != null)
          for (final g in grades.grades)
            <String, dynamic>{
              'name': g.name,
              'teacher': g.teacher,
              'code': g.code,
              'courseKind': g.courseKind,
              'credit': g.credit,
              'termLabel': g.termLabel,
            },
      ],
    };
  }
}
