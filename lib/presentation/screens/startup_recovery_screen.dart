import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../theme/app_page_route.dart';
import '../widgets/stitch_header.dart';
import '../widgets/tactile_press.dart';

/// Recoverable startup screen shown when stored local settings fail to load.
///
/// Preserves existing stored data on disk without silently resetting rules or
/// syncing an empty configuration to Android.
class StartupRecoveryScreen extends StatefulWidget {
  final Future<Widget> Function() onRetry;

  const StartupRecoveryScreen({
    super.key,
    required this.onRetry,
  });

  @override
  State<StartupRecoveryScreen> createState() => _StartupRecoveryScreenState();
}

class _StartupRecoveryScreenState extends State<StartupRecoveryScreen> {
  bool _isRetrying = false;
  String? _retryError;

  Future<void> _handleRetry() async {
    if (_isRetrying) return;
    setState(() {
      _isRetrying = true;
      _retryError = null;
    });
    try {
      final next = await widget.onRetry();
      if (!mounted) return;
      if (next is StartupRecoveryScreen) {
        setState(() {
          _isRetrying = false;
          _retryError =
              'Stored settings still could not be read. Your saved data was left untouched.';
        });
        return;
      }
      Navigator.of(context).pushAndRemoveUntil(
        AppPageRoute(builder: (_) => next),
        (route) => false,
      );
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isRetrying = false;
        _retryError =
            'Stored settings still could not be read. Your saved data was left untouched.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: colorScheme.surface,
      appBar: const StitchHeader(title: 'Startup Recovery'),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
              children: [
                const SizedBox(height: 12),
                Center(
                  child: Container(
                    width: 64,
                    height: 64,
                    decoration: BoxDecoration(
                      color: colorScheme.errorContainer,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.warning_amber_rounded,
                      size: 32,
                      color: colorScheme.onErrorContainer,
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                Text(
                  'Could not load saved settings',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.newsreader(
                    fontSize: 24,
                    fontWeight: FontWeight.w600,
                    color: colorScheme.onSurface,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  'Notiflow detected unreadable local preference data during startup. Your existing rules, categories, and VIP entries were kept intact and were not overwritten.',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 14,
                    height: 1.5,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                if (_retryError != null) ...[
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: colorScheme.errorContainer,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      _retryError!,
                      textAlign: TextAlign.center,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 13,
                        color: colorScheme.onErrorContainer,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 24),
                TactilePress(
                  pressedScale: 0.97,
                  child: ElevatedButton(
                    key: const ValueKey('startup-recovery-retry'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: colorScheme.primary,
                      foregroundColor: colorScheme.onPrimary,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 14,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    onPressed: _isRetrying ? null : _handleRetry,
                    child: _isRetrying
                        ? SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: colorScheme.onPrimary,
                            ),
                          )
                        : const Text(
                            'Retry Startup',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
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
