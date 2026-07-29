class Section {
  final String id;
  final String schoolYearId;
  final int gradeLevel;
  final String name;
  final String? adviserName;
  final String frameworkId;

  /// Optional daily start/end time for this class, stored as 24-hour
  /// "HH:mm" strings (e.g. "08:00"). Both are nullable on purpose — a
  /// class with no schedule set yet should stay null rather than default
  /// to midnight, so the dashboard can tell "no time set" apart from an
  /// actual midnight class and show a neutral indicator instead of a
  /// wrong or blank status.
  final String? startTime;
  final String? endTime;

  /// Which days this class meets, as ISO weekday ints (1=Mon .. 7=Sun).
  /// Empty means "unrestricted" -- it shows up every day. That's the
  /// fallback for classes that existed before this field did, and it's
  /// also what a class with a time but no explicit days should mean
  /// rather than silently vanishing from every day's list.
  final List<int> scheduleDays;

  Section({
    required this.id,
    required this.schoolYearId,
    required this.gradeLevel,
    required this.name,
    this.adviserName,
    this.frameworkId = 'default_framework',
    this.startTime,
    this.endTime,
    this.scheduleDays = const [],
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'school_year_id': schoolYearId,
      'grade_level': gradeLevel,
      'name': name,
      'adviser_name': adviserName,
      'framework_id': frameworkId,
      'start_time': startTime,
      'end_time': endTime,
      'schedule_days': scheduleDays.isEmpty ? null : scheduleDays.join(','),
    };
  }

  factory Section.fromMap(Map<String, dynamic> map) {
    final rawDays = map['schedule_days'] as String?;
    return Section(
      id: map['id'],
      schoolYearId: map['school_year_id'],
      gradeLevel: map['grade_level'],
      name: map['name'],
      adviserName: map['adviser_name'],
      frameworkId: map['framework_id'] as String? ?? 'default_framework',
      startTime: map['start_time'] as String?,
      endTime: map['end_time'] as String?,
      scheduleDays: (rawDays == null || rawDays.isEmpty)
          ? const []
          : rawDays
                .split(',')
                .where((s) => s.isNotEmpty)
                .map(int.parse)
                .toList(),
    );
  }

  /// Convenience copy for the edit flow so callers don't have to
  /// hand-rebuild every field just to change the schedule. Pass
  /// [clearStartTime]/[clearEndTime] to explicitly null out a time
  /// (e.g. the user clears the field) since passing plain `null` for
  /// [startTime]/[endTime] means "leave unchanged", not "erase".
  Section copyWith({
    String? id,
    String? schoolYearId,
    int? gradeLevel,
    String? name,
    String? adviserName,
    String? frameworkId,
    String? startTime,
    String? endTime,
    List<int>? scheduleDays,
    bool clearStartTime = false,
    bool clearEndTime = false,
  }) {
    return Section(
      id: id ?? this.id,
      schoolYearId: schoolYearId ?? this.schoolYearId,
      gradeLevel: gradeLevel ?? this.gradeLevel,
      name: name ?? this.name,
      adviserName: adviserName ?? this.adviserName,
      frameworkId: frameworkId ?? this.frameworkId,
      startTime: clearStartTime ? null : (startTime ?? this.startTime),
      endTime: clearEndTime ? null : (endTime ?? this.endTime),
      scheduleDays: scheduleDays ?? this.scheduleDays,
    );
  }
}

/// Where a class sits relative to the current time of day, based on its
/// optional [Section.startTime] / [Section.endTime].
enum ScheduleStatus { noSchedule, upcoming, inProgress, ended }

extension SectionSchedule on Section {
  /// Returns [ScheduleStatus.noSchedule] whenever either time is missing
  /// or unparsable — callers (e.g. the dashboard) should render a neutral
  /// "No time set" indicator in that case instead of leaving the status
  /// blank or guessing.
  ScheduleStatus get scheduleStatus {
    final start = startTime;
    final end = endTime;
    if (start == null || end == null) return ScheduleStatus.noSchedule;

    final startMinutes = _minutesFromHHmm(start);
    final endMinutes = _minutesFromHHmm(end);
    if (startMinutes == null || endMinutes == null) {
      return ScheduleStatus.noSchedule;
    }

    final now = DateTime.now();
    final nowMinutes = now.hour * 60 + now.minute;

    if (nowMinutes < startMinutes) return ScheduleStatus.upcoming;
    if (nowMinutes < endMinutes) return ScheduleStatus.inProgress;
    return ScheduleStatus.ended;
  }

  static int? _minutesFromHHmm(String hhmm) {
    final parts = hhmm.split(':');
    if (parts.length != 2) return null;
    final h = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    if (h == null || m == null) return null;
    return h * 60 + m;
  }

  /// True if this class meets on [weekday] (1=Mon .. 7=Sun, matching
  /// `DateTime.weekday`). A class with no [Section.scheduleDays] set is
  /// treated as unrestricted, so it always returns true.
  bool isScheduledOn(int weekday) {
    if (scheduleDays.isEmpty) return true;
    return scheduleDays.contains(weekday);
  }

  /// Short human-readable label for [Section.scheduleDays], e.g.
  /// "Whole Week", "MWF", "T/TH", or a comma list for anything custom.
  /// Returns "Every day" for the unrestricted (empty) case.
  String get scheduleDaysLabel {
    if (scheduleDays.isEmpty) return 'Every day';
    final sorted = [...scheduleDays]..sort();

    if (_daysMatch(sorted, ScheduleDayPreset.wholeWeek.days)) {
      return 'Whole Week';
    }
    if (_daysMatch(sorted, ScheduleDayPreset.mwf.days)) return 'MWF';
    if (_daysMatch(sorted, ScheduleDayPreset.tth.days)) return 'T/TH';

    const abbrev = {
      1: 'Mon',
      2: 'Tue',
      3: 'Wed',
      4: 'Thu',
      5: 'Fri',
      6: 'Sat',
      7: 'Sun',
    };
    return sorted.map((d) => abbrev[d] ?? '?').join(', ');
  }

  static bool _daysMatch(List<int> sortedA, List<int> b) {
    if (sortedA.length != b.length) return false;
    final sb = [...b]..sort();
    for (var i = 0; i < sortedA.length; i++) {
      if (sortedA[i] != sb[i]) return false;
    }
    return true;
  }
}

/// Quick-pick day-of-week presets for the class schedule UI. [custom] has
/// no fixed [days] -- it just signals "let the teacher toggle days
/// individually" and isn't matched against in [SectionSchedule.scheduleDaysLabel].
enum ScheduleDayPreset {
  wholeWeek([1, 2, 3, 4, 5]),
  mwf([1, 3, 5]),
  tth([2, 4]),
  custom([]);

  final List<int> days;
  const ScheduleDayPreset(this.days);
}
