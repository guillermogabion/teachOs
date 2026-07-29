import 'package:flutter/material.dart';
import 'models/student_model.dart';
import 'repositories/student_repository.dart';

// ─── TeachOS Brand Palette ──────────────────────────────────────────────────
class _TeachOSColors {
  static const primary = Color(0xFF5352ED); // TeachOS Indigo
  static const primarySoft = Color(0xFFE4E4FB);
  static const textDark = Color(0xFF101828);
  static const textGrey = Color(0xFF667085);
  static const border = Color(0xFFEAECF0);
  static const background = Colors.white;
  static const warning = Color(0xFFF59E0B);
  static const warningBg = Color(0xFFFEF3C7);
}
// ─────────────────────────────────────────────────────────────────────────────

class AddStudentScreen extends StatefulWidget {
  final Student? studentToEdit;

  const AddStudentScreen({super.key, this.studentToEdit});

  @override
  State<AddStudentScreen> createState() => _AddStudentScreenState();
}

class _AddStudentScreenState extends State<AddStudentScreen> {
  final _formKey = GlobalKey<FormState>();
  final _repo = StudentRepository();

  late TextEditingController _nameController;
  late TextEditingController _parentContactController;
  late TextEditingController _addressController;
  late TextEditingController _middleNameController;
  late TextEditingController _birthdateController;

  String? _selectedGender;
  bool get isEditMode => widget.studentToEdit != null;
  bool _requireExtraData = false;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(
      text: widget.studentToEdit?.fullName ?? '',
    );
    _parentContactController = TextEditingController(
      text: widget.studentToEdit?.parentContact ?? '',
    );
    _addressController = TextEditingController(
      text: widget.studentToEdit?.address ?? '',
    );
    _middleNameController = TextEditingController(
      text: widget.studentToEdit?.middleName ?? '',
    );
    _birthdateController = TextEditingController(
      text: widget.studentToEdit?.birthdate ?? '',
    );
    _selectedGender = widget.studentToEdit?.gender;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _parentContactController.dispose();
    _addressController.dispose();
    _middleNameController.dispose();
    _birthdateController.dispose();
    super.dispose();
  }

  Future<void> _selectBirthdate() async {
    DateTime initialDate = DateTime.now().subtract(
      const Duration(days: 365 * 6),
    );
    if (_birthdateController.text.isNotEmpty) {
      try {
        initialDate = DateTime.parse(_birthdateController.text);
      } catch (_) {}
    }

    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: initialDate,
      firstDate: DateTime(1990),
      lastDate: DateTime.now(),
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

    if (picked != null) {
      setState(() {
        _birthdateController.text = picked.toString().split(' ')[0];
      });
    }
  }

  void _saveStudent() async {
    if (_formKey.currentState!.validate()) {
      if (!isEditMode && !_requireExtraData) {
        final duplicates = await _repo.checkPotentialDuplicates(
          _nameController.text.trim(),
          _parentContactController.text.trim(),
        );

        if (duplicates.isNotEmpty) {
          _showDuplicateModal(duplicates.first);
          return;
        }
      }

      final student = Student(
        id: isEditMode ? widget.studentToEdit!.id : null,
        fullName: _nameController.text.trim(),
        middleName: _middleNameController.text.trim(),
        birthdate: _birthdateController.text.trim(),
        gender: _selectedGender,
        parentContact: _parentContactController.text.trim(),
        address: _addressController.text.trim(),
      );

      if (isEditMode) {
        await _repo.updateStudent(student);
      } else {
        await _repo.insertStudent(student);
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              isEditMode
                  ? 'Record updated successfully!'
                  : 'Student registered successfully!',
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
            ),
            backgroundColor: _TeachOSColors.textDark,
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
            margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          ),
        );
        Navigator.pop(context, true);
      }
    }
  }

  void _showDuplicateModal(Student duplicateRecord) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext context) {
        return AlertDialog(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          title: Row(
            children: const [
              Icon(
                Icons.warning_amber_rounded,
                color: _TeachOSColors.warning,
                size: 24,
              ),
              SizedBox(width: 8),
              Text(
                'Data Already Exists',
                style: TextStyle(
                  fontSize: 18,
                  color: _TeachOSColors.textDark,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'A student matching these details is already in the database:',
                style: TextStyle(
                  fontSize: 14,
                  color: _TeachOSColors.textGrey,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 16),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: _TeachOSColors.warningBg,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: _TeachOSColors.warning.withOpacity(0.3),
                    width: 1,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Name: ${duplicateRecord.fullName}',
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 14,
                        color: _TeachOSColors.textDark,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Contact: ${duplicateRecord.parentContact}',
                      style: const TextStyle(
                        fontSize: 13,
                        color: _TeachOSColors.textGrey,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                'Is this a different person? If yes, click below to supply unique identifying credentials.',
                style: TextStyle(
                  fontSize: 14,
                  color: _TeachOSColors.textGrey,
                  height: 1.4,
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text(
                'No, cancel',
                style: TextStyle(
                  color: _TeachOSColors.textGrey,
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            ElevatedButton(
              onPressed: () {
                Navigator.of(context).pop();
                setState(() {
                  _requireExtraData = true;
                });
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: _TeachOSColors.primary,
                foregroundColor: Colors.white,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
              ),
              child: const Text(
                'Yes, add new person',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        );
      },
    );
  }

  InputDecoration _buildInputDecoration(
    String label, {
    IconData? icon,
    Color? focusColor,
  }) {
    final activeFocusColor = focusColor ?? _TeachOSColors.primary;
    return InputDecoration(
      labelText: label,
      labelStyle: const TextStyle(fontSize: 14, color: _TeachOSColors.textGrey),
      floatingLabelStyle: TextStyle(
        fontSize: 14,
        color: activeFocusColor,
        fontWeight: FontWeight.w500,
      ),
      prefixIcon: icon != null
          ? Icon(icon, color: _TeachOSColors.textGrey, size: 20)
          : null,
      filled: true,
      fillColor: Colors.white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: _TeachOSColors.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: _TeachOSColors.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: activeFocusColor, width: 1.5),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Colors.redAccent, width: 1),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Colors.redAccent, width: 1.5),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _TeachOSColors.background,
      appBar: AppBar(
        backgroundColor: _TeachOSColors.background,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        titleSpacing: 0,
        leading: IconButton(
          icon: const Icon(
            Icons.arrow_back,
            size: 22,
            color: _TeachOSColors.textDark,
          ),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          isEditMode ? 'Edit Student Details' : 'Register New Student',
          style: const TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.bold,
            color: _TeachOSColors.textDark,
          ),
        ),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Divider(height: 1, thickness: 1, color: _TeachOSColors.border),
        ),
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 24.0),
          children: [
            TextFormField(
              controller: _nameController,
              style: const TextStyle(
                fontSize: 15,
                color: _TeachOSColors.textDark,
              ),
              decoration: _buildInputDecoration(
                'Full Name',
                icon: Icons.person_outline_rounded,
              ),
              validator: (v) =>
                  v == null || v.isEmpty ? 'Name is required' : null,
            ),
            const SizedBox(height: 16),

            if (_requireExtraData) ...[
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: _TeachOSColors.warningBg,
                  border: Border.all(
                    color: _TeachOSColors.warning.withOpacity(0.3),
                    width: 1,
                  ),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: const [
                        Icon(
                          Icons.info_outline_rounded,
                          color: _TeachOSColors.warning,
                          size: 20,
                        ),
                        SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Verification Details Required',
                            style: TextStyle(
                              color: _TeachOSColors.textDark,
                              fontSize: 14,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: _middleNameController,
                      style: const TextStyle(
                        fontSize: 15,
                        color: _TeachOSColors.textDark,
                      ),
                      decoration: _buildInputDecoration(
                        'Complete Middle Name',
                        focusColor: _TeachOSColors.warning,
                      ),
                      validator: (v) => v == null || v.isEmpty
                          ? 'Middle name is required for unique verification'
                          : null,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _birthdateController,
                      readOnly: true,
                      onTap: _selectBirthdate,
                      style: const TextStyle(
                        fontSize: 15,
                        color: _TeachOSColors.textDark,
                      ),
                      decoration: _buildInputDecoration(
                        'Birthdate (YYYY-MM-DD)',
                        icon: Icons.calendar_today_rounded,
                        focusColor: _TeachOSColors.warning,
                      ),
                      validator: (v) => v == null || v.isEmpty
                          ? 'Birthdate is required for unique verification'
                          : null,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
            ],

            DropdownButtonFormField<String>(
              value: _selectedGender,
              style: const TextStyle(
                fontSize: 15,
                color: _TeachOSColors.textDark,
              ),
              dropdownColor: Colors.white,
              icon: const Icon(
                Icons.keyboard_arrow_down,
                color: _TeachOSColors.textGrey,
              ),
              decoration: _buildInputDecoration(
                'Gender',
                icon: Icons.wc_rounded,
              ),
              items: const [
                DropdownMenuItem(value: 'Male', child: Text('Male')),
                DropdownMenuItem(value: 'Female', child: Text('Female')),
              ],
              onChanged: (value) => setState(() => _selectedGender = value),
              validator: (v) =>
                  v == null || v.isEmpty ? 'Please select a gender' : null,
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _parentContactController,
              style: const TextStyle(
                fontSize: 15,
                color: _TeachOSColors.textDark,
              ),
              decoration: _buildInputDecoration(
                'Parent/Guardian Contact',
                icon: Icons.phone_outlined,
              ),
              keyboardType: TextInputType.phone,
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _addressController,
              style: const TextStyle(
                fontSize: 15,
                color: _TeachOSColors.textDark,
              ),
              decoration: _buildInputDecoration(
                'Home Address',
                icon: Icons.home_outlined,
              ),
              maxLines: 2,
            ),
            const SizedBox(height: 32),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: _saveStudent,
                style: ElevatedButton.styleFrom(
                  backgroundColor: _TeachOSColors.primary,
                  foregroundColor: Colors.white,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  padding: const EdgeInsets.symmetric(vertical: 16),
                ),
                child: Text(
                  isEditMode
                      ? 'Update Database Record'
                      : _requireExtraData
                      ? 'Save Verified Record'
                      : 'Save Student Record',
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
