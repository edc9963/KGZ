import 'package:flutter/material.dart';
import 'package:forui/forui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../application/providers.dart';
import '../design_tokens.dart';
import '../widgets/brand_icon.dart';
import '../widgets/common.dart';

class LoginPage extends ConsumerStatefulWidget {
  const LoginPage({
    this.returnPath,
    this.autoSignIn = false,
    this.startupError,
    this.standaloneMode = false,
    super.key,
  });

  final String? returnPath;
  final bool autoSignIn;
  final String? startupError;
  final bool standaloneMode;

  @override
  ConsumerState<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends ConsumerState<LoginPage> {
  bool _loading = false;
  bool _autoSignInStarted = false;

  @override
  void initState() {
    super.initState();
    if (widget.autoSignIn) {
      _autoSignInStarted = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !ref.read(appStoreProvider).isSignedIn) _login();
      });
    }
  }

  Future<void> _login() async {
    if (_loading) return;
    setState(() => _loading = true);
    try {
      await ref.read(appStoreProvider).signIn(returnPath: widget.returnPath);
    } on Object catch (error) {
      if (mounted) {
        showNotice(context, 'LINE 登入失敗：$error', error: true);
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return FScaffold(
      childPad: false,
      child: DecoratedBox(
        decoration: BoxDecoration(
          // The Figma themes' own grounds: a honey-tinted wash fading into
          // the cream page color in light mode ("Warm Meadow"), a faint
          // comet-cyan glow settling into the night-navy page at night
          // ("Stellar Night").
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: isDark
                ? const [Color(0xFF10283A), Color(0xFF0D0E15)]
                : const [Color(0xFFFDF0CF), Color(0xFFFBF6F0)],
          ),
        ),
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1000),
              child: Row(
                children: [
                  if (MediaQuery.sizeOf(context).width >= 800)
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(right: 72),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const BrandIcon(size: 60, borderRadius: 15),
                            const SizedBox(height: 28),
                            Text(
                              '每一筆都清楚，\n每一天都安心。',
                              style: Theme.of(context).textTheme.displaySmall
                                  ?.copyWith(
                                    fontWeight: FontWeight.w900,
                                    height: 1.25,
                                  ),
                            ),
                            const SizedBox(height: AppGap.lg),
                            const Text(
                              '記帳、資產與代訂，一目了然。',
                              style: TextStyle(fontSize: 17, height: 1.7),
                            ),
                          ],
                        ),
                      ),
                    ),
                  SizedBox(
                    width: MediaQuery.sizeOf(context).width >= 800
                        ? 410
                        : MediaQuery.sizeOf(context).width - 48,
                    child: KgzCard(
                      child: Padding(
                        padding: const EdgeInsets.all(32),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              '歡迎使用快記帳',
                              style: Theme.of(context).textTheme.headlineMedium
                                  ?.copyWith(fontWeight: FontWeight.w900),
                            ),
                            const SizedBox(height: AppGap.md),
                            Text(
                              '登入後查看你的財務總覽',
                              style: TextStyle(color: context.colors.textMuted),
                            ),
                            if (widget.startupError case final error?) ...[
                              const SizedBox(height: AppGap.md),
                              Text(
                                error,
                                style: const TextStyle(
                                  color: Colors.redAccent,
                                  fontSize: AppFontSize.small,
                                  height: 1.45,
                                ),
                              ),
                            ],
                            if (widget.autoSignIn && _autoSignInStarted) ...[
                              const SizedBox(height: AppGap.md),
                              Text(
                                '正在透過 LINE 登入，未完成時可點下方重試。',
                                style: TextStyle(
                                  color: context.colors.textMuted,
                                  fontSize: AppFontSize.small,
                                  height: 1.45,
                                ),
                              ),
                            ],
                            if (widget.standaloneMode) ...[
                              const SizedBox(height: AppGap.md),
                              Text(
                                'LINE 授權完成後，系統可能改用一般瀏覽器開啟。'
                                '看到登入完成提示後，可回到已安裝的快記帳；'
                                '若安裝版未同步登入，請在該瀏覽器繼續使用。',
                                style: TextStyle(
                                  color: context.colors.textMuted,
                                  fontSize: AppFontSize.small,
                                  height: 1.45,
                                ),
                              ),
                            ],
                            const SizedBox(height: AppGap.xxxl),
                            // LINE's brand button keeps LINE's own green
                            // (brand guidelines), so it's drawn on
                            // FTappable instead of a themed FButton.
                            FTappable(
                              onPress: _loading ? null : _login,
                              semanticsButton: true,
                              builder: (context, variants, child) =>
                                  DecoratedBox(
                                    decoration: BoxDecoration(
                                      color:
                                          variants.contains(
                                            FTappableVariant.pressed,
                                          )
                                          ? Color.alphaBlend(
                                              Colors.black12,
                                              AppColors.lineGreen,
                                            )
                                          : AppColors.lineGreen,
                                      borderRadius: BorderRadius.circular(AppRadius.md),
                                    ),
                                    child: child,
                                  ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 17,
                                ),
                                child: _loading
                                    ? const Center(
                                        child: SizedBox.square(
                                          dimension: 20,
                                          child: FCircularProgress(),
                                        ),
                                      )
                                    : const Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        children: [
                                          Icon(
                                            Icons.chat_bubble_rounded,
                                            color: Colors.white,
                                          ),
                                          SizedBox(width: AppGap.md),
                                          Text(
                                            '使用 LINE 登入',
                                            style: TextStyle(
                                              color: Colors.white,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                        ],
                                      ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
