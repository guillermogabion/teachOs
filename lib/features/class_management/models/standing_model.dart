/// Per-category (e.g. Written Works / Performance Tasks / Quarterly
/// Assessment) grade breakdown for a single student in a single section.
class CategoryBreakdown {
  final String categoryId;
  final String categoryName;

  /// This category's weight in the section's grading framework, e.g. 25.0
  /// for a 25% category. Comes straight from grade_categories.weight_percentage.
  final double weightPercentage;

  /// Percent (0-100) the student earned within this category, i.e.
  /// sum(score_achieved) / sum(max_points) * 100 across every graded item
  /// in the category. Null when the category has no graded items yet for
  /// this student -- deliberately kept null rather than defaulted to 0,
  /// so the UI can show "not graded yet" instead of a misleading 0%.
  final double? earnedPercentage;

  /// How many of this category's grade_items actually have a score
  /// recorded for this student, out of how many exist for the section.
  /// Surfaces gradebook completeness, not just the student's performance --
  /// e.g. "3/6 recorded" flags that the teacher hasn't finished entering
  /// scores, which is easy to misread as a low grade otherwise.
  final int gradedItemCount;
  final int totalItemCount;

  /// earnedPercentage * weightPercentage / 100, or 0 if earnedPercentage
  /// is null. This is the raw (non-normalized) contribution to the
  /// overall grade -- see StudentStanding.overallGrade for how the
  /// normalization across categories works.
  final double weightedContribution;

  const CategoryBreakdown({
    required this.categoryId,
    required this.categoryName,
    required this.weightPercentage,
    required this.earnedPercentage,
    required this.gradedItemCount,
    required this.totalItemCount,
    required this.weightedContribution,
  });

  bool get hasAnyGradedItems => gradedItemCount > 0;
}

/// One student's full standing within a class section: their rank, overall
/// weighted grade, the category-by-category breakdown behind that grade,
/// and their attendance record for the same section.
class StudentStanding {
  final String studentId;
  final String fullName;
  final String? gender;

  /// 1-based rank within the section, 1 = highest overallGrade. Ties are
  /// broken alphabetically by fullName so the ordering is stable and
  /// deterministic across rebuilds.
  final int rank;

  /// Weighted overall grade (0-100), normalized against only the
  /// categories that have at least one graded item so far. If nothing
  /// has been graded yet for this student, this is 0 and
  /// [hasAnyGrades] is false -- callers should check that before
  /// treating 0 as a real failing grade.
  final double overallGrade;
  final bool hasAnyGrades;

  final List<CategoryBreakdown> categoryBreakdown;

  /// Percent (0-100) of recorded attendance days marked PRESENT for this
  /// student in this section. Null when there are no attendance records
  /// at all yet (not the same as 0%, which would mean "recorded and
  /// always absent").
  final double? attendanceRate;
  final int presentCount;
  final int totalAttendanceRecords;

  const StudentStanding({
    required this.studentId,
    required this.fullName,
    required this.gender,
    required this.rank,
    required this.overallGrade,
    required this.hasAnyGrades,
    required this.categoryBreakdown,
    required this.attendanceRate,
    required this.presentCount,
    required this.totalAttendanceRecords,
  });

  /// Flags students who may need attention: failing academically (below
  /// the DepEd 75% passing mark, only once they actually have grades) or
  /// attendance below 85%. Deliberately two separate thresholds rather
  /// than one blended score -- a student can be flagged for either reason
  /// independently, and the UI should say which.
  bool get isFailingGrade => hasAnyGrades && overallGrade < 75;
  bool get isLowAttendance => attendanceRate != null && attendanceRate! < 85;
  bool get isAtRisk => isFailingGrade || isLowAttendance;

  StudentStanding copyWithRank(int newRank) {
    return StudentStanding(
      studentId: studentId,
      fullName: fullName,
      gender: gender,
      rank: newRank,
      overallGrade: overallGrade,
      hasAnyGrades: hasAnyGrades,
      categoryBreakdown: categoryBreakdown,
      attendanceRate: attendanceRate,
      presentCount: presentCount,
      totalAttendanceRecords: totalAttendanceRecords,
    );
  }
}
