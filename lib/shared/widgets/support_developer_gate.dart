import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/theme/app_theme.dart';
import '../../core/localization/app_strings.dart';
import '../../core/providers/app_update_providers.dart';
import '../../core/providers/support_prompt_providers.dart';
import '../../core/services/support_prompt_service.dart';
import '../../features/settings/settings_support.dart';

/// Shows a voluntary "Support the developer" dialog when the app opens and the
/// escalating reminder cooldown has elapsed.
class SupportDeveloperGate extends ConsumerStatefulWidget {
  const SupportDeveloperGate({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<SupportDeveloperGate> createState() =>
      _SupportDeveloperGateState();
}

class _SupportDeveloperGateState extends ConsumerState<SupportDeveloperGate>
    with WidgetsBindingObserver {
  bool _busy = false;
  bool _checkedThisLaunch = false;
  GoRouterDelegate? _router;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final router = GoRouter.maybeOf(context)?.routerDelegate;
    if (router != _router) {
      _router?.removeListener(_scheduleCheck);
      _router = router;
      _router?.addListener(_scheduleCheck);
    }
    if (!_checkedThisLaunch && ModalRoute.isCurrentOf(context) != false) {
      _scheduleCheck();
    }
  }

  @override
  void dispose() {
    _router?.removeListener(_scheduleCheck);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_check());
  }

  bool get _canPrompt {
    if (!mounted || !ref.read(appUpdatePromptAllowedProvider)) return false;
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (lifecycle != null && lifecycle != AppLifecycleState.resumed) {
      return false;
    }
    if (ModalRoute.isCurrentOf(context) == false ||
        Navigator.of(context, rootNavigator: true).canPop()) {
      return false;
    }
    final path = _router?.state.uri.path;
    return path == null ||
        const ['/dashboard', '/shield', '/focus', '/profile'].contains(path);
  }

  void _scheduleCheck() {
    final binding = WidgetsBinding.instance;
    binding.addPostFrameCallback((_) => unawaited(_check()));
    binding.ensureVisualUpdate();
  }

  Future<void> _check() async {
    if (_busy || !_canPrompt) return;
    _busy = true;
    try {
      final service = ref.read(supportPromptServiceProvider);
      final due = await service.shouldPrompt();
      if (!mounted || !due || !_canPrompt) return;
      _checkedThisLaunch = true;
      final interacted = await showSupportDeveloperDialog(
        context,
        service: service,
        showLaterButton: true,
      );
      if (interacted == true) {
        await service.markInteracted();
      } else {
        await service.markDismissed();
      }
    } catch (_) {
      // Never interrupt study flow if checking or displaying fails.
    } finally {
      _busy = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(appUpdatePromptAllowedProvider, (previous, next) {
      if (next && previous != true) _scheduleCheck();
    });
    return widget.child;
  }
}

/// Opens the support dialog. Returns `true` if the user tapped a payment
/// option, or `false`/null if they closed or selected "Maybe later".
Future<bool?> showSupportDeveloperDialog(
  BuildContext context, {
  SupportPromptService? service,
  bool showLaterButton = false,
}) => showDialog<bool>(
  context: context,
  builder: (_) => _SupportDeveloperDialog(
    service: service,
    showLaterButton: showLaterButton,
  ),
);

class _SupportDeveloperDialog extends StatefulWidget {
  const _SupportDeveloperDialog({
    this.service,
    this.showLaterButton = false,
  });

  final SupportPromptService? service;
  final bool showLaterButton;

  @override
  State<_SupportDeveloperDialog> createState() =>
      _SupportDeveloperDialogState();
}

class _SupportDeveloperDialogState extends State<_SupportDeveloperDialog> {
  String? _copiedKey;
  bool _interacted = false;

  void _markInteracted() {
    _interacted = true;
    unawaited(widget.service?.markInteracted());
  }

  Future<void> _copyValue(String key, String value, String message) async {
    await Clipboard.setData(ClipboardData(text: value));
    _markInteracted();
    if (!mounted) return;
    setState(() => _copiedKey = key);
    showAppSnack(context, message);
    Future<void>.delayed(const Duration(seconds: 2), () {
      if (mounted && _copiedKey == key) {
        setState(() => _copiedKey = null);
      }
    });
  }

  Future<void> _openOrCopy(
    String key,
    Uri uri,
    String fallbackCopy,
    String fallbackMessage,
  ) async {
    _markInteracted();
    var opened = false;
    try {
      opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      opened = false;
    }
    if (!opened) {
      await _copyValue(key, fallbackCopy, fallbackMessage);
    }
  }

  Future<void> _openBinance() async {
    await Clipboard.setData(
      const ClipboardData(text: SupportPromptService.binanceId),
    );
    _markInteracted();
    if (mounted) {
      setState(() => _copiedKey = 'binance');
      showAppSnack(
        context,
        context.tr('Binance Pay ID copied — paste it in Binance Pay.'),
      );
      Future<void>.delayed(const Duration(seconds: 2), () {
        if (mounted && _copiedKey == 'binance') {
          setState(() => _copiedKey = null);
        }
      });
    }
    try {
      await launchUrl(
        SupportPromptService.binanceUri,
        mode: LaunchMode.externalApplication,
      );
    } catch (_) {
      // Pay ID is already copied to the clipboard as fallback.
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(Gap.md, Gap.sm, Gap.md, Gap.sm),
          child: Stack(
            children: [
              Positioned(
                top: 0,
                right: 0,
                child: IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: context.tr('Close'),
                  onPressed: () => Navigator.of(context).pop(_interacted),
                  icon: const Icon(Icons.close_rounded),
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(top: Gap.xs),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: cs.primaryContainer,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Icon(
                          Icons.favorite_rounded,
                          size: 22,
                          color: cs.onPrimaryContainer,
                        ),
                      ),
                    ),
                    const SizedBox(height: Gap.sm),
                    Text(
                      context.tr('Support the developer'),
                      textAlign: TextAlign.center,
                      style: tt.titleLarge?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      context.tr(
                        'FocusForge is free, ad-free, and built independently. If it helps you stay focused, please consider supporting its continued development.',
                      ),
                      textAlign: TextAlign.center,
                      style: tt.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                        height: 1.35,
                      ),
                    ),
                    const SizedBox(height: Gap.md),
                    _PaymentOptionTile(
                      logo: const _UpiLogo(),
                      title: 'UPI',
                      subtitle: SupportPromptService.upiId,
                      primaryLabel: _copiedKey == 'upi' ? 'Copied' : 'Copy ID',
                      primaryIcon: _copiedKey == 'upi'
                          ? Icons.check_rounded
                          : Icons.copy_rounded,
                      accent: const Color(0xFF2E7D32),
                      onPrimary: () => unawaited(
                        _copyValue(
                          'upi',
                          SupportPromptService.upiId,
                          context.tr('UPI ID copied to the clipboard.'),
                        ),
                      ),
                      copied: _copiedKey == 'upi',
                    ),
                    const SizedBox(height: 6),
                    _PaymentOptionTile(
                      logo: const _PayPalLogo(),
                      title: 'PayPal',
                      subtitle: 'paypal.me/MufasaZx',
                      primaryLabel: 'Open',
                      primaryIcon: Icons.open_in_new_rounded,
                      accent: const Color(0xFF0070BA),
                      onPrimary: () => unawaited(
                        _openOrCopy(
                          'paypal',
                          SupportPromptService.paypalUri,
                          SupportPromptService.paypalUrl,
                          context.tr('PayPal link copied to the clipboard.'),
                        ),
                      ),
                      onCopy: () => unawaited(
                        _copyValue(
                          'paypal',
                          SupportPromptService.paypalUrl,
                          context.tr('PayPal link copied to the clipboard.'),
                        ),
                      ),
                      copied: _copiedKey == 'paypal',
                    ),
                    const SizedBox(height: 6),
                    _PaymentOptionTile(
                      logo: const _KofiLogo(),
                      title: 'Ko-fi',
                      subtitle: 'ko-fi.com/sudeepxz',
                      primaryLabel: 'Open',
                      primaryIcon: Icons.open_in_new_rounded,
                      accent: const Color(0xFFFF5E5B),
                      onPrimary: () => unawaited(
                        _openOrCopy(
                          'kofi',
                          SupportPromptService.kofiUri,
                          SupportPromptService.kofiUrl,
                          context.tr('Ko-fi link copied to the clipboard.'),
                        ),
                      ),
                      onCopy: () => unawaited(
                        _copyValue(
                          'kofi',
                          SupportPromptService.kofiUrl,
                          context.tr('Ko-fi link copied to the clipboard.'),
                        ),
                      ),
                      copied: _copiedKey == 'kofi',
                    ),
                    const SizedBox(height: 6),
                    _PaymentOptionTile(
                      logo: const _BinanceLogo(),
                      title: 'Binance Pay',
                      subtitle: 'ID: ${SupportPromptService.binanceId}',
                      primaryLabel: _copiedKey == 'binance' ? 'Copied' : 'Open',
                      primaryIcon: _copiedKey == 'binance'
                          ? Icons.check_rounded
                          : Icons.open_in_new_rounded,
                      accent: const Color(0xFFD99E00),
                      onPrimary: () => unawaited(_openBinance()),
                      onCopy: () => unawaited(
                        _copyValue(
                          'binance',
                          SupportPromptService.binanceId,
                          context.tr('Binance Pay ID copied to the clipboard.'),
                        ),
                      ),
                      copied: _copiedKey == 'binance',
                    ),
                    const SizedBox(height: Gap.sm),
                    Text(
                      context.tr('Voluntary support — every feature stays free.'),
                      textAlign: TextAlign.center,
                      style: tt.labelSmall?.copyWith(color: cs.onSurfaceVariant),
                    ),
                    const SizedBox(height: 2),
                    TextButton(
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                      ),
                      onPressed: () => Navigator.of(context).pop(_interacted),
                      child: Text(
                        context.tr(
                          widget.showLaterButton ? 'Maybe later' : 'Close',
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PaymentOptionTile extends StatelessWidget {
  const _PaymentOptionTile({
    required this.logo,
    required this.title,
    required this.subtitle,
    required this.primaryLabel,
    required this.primaryIcon,
    required this.accent,
    required this.onPrimary,
    this.onCopy,
    this.copied = false,
  });

  final Widget logo;
  final String title;
  final String subtitle;
  final String primaryLabel;
  final IconData primaryIcon;
  final Color accent;
  final VoidCallback onPrimary;
  final VoidCallback? onCopy;
  final bool copied;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final dark = Theme.of(context).brightness == Brightness.dark;

    return Material(
      color: cs.surfaceContainerHigh.withValues(alpha: dark ? 0.85 : 0.7),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: (copied ? accent : cs.outlineVariant).withValues(
            alpha: copied ? 0.8 : 0.55,
          ),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onPrimary,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          child: Row(
            children: [
              logo,
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      style: tt.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: tt.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              if (onCopy != null)
                IconButton(
                  tooltip: context.tr('Copy'),
                  visualDensity: VisualDensity.compact,
                  onPressed: onCopy,
                  icon: Icon(
                    copied ? Icons.check_rounded : Icons.copy_rounded,
                    size: 18,
                    color: copied ? accent : cs.onSurfaceVariant,
                  ),
                ),
              const SizedBox(width: 2),
              FilledButton.tonalIcon(
                onPressed: onPrimary,
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  minimumSize: const Size(0, 34),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  backgroundColor: accent.withValues(alpha: dark ? 0.22 : 0.14),
                  foregroundColor: dark
                      ? Color.lerp(accent, Colors.white, 0.35)
                      : Color.lerp(accent, Colors.black, 0.15),
                ),
                icon: Icon(primaryIcon, size: 15),
                label: Text(
                  primaryLabel,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _UpiLogo extends StatelessWidget {
  const _UpiLogo();

  @override
  Widget build(BuildContext context) => Container(
    width: 38,
    height: 38,
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(11),
      border: Border.all(color: Colors.black12),
    ),
    child: CustomPaint(painter: _UpiPainter()),
  );
}

class _UpiPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final orange = Paint()..color = const Color(0xFFED752E);
    final green = Paint()..color = const Color(0xFF097939);

    final left = Path()
      ..moveTo(w * 0.24, h * 0.72)
      ..lineTo(w * 0.44, h * 0.26)
      ..lineTo(w * 0.56, h * 0.50)
      ..lineTo(w * 0.39, h * 0.72)
      ..close();
    final right = Path()
      ..moveTo(w * 0.47, h * 0.72)
      ..lineTo(w * 0.65, h * 0.26)
      ..lineTo(w * 0.78, h * 0.50)
      ..lineTo(w * 0.60, h * 0.72)
      ..close();

    canvas.drawPath(left, orange);
    canvas.drawPath(right, green);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _PayPalLogo extends StatelessWidget {
  const _PayPalLogo();

  @override
  Widget build(BuildContext context) => Container(
    width: 38,
    height: 38,
    decoration: BoxDecoration(
      color: const Color(0xFFF5F7FA),
      borderRadius: BorderRadius.circular(11),
      border: Border.all(color: const Color(0xFF003087).withValues(alpha: 0.14)),
    ),
    child: CustomPaint(painter: _PayPalPainter()),
  );
}

class _PayPalPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final darkBlue = Paint()..color = const Color(0xFF003087);
    final lightBlue = Paint()..color = const Color(0xFF009CDE);

    canvas.save();
    canvas.skew(-0.18, 0);
    // Back "P"
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.33, h * 0.20, w * 0.16, h * 0.54),
        const Radius.circular(3),
      ),
      darkBlue,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.33, h * 0.20, w * 0.36, h * 0.30),
        const Radius.circular(6),
      ),
      darkBlue,
    );
    // Overlapping cyan "P"
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.44, h * 0.33, w * 0.15, h * 0.49),
        const Radius.circular(3),
      ),
      lightBlue,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.44, h * 0.33, w * 0.34, h * 0.28),
        const Radius.circular(6),
      ),
      lightBlue,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _KofiLogo extends StatelessWidget {
  const _KofiLogo();

  @override
  Widget build(BuildContext context) => Container(
    width: 38,
    height: 38,
    decoration: BoxDecoration(
      color: const Color(0xFFFF5E5B),
      borderRadius: BorderRadius.circular(11),
    ),
    child: CustomPaint(painter: _KofiPainter()),
  );
}

class _KofiPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final white = Paint()..color = Colors.white;
    final handle = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.6;
    final heart = Paint()..color = const Color(0xFFFF5E5B);

    // Cup handle
    canvas.drawArc(
      Rect.fromLTWH(w * 0.56, h * 0.37, w * 0.23, h * 0.26),
      -1.57,
      3.14,
      false,
      handle,
    );
    // Cup body
    canvas.drawRRect(
      RRect.fromRectAndCorners(
        Rect.fromLTWH(w * 0.20, h * 0.30, w * 0.48, h * 0.42),
        topLeft: const Radius.circular(3),
        topRight: const Radius.circular(3),
        bottomLeft: const Radius.circular(10),
        bottomRight: const Radius.circular(10),
      ),
      white,
    );
    // Heart inside cup
    final hp = Path()
      ..moveTo(w * 0.44, h * 0.61)
      ..cubicTo(w * 0.30, h * 0.51, w * 0.32, h * 0.39, w * 0.44, h * 0.45)
      ..cubicTo(w * 0.56, h * 0.39, w * 0.58, h * 0.51, w * 0.44, h * 0.61)
      ..close();
    canvas.drawPath(hp, heart);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _BinanceLogo extends StatelessWidget {
  const _BinanceLogo();

  @override
  Widget build(BuildContext context) => Container(
    width: 38,
    height: 38,
    decoration: BoxDecoration(
      color: const Color(0xFF181A20),
      borderRadius: BorderRadius.circular(11),
    ),
    child: CustomPaint(painter: _BinancePainter()),
  );
}

class _BinancePainter extends CustomPainter {
  void _diamond(Canvas canvas, Offset c, double r, Paint paint) {
    final p = Path()
      ..moveTo(c.dx, c.dy - r)
      ..lineTo(c.dx + r, c.dy)
      ..lineTo(c.dx, c.dy + r)
      ..lineTo(c.dx - r, c.dy)
      ..close();
    canvas.drawPath(p, paint);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final r = size.width * 0.30;
    final gold = Paint()..color = const Color(0xFFF0B90B);
    final dark = Paint()..color = const Color(0xFF181A20);

    _diamond(canvas, c, r, gold);
    _diamond(canvas, c, r * 0.55, dark);
    _diamond(canvas, c, r * 0.25, gold);
    // Side squares
    _diamond(canvas, Offset(c.dx - r * 0.90, c.dy), r * 0.22, gold);
    _diamond(canvas, Offset(c.dx + r * 0.90, c.dy), r * 0.22, gold);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
