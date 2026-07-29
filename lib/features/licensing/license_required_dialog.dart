import 'package:flutter/material.dart';
import './license_service.dart';

/// Shown when the user taps a feature that isn't unlocked yet.
/// Returns `true` via the navigator result if activation succeeded.
class LicenseRequiredDialog extends StatefulWidget {
  final String featureName;

  const LicenseRequiredDialog({super.key, required this.featureName});

  static Future<bool?> show(
    BuildContext context, {
    required String featureName,
  }) {
    return showDialog<bool>(
      context: context,
      builder: (_) => LicenseRequiredDialog(featureName: featureName),
    );
  }

  @override
  State<LicenseRequiredDialog> createState() => _LicenseRequiredDialogState();
}

class _LicenseRequiredDialogState extends State<LicenseRequiredDialog> {
  final _keyController = TextEditingController();
  final _emailController = TextEditingController(); // Added Email Controller
  bool _activating = false;
  String? _error;

  static const _tealMid = Color(0xFF0F6E56);
  static const _tealSurf = Color(0xFFEAF8F3);
  static const _grayText = Color(0xFF444441);

  @override
  void dispose() {
    _keyController.dispose();
    _emailController.dispose(); // Dispose the new controller
    super.dispose();
  }

  Future<void> _handleActivate() async {
    setState(() {
      _activating = true;
      _error = null;
    });

    // Pass both the key and the email to the updated service method
    final errorMessage = await LicenseService.instance.activateWithKey(
      _keyController.text,
      _emailController.text,
    );

    if (!mounted) return;

    // If errorMessage is null, activation was successful
    if (errorMessage == null) {
      Navigator.of(context).pop(true);
    } else {
      // Show the specific error message returned by the service
      setState(() {
        _activating = false;
        _error = errorMessage;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      elevation: 4,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 32, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: const BoxDecoration(
                color: _tealSurf,
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.workspace_premium_rounded,
                color: _tealMid,
                size: 32,
              ),
            ),
            const SizedBox(height: 20),

            const Text(
              'Premium Feature',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w700,
                color: Colors.black87,
                letterSpacing: -0.3,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),

            Text(
              '${widget.featureName} is exclusive to the licensed version of teachOS. Enter your details below to unlock it.',
              style: const TextStyle(
                fontSize: 14,
                color: _grayText,
                height: 1.4,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),

            // --- New Email TextField ---
            TextField(
              controller: _emailController,
              enabled: !_activating,
              keyboardType: TextInputType.emailAddress,
              decoration: InputDecoration(
                labelText: 'Email Address',
                hintText: 'teacher@school.edu',
                hintStyle: TextStyle(color: Colors.grey.shade400),
                prefixIcon: const Icon(
                  Icons.email_rounded,
                  color: _tealMid,
                  size: 20,
                ),
                filled: true,
                fillColor: Colors.grey.shade50,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: Colors.grey.shade300),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: Colors.grey.shade300),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: _tealMid, width: 2),
                ),
                isDense: true,
              ),
            ),
            const SizedBox(height: 12),

            // --- Existing Key TextField ---
            TextField(
              controller: _keyController,
              enabled: !_activating,
              decoration: InputDecoration(
                labelText: 'License Key',
                hintText: 'XXXX-XXXX-XXXX-XXXX',
                hintStyle: TextStyle(color: Colors.grey.shade400),
                prefixIcon: const Icon(
                  Icons.key_rounded,
                  color: _tealMid,
                  size: 20,
                ),
                filled: true,
                fillColor: Colors.grey.shade50,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: Colors.grey.shade300),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: Colors.grey.shade300),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: _tealMid, width: 2),
                ),
                errorText: _error,
                isDense: true,
              ),
            ),
            const SizedBox(height: 28),

            Row(
              children: [
                Expanded(
                  child: TextButton(
                    onPressed: _activating
                        ? null
                        : () => Navigator.of(context).pop(false),
                    style: TextButton.styleFrom(
                      foregroundColor: _grayText,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: const Text(
                      'Later',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 2,
                  child: FilledButton(
                    onPressed: _activating ? null : _handleActivate,
                    style: FilledButton.styleFrom(
                      backgroundColor: _tealMid,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: _activating
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.5,
                              color: Colors.white,
                            ),
                          )
                        : const Text(
                            'Activate',
                            style: TextStyle(fontWeight: FontWeight.w600),
                          ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
