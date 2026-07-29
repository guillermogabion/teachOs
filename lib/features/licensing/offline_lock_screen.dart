import 'package:flutter/material.dart';
import './license_service.dart';

class OfflineLockScreen extends StatefulWidget {
  const OfflineLockScreen({super.key});

  @override
  State<OfflineLockScreen> createState() => _OfflineLockScreenState();
}

class _OfflineLockScreenState extends State<OfflineLockScreen> {
  bool _isLoading = false;
  String? _error;

  static const _tealMid = Color(0xFF0F6E56);
  static const _tealSurf = Color(0xFFEAF8F3);
  static const _redText = Color(0xFFA32D2D);

  Future<void> _attemptValidation() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });

    final success = await LicenseService.instance.revalidate();

    if (!mounted) return;

    if (!success) {
      setState(() {
        _isLoading = false;
        _error =
            "Could not reach the server. Please check your WiFi or mobile data and try again.";
      });
    }
    // If success is true, LicenseService triggers notifyListeners() which will
    // automatically unmount this screen via the wrapper we build in Step 3.
  }

  @override
  Widget build(BuildContext context) {
    // WillPopScope (or PopScope in newer Flutter) prevents the Android back button
    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: Colors.white,
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32.0),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  width: 80,
                  height: 80,
                  decoration: const BoxDecoration(
                    color: _tealSurf,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.wifi_off_rounded,
                    color: _tealMid,
                    size: 40,
                  ),
                ),
                const SizedBox(height: 24),
                const Text(
                  'Connection Required',
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                    color: Colors.black87,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 12),
                const Text(
                  'It has been more than 15 days since teachOS verified your license. Please connect to the internet to continue using premium features.',
                  style: TextStyle(
                    fontSize: 15,
                    color: Colors.black54,
                    height: 1.5,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 32),

                if (_error != null) ...[
                  Text(
                    _error!,
                    style: const TextStyle(color: _redText, fontSize: 13),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 20),
                ],

                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _isLoading ? null : _attemptValidation,
                    style: FilledButton.styleFrom(
                      backgroundColor: _tealMid,
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: _isLoading
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.5,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.refresh_rounded),
                    label: Text(
                      _isLoading ? 'Verifying...' : 'Verify License',
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
