import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:excel/excel.dart' hide Border;
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:file_picker/file_picker.dart';
import '../attendance/repository/attendance_repository.dart';

// ─── TeachOS Brand Palette ──────────────────────────────────────────────────
class _TeachOSColors {
  static const primary = Color(0xFF5352ED); // TeachOS Indigo
  static const primarySoft = Color(0xFFE4E4FB);
  static const textDark = Color(0xFF101828);
  static const textGrey = Color(0xFF667085);
  static const border = Color(0xFFEAECF0);
  static const background = Colors.white;

  // Grouping Accents
  static const boyBlue = Color(0xFF3B82F6);
  static const boyBg = Color(0xFFEFF6FF);
  static const girlPink = Color(0xFFEC4899);
  static const girlBg = Color(0xFFFDF2F8);
  static const unassignedText = Color(0xFF667085);
  static const unassignedBg = Color(0xFFF2F4F7);

  // Status Indicators
  static const presentText = Color(0xFF10B981); // Emerald
  static const presentBg = Color(0xFFD1FAE5);
  static const absentText = Color(0xFFEF4444); // Red
  static const absentBg = Color(0xFFFEF2F2);
}

// ─── Reusable Rounded Input Field Style ───────────────────────────
InputDecoration _buildInputDecoration({
  required String labelText,
  Widget? prefixIcon,
}) {
  return InputDecoration(
    labelText: labelText,
    labelStyle: const TextStyle(fontSize: 13, color: _TeachOSColors.textGrey),
    prefixIcon: prefixIcon,
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    filled: true,
    fillColor: Colors.white,
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: _TeachOSColors.border, width: 1.0),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: _TeachOSColors.primary, width: 1.5),
    ),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: _TeachOSColors.border),
    ),
  );
}
// ─────────────────────────────────────────────────────────────────────────────

class AttendanceRecordsScreen extends StatefulWidget {
  const AttendanceRecordsScreen({super.key});

  @override
  State<AttendanceRecordsScreen> createState() =>
      _AttendanceRecordsScreenState();
}

class _AttendanceRecordsScreenState extends State<AttendanceRecordsScreen>
    with RestorationMixin<AttendanceRecordsScreen> {
  final RestorableString _attendanceScreen = RestorableString('');
  final _attendanceRepo = AttendanceRepository();

  bool _isLoading = true;
  bool _isExporting = false;
  String? _selectedSectionId;

  // --- FILTER & SORT STATES ---
  String _searchQuery = '';
  String _selectedGenderFilter = 'All'; // Options: 'All', 'Male', 'Female'
  String _sortBy = 'gender'; // Defaulted to gender grouping

  DateTime? _fromDate;
  DateTime? _toDate;

  List<Map<String, dynamic>> _sections = [];
  List<String> _allDatesForSection = [];

  final Map<String, String> _studentIdToName = {};
  final Map<String, String> _studentIdToGender = {};
  Map<String, Map<String, String>> _matrixData = {};

  @override
  String? get restorationId => 'attendance_records_screen';

  @override
  void restoreState(RestorationBucket? oldBucket, bool initialRestore) {
    registerForRestoration(_attendanceScreen, 'attendance_records_screen');
  }

  @override
  void initState() {
    super.initState();
    _initialLoad();
  }

  Future<void> _initialLoad() async {
    try {
      final sectionsData = await _attendanceRepo.getAvailableSections();
      if (sectionsData.isNotEmpty) {
        _sections = sectionsData;
        _selectedSectionId = sectionsData.first['id'] as String;
        await _loadHistoricalMatrix();
      } else {
        setState(() => _isLoading = false);
      }
    } catch (e) {
      debugPrint("Error initializing data: $e");
      setState(() => _isLoading = false);
    }
  }

  // ─────────────────────────────────────────────────────────────────────────
  // SHARED SAVE HELPER
  // ─────────────────────────────────────────────────────────────────────────
  Future<void> _saveExcelToDevice(List<int> bytes, String fileName) async {
    try {
      if (Platform.isAndroid) {
        PermissionStatus status = await Permission.manageExternalStorage
            .request();
        if (!status.isGranted) {
          status = await Permission.storage.request();
        }

        if (!status.isGranted) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text(
                  'Storage permission denied. Please allow it in Settings.',
                ),
                backgroundColor: _TeachOSColors.absentText,
              ),
            );
          }
          return;
        }
      }

      String? selectedDirectory = await FilePicker.platform.getDirectoryPath(
        dialogTitle: 'Choose where to save the Excel file',
      );

      if (selectedDirectory == null) return;

      final filePath = '$selectedDirectory/$fileName';
      final file = File(filePath);
      await file.writeAsBytes(Uint8List.fromList(bytes), flush: true);

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Saved to: $filePath'),
            backgroundColor: _TeachOSColors.textDark,
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
            duration: const Duration(seconds: 5),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to save file: $e'),
            backgroundColor: _TeachOSColors.absentText,
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
        );
      }
    }
  }

  // ─────────────────────────────────────────────────────────────────────────

  Future<void> _showExportMonthPicker() async {
    final Set<String> availableMonths = {};
    for (final dateStr in _allDatesForSection) {
      final trimmed = dateStr.length > 7 ? dateStr.substring(0, 7) : dateStr;
      availableMonths.add(trimmed);
    }
    final sortedMonths = availableMonths.toList()..sort();

    if (sortedMonths.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No attendance data available to export.'),
          backgroundColor: _TeachOSColors.textGrey,
        ),
      );
      return;
    }

    String? pickedMonth = sortedMonths.last;

    await showDialog(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return AlertDialog(
              backgroundColor: Colors.white,
              surfaceTintColor: Colors.transparent,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              title: const Text(
                'Export by Month',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: _TeachOSColors.textDark,
                ),
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Select a month to export:',
                    style: TextStyle(
                      color: _TeachOSColors.textGrey,
                      fontSize: 14,
                    ),
                  ),
                  const SizedBox(height: 16),
                  DropdownButtonFormField<String>(
                    value: pickedMonth,
                    dropdownColor: Colors.white,
                    decoration: _buildInputDecoration(
                      labelText: 'Month Selection',
                    ),
                    items: sortedMonths.map((m) {
                      final parts = m.split('-');
                      final dt = DateTime(
                        int.parse(parts[0]),
                        int.parse(parts[1]),
                      );
                      final label = '${_monthName(dt.month)} ${dt.year}';
                      return DropdownMenuItem(value: m, child: Text(label));
                    }).toList(),
                    onChanged: (val) => setModalState(() => pickedMonth = val),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text(
                    'Cancel',
                    style: TextStyle(
                      color: _TeachOSColors.textGrey,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                ElevatedButton.icon(
                  icon: const Icon(Icons.file_download, size: 18),
                  label: const Text(
                    'Export',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _TeachOSColors.primary,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    elevation: 0,
                  ),
                  onPressed: () {
                    Navigator.pop(context);
                    if (pickedMonth != null) {
                      _exportToExcelByMonth(pickedMonth!);
                    }
                  },
                ),
              ],
            );
          },
        );
      },
    );
  }

  String _monthName(int month) {
    const names = [
      '',
      'January',
      'February',
      'March',
      'April',
      'May',
      'June',
      'July',
      'August',
      'September',
      'October',
      'November',
      'December',
    ];
    return names[month];
  }

  Future<void> _exportToExcelByMonth(String yearMonth) async {
    final parts = yearMonth.split('-');
    final year = int.parse(parts[0]);
    final month = int.parse(parts[1]);
    final monthLabel = '${_monthName(month)} $year';

    final monthDates = _allDatesForSection.where((dateStr) {
      final trimmed = dateStr.length > 10 ? dateStr.substring(0, 10) : dateStr;
      return trimmed.startsWith(yearMonth);
    }).toList()..sort();

    if (monthDates.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('No data found for $monthLabel.'),
          backgroundColor: _TeachOSColors.textGrey,
        ),
      );
      return;
    }

    final studentIds = _filteredStudentIds
        .where((id) => !id.startsWith('HEADER_'))
        .toList();

    if (studentIds.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No students found.'),
          backgroundColor: _TeachOSColors.textGrey,
        ),
      );
      return;
    }

    setState(() => _isExporting = true);

    try {
      var excel = Excel.createExcel();
      Sheet sheet = excel['Attendance'];
      excel.delete('Sheet1');

      final totalCols = 1 + monthDates.length + 2;
      sheet.appendRow([
        TextCellValue('Month of $monthLabel'),
        ...List.filled(totalCols - 1, TextCellValue('')),
      ]);
      sheet.merge(
        CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: 0),
        CellIndex.indexByColumnRow(columnIndex: totalCols - 1, rowIndex: 0),
      );
      sheet
          .cell(CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: 0))
          .cellStyle = CellStyle(
        bold: true,
        fontSize: 14,
        backgroundColorHex: ExcelColor.fromHexString(
          '#5352ED',
        ), // TeachOS Primary
        fontColorHex: ExcelColor.fromHexString('#FFFFFF'),
        horizontalAlign: HorizontalAlign.Center,
      );

      List<CellValue> headers = [
        TextCellValue('Student Name'),
        ...monthDates.map((d) {
          final day = d.length >= 10 ? d.substring(8, 10) : d;
          return TextCellValue(day);
        }),
        TextCellValue('Present'),
        TextCellValue('Absent'),
      ];
      sheet.appendRow(headers);

      for (int i = 0; i < headers.length; i++) {
        sheet
            .cell(CellIndex.indexByColumnRow(columnIndex: i, rowIndex: 1))
            .cellStyle = CellStyle(
          bold: true,
          backgroundColorHex: ExcelColor.fromHexString(
            '#F9FAFB',
          ), // Light Gray Header
          fontColorHex: ExcelColor.fromHexString('#101828'), // Text Dark
          horizontalAlign: i == 0
              ? HorizontalAlign.Left
              : HorizontalAlign.Center,
        );
      }

      int rowIndex = 2;
      bool isAlternate = false;

      for (String studentId in studentIds) {
        final name = _studentIdToName[studentId] ?? 'Unknown';
        int presentCount = 0;
        int absentCount = 0;

        List<CellValue> row = [TextCellValue(name)];

        for (String date in monthDates) {
          final status = _matrixData[studentId]?[date] ?? '-';
          if (status == 'PRESENT') presentCount++;
          if (status == 'ABSENT') absentCount++;

          final display = status == 'PRESENT'
              ? 'P'
              : status == 'ABSENT'
              ? 'A'
              : '-';
          row.add(TextCellValue(display));
        }

        row.add(IntCellValue(presentCount));
        row.add(IntCellValue(absentCount));
        sheet.appendRow(row);

        final rowBg = isAlternate ? '#F9FAFB' : '#FFFFFF';
        for (int i = 0; i < row.length; i++) {
          final cell = sheet.cell(
            CellIndex.indexByColumnRow(columnIndex: i, rowIndex: rowIndex),
          );
          final isPresent =
              i > 0 &&
              i <= monthDates.length &&
              _matrixData[studentId]?[monthDates[i - 1]] == 'PRESENT';
          final isAbsent =
              i > 0 &&
              i <= monthDates.length &&
              _matrixData[studentId]?[monthDates[i - 1]] == 'ABSENT';

          cell.cellStyle = CellStyle(
            backgroundColorHex: ExcelColor.fromHexString(
              isPresent
                  ? '#D1FAE5' // Emerald 100
                  : isAbsent
                  ? '#FEF2F2' // Red 50
                  : rowBg,
            ),
            fontColorHex: ExcelColor.fromHexString(
              isPresent
                  ? '#10B981' // Emerald 500
                  : isAbsent
                  ? '#EF4444' // Red 500
                  : '#101828', // Text Dark
            ),
            horizontalAlign: i == 0
                ? HorizontalAlign.Left
                : HorizontalAlign.Center,
          );
        }

        sheet
            .cell(
              CellIndex.indexByColumnRow(
                columnIndex: monthDates.length + 1,
                rowIndex: rowIndex,
              ),
            )
            .cellStyle = CellStyle(
          bold: true,
          fontColorHex: ExcelColor.fromHexString('#10B981'),
          backgroundColorHex: ExcelColor.fromHexString(rowBg),
          horizontalAlign: HorizontalAlign.Center,
        );
        sheet
            .cell(
              CellIndex.indexByColumnRow(
                columnIndex: monthDates.length + 2,
                rowIndex: rowIndex,
              ),
            )
            .cellStyle = CellStyle(
          bold: true,
          fontColorHex: ExcelColor.fromHexString('#EF4444'),
          backgroundColorHex: ExcelColor.fromHexString(rowBg),
          horizontalAlign: HorizontalAlign.Center,
        );

        isAlternate = !isAlternate;
        rowIndex++;
      }

      sheet.setColumnWidth(0, 30.0);
      for (int i = 1; i <= monthDates.length; i++) {
        sheet.setColumnWidth(i, 6.0);
      }
      sheet.setColumnWidth(monthDates.length + 1, 10.0);
      sheet.setColumnWidth(monthDates.length + 2, 10.0);

      final bytes = excel.encode();

      if (bytes != null) {
        String sectionName = _sections.firstWhere(
          (s) => s['id'] == _selectedSectionId,
          orElse: () => {'name': 'Class'},
        )['name'];
        String safeName = sectionName.replaceAll(RegExp(r'[^\w\s]+'), '_');
        String fileName =
            'Attendance_${safeName}_${yearMonth.replaceAll('-', '_')}.xlsx';

        await _saveExcelToDevice(bytes, fileName);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Export failed: $e'),
            backgroundColor: _TeachOSColors.absentText,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isExporting = false);
    }
  }

  Future<void> _loadHistoricalMatrix() async {
    if (_selectedSectionId == null) return;
    setState(() => _isLoading = true);

    final rawLogs = await _attendanceRepo.getHistoricalSectionAttendance(
      _selectedSectionId!,
    );

    final Map<String, String> idToNameMap = {};
    final Map<String, String> idToGenderMap = {};
    final Map<String, Map<String, String>> structuralMatrix = {};
    final Set<String> uniqueDates = {};

    for (var row in rawLogs) {
      final studentId = row['student_id'].toString();
      final fullName = row['full_name'] as String;
      final gender = row['gender'] as String? ?? 'N/A';
      final dateStr = row['date'] as String?;
      final status = row['status'] as String?;

      idToNameMap[studentId] = fullName;
      idToGenderMap[studentId] = gender;

      if (!structuralMatrix.containsKey(studentId)) {
        structuralMatrix[studentId] = {};
      }

      if (dateStr != null && status != null) {
        structuralMatrix[studentId]![dateStr] = status;
        uniqueDates.add(dateStr);
      }
    }

    setState(() {
      _studentIdToName.clear();
      _studentIdToName.addAll(idToNameMap);

      _studentIdToGender.clear();
      _studentIdToGender.addAll(idToGenderMap);

      _matrixData = structuralMatrix;
      _allDatesForSection = uniqueDates.toList()..sort();
      _isLoading = false;
    });
  }

  List<String> get _filteredDates {
    return _allDatesForSection.where((dateStr) {
      DateTime? recordDate;
      try {
        recordDate = DateTime.parse(
          dateStr.length > 10 ? dateStr.substring(0, 10) : dateStr,
        );
      } catch (_) {
        return true;
      }

      final from = _fromDate != null
          ? DateTime(_fromDate!.year, _fromDate!.month, _fromDate!.day)
          : null;
      final to = _toDate != null
          ? DateTime(_toDate!.year, _toDate!.month, _toDate!.day)
          : null;
      final record = DateTime(
        recordDate.year,
        recordDate.month,
        recordDate.day,
      );

      if (from != null && record.isBefore(from)) return false;
      if (to != null && record.isAfter(to)) return false;
      return true;
    }).toList();
  }

  List<String> get _filteredStudentIds {
    final list = _matrixData.keys.where((id) {
      final studentName = _studentIdToName[id] ?? '';
      final studentGender = (_studentIdToGender[id] ?? 'N/A').toLowerCase();

      final matchesName = studentName.toLowerCase().contains(
        _searchQuery.toLowerCase(),
      );

      bool matchesGender = false;
      if (_selectedGenderFilter == 'All') {
        matchesGender = true;
      } else if (_selectedGenderFilter == 'Male') {
        matchesGender = studentGender == 'male' || studentGender == 'm';
      } else if (_selectedGenderFilter == 'Female') {
        matchesGender = studentGender == 'female' || studentGender == 'f';
      }

      return matchesName && matchesGender;
    }).toList();

    if (_sortBy == 'name') {
      list.sort(
        (a, b) =>
            (_studentIdToName[a] ?? '').compareTo(_studentIdToName[b] ?? ''),
      );
      return list;
    } else if (_sortBy == 'gender') {
      final boysList =
          list.where((id) {
            final g = (_studentIdToGender[id] ?? '').toLowerCase();
            return g == 'male' || g == 'm';
          }).toList()..sort(
            (a, b) => (_studentIdToName[a] ?? '').compareTo(
              _studentIdToName[b] ?? '',
            ),
          );

      final girlsList =
          list.where((id) {
            final g = (_studentIdToGender[id] ?? '').toLowerCase();
            return g == 'female' || g == 'f';
          }).toList()..sort(
            (a, b) => (_studentIdToName[a] ?? '').compareTo(
              _studentIdToName[b] ?? '',
            ),
          );

      final unassignedList =
          list.where((id) {
            final g = (_studentIdToGender[id] ?? '').toLowerCase();
            return g != 'male' && g != 'm' && g != 'female' && g != 'f';
          }).toList()..sort(
            (a, b) => (_studentIdToName[a] ?? '').compareTo(
              _studentIdToName[b] ?? '',
            ),
          );

      final combinedResult = <String>[];
      if (boysList.isNotEmpty) {
        combinedResult.add('HEADER_BOYS');
        combinedResult.addAll(boysList);
      }
      if (girlsList.isNotEmpty) {
        combinedResult.add('HEADER_GIRLS');
        combinedResult.addAll(girlsList);
      }
      if (unassignedList.isNotEmpty) {
        combinedResult.add('HEADER_UNASSIGNED');
        combinedResult.addAll(unassignedList);
      }
      return combinedResult;
    }
    return list;
  }

  Future<void> _showDateFilterModal() async {
    DateTime? tempFrom = _fromDate;
    DateTime? tempTo = _toDate;

    await showDialog(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return AlertDialog(
              backgroundColor: Colors.white,
              surfaceTintColor: Colors.transparent,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              title: const Text(
                'Filter by Date Range',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: _TeachOSColors.textDark,
                ),
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ListTile(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    title: const Text(
                      'From Date',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                        color: _TeachOSColors.textDark,
                      ),
                    ),
                    subtitle: Text(
                      tempFrom != null
                          ? tempFrom!.toIso8601String().split('T')[0]
                          : 'Not set',
                      style: const TextStyle(color: _TeachOSColors.textGrey),
                    ),
                    trailing: const Icon(
                      Icons.edit_calendar_rounded,
                      color: _TeachOSColors.primary,
                    ),
                    onTap: () async {
                      final picked = await showDatePicker(
                        context: context,
                        initialDate: tempFrom ?? DateTime.now(),
                        firstDate: DateTime(2020),
                        lastDate: DateTime(2030),
                        builder: (context, child) {
                          return Theme(
                            data: Theme.of(context).copyWith(
                              colorScheme: const ColorScheme.light(
                                primary: _TeachOSColors.primary,
                                onPrimary: Colors.white,
                                onSurface: _TeachOSColors.textDark,
                              ),
                            ),
                            child: child!,
                          );
                        },
                      );
                      if (picked != null)
                        setModalState(() => tempFrom = picked);
                    },
                  ),
                  const Divider(height: 1, color: _TeachOSColors.border),
                  ListTile(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    title: const Text(
                      'To Date',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                        color: _TeachOSColors.textDark,
                      ),
                    ),
                    subtitle: Text(
                      tempTo != null
                          ? tempTo!.toIso8601String().split('T')[0]
                          : 'Not set',
                      style: const TextStyle(color: _TeachOSColors.textGrey),
                    ),
                    trailing: const Icon(
                      Icons.edit_calendar_rounded,
                      color: _TeachOSColors.primary,
                    ),
                    onTap: () async {
                      final picked = await showDatePicker(
                        context: context,
                        initialDate: tempTo ?? DateTime.now(),
                        firstDate: DateTime(2020),
                        lastDate: DateTime(2030),
                        builder: (context, child) {
                          return Theme(
                            data: Theme.of(context).copyWith(
                              colorScheme: const ColorScheme.light(
                                primary: _TeachOSColors.primary,
                                onPrimary: Colors.white,
                                onSurface: _TeachOSColors.textDark,
                              ),
                            ),
                            child: child!,
                          );
                        },
                      );
                      if (picked != null) setModalState(() => tempTo = picked);
                    },
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text(
                    'Cancel',
                    style: TextStyle(
                      color: _TeachOSColors.textGrey,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _TeachOSColors.primary,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    elevation: 0,
                  ),
                  onPressed: () {
                    setState(() {
                      _fromDate = tempFrom;
                      _toDate = tempTo;
                    });
                    Navigator.pop(context);
                  },
                  child: const Text(
                    'Apply',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final activeDates = _filteredDates;
    final activeStudentIds = _filteredStudentIds;

    return Scaffold(
      backgroundColor: _TeachOSColors.background,
      resizeToAvoidBottomInset: false,
      appBar: AppBar(
        title: const Text(
          'Attendance Logs Matrix',
          style: TextStyle(
            fontWeight: FontWeight.bold,
            fontSize: 18,
            color: _TeachOSColors.textDark,
          ),
        ),
        backgroundColor: _TeachOSColors.background,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        iconTheme: const IconThemeData(color: _TeachOSColors.textDark),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Divider(height: 1, thickness: 1, color: _TeachOSColors.border),
        ),
        actions: [
          if (_isExporting)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16.0),
              child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                  color: _TeachOSColors.primary,
                  strokeWidth: 2,
                ),
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: IconButton(
                icon: const Icon(
                  Icons.file_download_outlined,
                  color: _TeachOSColors.textDark,
                ),
                tooltip: 'Export Matrix Data',
                onPressed: _showExportMonthPicker,
              ),
            ),
        ],
      ),
      body: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: 16.0,
              vertical: 12.0,
            ),
            color: _TeachOSColors.background,
            child: Column(
              children: [
                DropdownButtonFormField<String>(
                  decoration: _buildInputDecoration(
                    labelText: 'Select Class/Section',
                  ),
                  dropdownColor: Colors.white,
                  value: _selectedSectionId,
                  items: _sections.map((sec) {
                    return DropdownMenuItem(
                      value: sec['id'] as String,
                      child: Text(
                        '${sec['name']} (Grade ${sec['grade_level']})',
                      ),
                    );
                  }).toList(),
                  onChanged: (val) {
                    if (val != null) {
                      _selectedSectionId = val;
                      _loadHistoricalMatrix();
                    }
                  },
                ),
                const SizedBox(height: 12),
                TextField(
                  decoration: _buildInputDecoration(
                    labelText: 'Search Student Name...',
                    prefixIcon: const Icon(
                      Icons.search_rounded,
                      size: 18,
                      color: _TeachOSColors.textGrey,
                    ),
                  ),
                  onChanged: (val) => setState(() => _searchQuery = val),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        value: _selectedGenderFilter,
                        dropdownColor: Colors.white,
                        decoration: _buildInputDecoration(
                          labelText: 'Gender View',
                        ),
                        items: const [
                          DropdownMenuItem(
                            value: 'All',
                            child: Text('Show All'),
                          ),
                          DropdownMenuItem(
                            value: 'Male',
                            child: Text('Boys Only'),
                          ),
                          DropdownMenuItem(
                            value: 'Female',
                            child: Text('Girls Only'),
                          ),
                        ],
                        onChanged: (val) =>
                            setState(() => _selectedGenderFilter = val!),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        value: _sortBy,
                        dropdownColor: Colors.white,
                        decoration: _buildInputDecoration(
                          labelText: 'Grouping',
                        ),
                        items: const [
                          DropdownMenuItem(
                            value: 'gender',
                            child: Text('Grouped'),
                          ),
                          DropdownMenuItem(value: 'name', child: Text('Plain')),
                        ],
                        onChanged: (val) => setState(() => _sortBy = val!),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: const Icon(
                          Icons.calendar_today_rounded,
                          size: 16,
                          color: _TeachOSColors.textGrey,
                        ),
                        label: Text(
                          _fromDate == null && _toDate == null
                              ? 'Date Range'
                              : '${_fromDate != null ? _fromDate!.toIso8601String().split('T')[0] : 'Start'} → ${_toDate != null ? _toDate!.toIso8601String().split('T')[0] : 'End'}',
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13,
                            color: _TeachOSColors.textDark,
                          ),
                        ),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            vertical: 14,
                            horizontal: 12,
                          ),
                          side: const BorderSide(color: _TeachOSColors.border),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: _showDateFilterModal,
                      ),
                    ),
                    if (_fromDate != null || _toDate != null) ...[
                      const SizedBox(width: 8),
                      IconButton(
                        icon: const Icon(
                          Icons.clear_rounded,
                          size: 20,
                          color: _TeachOSColors.absentText,
                        ),
                        onPressed: () => setState(() {
                          _fromDate = null;
                          _toDate = null;
                        }),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
          Divider(height: 1, thickness: 1, color: _TeachOSColors.border),
          Expanded(
            child: _isLoading
                ? const Center(
                    child: CircularProgressIndicator(
                      color: _TeachOSColors.primary,
                    ),
                  )
                : activeStudentIds.isEmpty
                ? const Center(
                    child: Text(
                      'No records found.',
                      style: TextStyle(
                        color: _TeachOSColors.textGrey,
                        fontSize: 15,
                      ),
                    ),
                  )
                : InteractiveScrollGrid(
                    activeDates: activeDates,
                    activeStudentIds: activeStudentIds,
                    studentIdToName: _studentIdToName,
                    matrixData: _matrixData,
                  ),
          ),
        ],
      ),
    );
  }
}

class InteractiveScrollGrid extends StatelessWidget {
  final List<String> activeDates;
  final List<String> activeStudentIds;
  final Map<String, String> studentIdToName;
  final Map<String, Map<String, String>> matrixData;

  const InteractiveScrollGrid({
    super.key,
    required this.activeDates,
    required this.activeStudentIds,
    required this.studentIdToName,
    required this.matrixData,
  });

  @override
  Widget build(BuildContext context) {
    const double rowHeight = 50.0;
    const double headingHeight = 44.0;

    return SingleChildScrollView(
      scrollDirection: Axis.vertical,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // STICKY SIDE: Student names and dynamic group headers
          Container(
            decoration: const BoxDecoration(
              border: Border(
                right: BorderSide(color: _TeachOSColors.border, width: 1.0),
              ),
            ),
            child: DataTable(
              headingRowColor: WidgetStateProperty.all(Colors.grey.shade50),
              headingRowHeight: headingHeight,
              dataRowHeight: rowHeight,
              horizontalMargin: 16,
              columnSpacing: 0,
              border: const TableBorder(
                horizontalInside: BorderSide(
                  color: _TeachOSColors.border,
                  width: 0.5,
                ),
              ),
              columns: const [
                DataColumn(
                  label: Text(
                    'Student Name',
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: _TeachOSColors.textGrey,
                      fontSize: 13,
                    ),
                  ),
                ),
              ],
              rows: activeStudentIds.map((studentId) {
                if (studentId.startsWith('HEADER_')) {
                  String label = studentId == 'HEADER_BOYS'
                      ? 'Boys'
                      : (studentId == 'HEADER_GIRLS' ? 'Girls' : 'Unassigned');
                  Color bgSurface = studentId == 'HEADER_BOYS'
                      ? _TeachOSColors.boyBg
                      : studentId == 'HEADER_GIRLS'
                      ? _TeachOSColors.girlBg
                      : _TeachOSColors.unassignedBg;
                  Color textColor = studentId == 'HEADER_BOYS'
                      ? _TeachOSColors.boyBlue
                      : studentId == 'HEADER_GIRLS'
                      ? _TeachOSColors.girlPink
                      : _TeachOSColors.unassignedText;

                  return DataRow(
                    color: WidgetStateProperty.all(bgSurface),
                    cells: [
                      DataCell(
                        Text(
                          label,
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: textColor,
                            fontSize: 12,
                            letterSpacing: 0.5,
                          ),
                        ),
                      ),
                    ],
                  );
                }

                return DataRow(
                  cells: [
                    DataCell(
                      Text(
                        studentIdToName[studentId] ?? 'Unknown',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          color: _TeachOSColors.textDark,
                        ),
                      ),
                    ),
                  ],
                );
              }).toList(),
            ),
          ),

          // SCROLLABLE SIDE: Dates and total scores matrices
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                headingRowColor: WidgetStateProperty.all(Colors.grey.shade50),
                headingRowHeight: headingHeight,
                dataRowHeight: rowHeight,
                horizontalMargin: 12,
                columnSpacing: 20,
                border: const TableBorder(
                  horizontalInside: BorderSide(
                    color: _TeachOSColors.border,
                    width: 0.5,
                  ),
                  verticalInside: BorderSide(
                    color: _TeachOSColors.border,
                    width: 0.5,
                  ),
                ),
                columns: [
                  ...activeDates.map(
                    (date) => DataColumn(
                      label: Center(
                        child: Text(
                          date.length >= 10 ? date.substring(5, 10) : date,
                          style: const TextStyle(
                            fontWeight: FontWeight.w600,
                            color: _TeachOSColors.textGrey,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const DataColumn(
                    label: Center(
                      child: Text(
                        'Pres.',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: _TeachOSColors.presentText,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ),
                  const DataColumn(
                    label: Center(
                      child: Text(
                        'Abs.',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: _TeachOSColors.absentText,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ),
                ],
                rows: activeStudentIds.map((studentId) {
                  if (studentId.startsWith('HEADER_')) {
                    Color bgSurface = studentId == 'HEADER_BOYS'
                        ? _TeachOSColors.boyBg
                        : studentId == 'HEADER_GIRLS'
                        ? _TeachOSColors.girlBg
                        : _TeachOSColors.unassignedBg;
                    return DataRow(
                      color: WidgetStateProperty.all(bgSurface),
                      cells: [
                        ...activeDates.map(
                          (_) => const DataCell(SizedBox.shrink()),
                        ),
                        const DataCell(SizedBox.shrink()),
                        const DataCell(SizedBox.shrink()),
                      ],
                    );
                  }

                  int presentSum = 0;
                  int absentSum = 0;

                  final dateCells = activeDates.map((date) {
                    final status = matrixData[studentId]?[date] ?? '-';
                    Color txtColor = _TeachOSColors.textGrey;
                    Color bgColor = Colors.transparent;

                    if (status == 'PRESENT') {
                      presentSum++;
                      txtColor = _TeachOSColors.presentText;
                      bgColor = _TeachOSColors.presentBg;
                    } else if (status == 'ABSENT') {
                      absentSum++;
                      txtColor = _TeachOSColors.absentText;
                      bgColor = _TeachOSColors.absentBg;
                    }

                    return DataCell(
                      Container(
                        alignment: Alignment.center,
                        color: bgColor,
                        child: Text(
                          status == 'PRESENT'
                              ? 'P'
                              : status == 'ABSENT'
                              ? 'A'
                              : '-',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: txtColor,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    );
                  }).toList();

                  return DataRow(
                    cells: [
                      ...dateCells,
                      DataCell(
                        Center(
                          child: Text(
                            '$presentSum',
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              color: _TeachOSColors.presentText,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ),
                      DataCell(
                        Center(
                          child: Text(
                            '$absentSum',
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              color: _TeachOSColors.absentText,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ),
                    ],
                  );
                }).toList(),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
