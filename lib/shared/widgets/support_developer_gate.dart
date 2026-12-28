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
import 'prompt_dialog.dart';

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
  String? _copied;
  bool _interacted = false;
  Timer? _copiedTimer;

  @override
  void dispose() {
    _copiedTimer?.cancel();
    super.dispose();
  }

  void _markInteracted() {
    _interacted = true;
    unawaited(widget.service?.markInteracted());
  }

  /// Copies [value] and says so on the [method]'s own row: a snack bar would
  /// open underneath the dialog.
  Future<void> _copy(String method, String value) async {
    await Clipboard.setData(ClipboardData(text: value));
    _markInteracted();
    if (!mounted) return;
    setState(() => _copied = method);
    _copiedTimer?.cancel();
    _copiedTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copied = null);
    });
  }

  /// Opens [uri], or copies [value] when nothing on the phone can. With
  /// [copyFirst] the value is copied either way, for a page that cannot carry
  /// it.
  Future<void> _open(
    String method,
    Uri uri,
    String value, {
    bool copyFirst = false,
  }) async {
    _markInteracted();
    if (copyFirst) await _copy(method, value);
    var opened = false;
    try {
      opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      // Copied below instead.
    }
    if (!opened && !copyFirst) await _copy(method, value);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    void close() => Navigator.of(context).pop(_interacted);

    _PaymentRow row(
      String method,
      Widget logo,
      String detail,
      String value, {
      Uri? uri,
      bool copyFirst = false,
    }) => _PaymentRow(
      logo: logo,
      title: method,
      detail: detail,
      copied: _copied == method,
      onCopy: () => unawaited(_copy(method, value)),
      onOpen: uri == null
          ? null
          : () => unawaited(_open(method, uri, value, copyFirst: copyFirst)),
    );

    return PromptDialog(
      title: context.tr('Support the developer'),
      message: context.tr(
        'FocusForge is free, with no ads. If it helps you study, you can help keep it going.',
      ),
      onClose: close,
      greet: (pip) => pip.wave(),
      children: [
        Material(
          color: cs.surfaceContainerLow,
          borderRadius: BorderRadius.circular(Radii.card),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              row(
                'UPI',
                const _UpiLogo(),
                SupportPromptService.upiId,
                SupportPromptService.upiId,
              ),
              const _RowDivider(),
              row(
                'PayPal',
                const _PayPalLogo(),
                'paypal.me/MufasaZx',
                SupportPromptService.paypalUrl,
                uri: SupportPromptService.paypalUri,
              ),
              const _RowDivider(),
              row(
                'Ko-fi',
                const _KofiLogo(),
                'ko-fi.com/sudeepxz',
                SupportPromptService.kofiUrl,
                uri: SupportPromptService.kofiUri,
              ),
              const _RowDivider(),
              // Binance has no link for a Pay ID, so the ID is copied for
              // pasting once the app is open.
              row(
                'Binance Pay',
                const _BinanceLogo(),
                'ID: ${SupportPromptService.binanceId}',
                SupportPromptService.binanceId,
                uri: SupportPromptService.binanceUri,
                copyFirst: true,
              ),
            ],
          ),
        ),
        const SizedBox(height: Gap.md),
        Text(
          context.tr('Every feature stays free, with or without support.'),
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(color: cs.onSurfaceVariant),
        ),
        const SizedBox(height: Gap.xs),
        TextButton(
          style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
          onPressed: close,
          child: Text(
            context.tr(widget.showLaterButton ? 'Maybe later' : 'Close'),
          ),
        ),
      ],
    );
  }
}

class _RowDivider extends StatelessWidget {
  const _RowDivider();

  @override
  Widget build(BuildContext context) => Divider(
    height: 1,
    indent: Gap.lg + 38 + Gap.md,
    color: Theme.of(context).colorScheme.outlineVariant.withValues(alpha: .5),
  );
}

/// One way to pay. The whole row acts: it opens the page when there is one,
/// and copies the ID when there is not. A page can also be copied, from the
/// button at the end.
class _PaymentRow extends StatelessWidget {
  const _PaymentRow({
    required this.logo,
    required this.title,
    required this.detail,
    required this.copied,
    required this.onCopy,
    this.onOpen,
  });

  final Widget logo;
  final String title;
  final String detail;
  final bool copied;
  final VoidCallback onCopy;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final reduce = MediaQuery.disableAnimationsOf(context);
    return InkWell(
      onTap: onOpen ?? onCopy,
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(
          Gap.lg,
          Gap.sm,
          Gap.xs,
          Gap.sm,
        ),
        child: Row(
          children: [
            ExcludeSemantics(child: logo),
            const SizedBox(width: Gap.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: tt.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  Semantics(
                    liveRegion: copied,
                    child: AnimatedSwitcher(
                      duration: reduce ? Duration.zero : Motion.base,
                      layoutBuilder: (current, previous) => Stack(
                        alignment: AlignmentDirectional.centerStart,
                        children: [...previous, ?current],
                      ),
                      // A payment ID is never cut short: it shrinks to fit.
                      child: FittedBox(
                        key: ValueKey(copied),
                        fit: BoxFit.scaleDown,
                        alignment: AlignmentDirectional.centerStart,
                        child: Text(
                          copied ? context.tr('{0} copied', [title]) : detail,
                          maxLines: 1,
                          style: tt.bodySmall?.copyWith(
                            color: copied ? cs.primary : cs.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: context.tr('Copy {0}', [title]),
              onPressed: onCopy,
              icon: AnimatedSwitcher(
                duration: reduce ? Duration.zero : Motion.quick,
                child: Icon(
                  copied ? Icons.check_rounded : Icons.copy_rounded,
                  key: ValueKey(copied),
                  size: 20,
                  color: copied ? cs.primary : cs.onSurfaceVariant,
                ),
              ),
            ),
            if (onOpen != null)
              ExcludeSemantics(
                child: Padding(
                  padding: const EdgeInsetsDirectional.only(end: Gap.md),
                  child: Icon(
                    Icons.open_in_new_rounded,
                    size: 20,
                    color: cs.primary,
                  ),
                ),
              ),
          ],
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
