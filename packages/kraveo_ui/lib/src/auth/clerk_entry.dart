import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'clerk_sessions.dart';
import '../widgets/brand.dart';
import 'package:splyzo_ui/splyzo_ui.dart';

/// Business authorization happens only after [onContinue] checks the backend.
class ClerkEntryScreen extends StatefulWidget {
  const ClerkEntryScreen({
    super.key,
    required this.appName,
    this.onContinue,
    this.onApply,
    this.preview = false,
    this.client,
  });
  final String appName;
  final Future<void> Function()? onContinue;
  final VoidCallback? onApply;
  final bool preview;
  final ClerkSessions? client;
  @override
  State<ClerkEntryScreen> createState() => _ClerkEntryScreenState();
}

class _ClerkEntryScreenState extends State<ClerkEntryScreen> {
  ClerkSessions get client => widget.client ?? ClerkSessions.instance;
  bool busy = false;
  String? message;
  @override
  void initState() {
    super.initState();
    _initialize();
  }

  Future<void> _initialize() async {
    try {
      await client.initialize();
    } catch (_) {
      if (mounted)
        setState(
          () => message = SplyzoLanguageScope.of(
            context,
          ).secureSignCouldConnectCheckInternet,
        );
    }
  }

  Future<void> _run(Future<void> Function() work) async {
    if (busy) return;
    setState(() {
      busy = true;
      message = null;
    });
    try {
      await work();
    } on PlatformException catch (error) {
      if (mounted)
        setState(
          () => message = error.message ??
              SplyzoLanguageScope.of(context).secureSignUnavailable,
        );
    } catch (_) {
      if (mounted)
        setState(
          () => message = SplyzoLanguageScope.of(
            context,
          ).splyzoCouldVerifyAccessCheckConnection,
        );
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _authenticate(String mode) => _run(() async {
        if (await client.authenticate(mode: mode))
          await widget.onContinue?.call();
      });
  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.all(28),
                children: [
                  const KBrandMark(height: 72),
                  const SizedBox(height: 16),
                  Text(
                    widget.appName,
                    style: Theme.of(context).textTheme.headlineLarge,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    widget.preview
                        ? SplyzoLanguageScope.of(
                            context,
                          ).clerkTestAuthenticationPreview
                        : SplyzoLanguageScope.of(context).secureSplyzoAccount,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    widget.preview
                        ? SplyzoLanguageScope.of(
                            context,
                          ).testSignPhoneStagingBackendConfigured
                        : SplyzoLanguageScope.of(
                            context,
                          ).signCreateAccountStoreDeliveryAccess,
                  ),
                  if (widget.preview)
                    Padding(
                      padding: EdgeInsets.symmetric(vertical: 12),
                      child: Text(
                        SplyzoLanguageScope.of(
                          context,
                        ).clerkDevelopmentInstanceBackendUnconfigured,
                      ),
                    ),
                  if (widget.preview)
                    Text(
                      SplyzoLanguageScope.of(
                        context,
                      ).rotateExposedClerkSecretTestingUse,
                    ),
                  const SizedBox(height: 24),
                  ValueListenableBuilder<ClerkIdentity>(
                    valueListenable: client.identity,
                    builder: (context, state, _) => Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          state.signedIn
                              ? SplyzoLanguageScope.of(context).signedClerkLine(
                                  state.email == null ? '' : ': ${state.email}',
                                )
                              : SplyzoLanguageScope.of(context).signed,
                          key: const ValueKey('clerk-session-state'),
                        ),
                        const SizedBox(height: 16),
                        FilledButton(
                          onPressed:
                              busy ? null : () => _authenticate('signInOrUp'),
                          child: Text(
                            busy
                                ? SplyzoLanguageScope.of(context).pleaseWait
                                : SplyzoLanguageScope.of(context).continueClerk,
                          ),
                        ),
                        TextButton(
                          onPressed:
                              busy ? null : () => _authenticate('signUp'),
                          child: Text(
                            SplyzoLanguageScope.of(context).createAccount3,
                          ),
                        ),
                        TextButton(
                          onPressed:
                              busy ? null : () => _authenticate('signIn'),
                          child: Text(
                            SplyzoLanguageScope.of(context).signRecoverPassword,
                          ),
                        ),
                        if (state.signedIn && widget.onContinue != null)
                          OutlinedButton(
                            onPressed:
                                busy ? null : () => _run(widget.onContinue!),
                            child: Text(
                              SplyzoLanguageScope.of(context)
                                  .verifySplyzoAccess,
                            ),
                          ),
                        if (state.signedIn && widget.onApply != null)
                          OutlinedButton(
                            onPressed: busy ? null : widget.onApply,
                            child: Text(
                              SplyzoLanguageScope.of(context)
                                  .applyPartnerApproval,
                            ),
                          ),
                        if (state.signedIn)
                          TextButton(
                            onPressed: busy
                                ? null
                                : () => _run(() async {
                                      final revoked = await client.signOut();
                                      if (mounted)
                                        setState(
                                          () => message = revoked
                                              ? SplyzoLanguageScope.of(
                                                  context,
                                                ).signedOut
                                              : SplyzoLanguageScope.of(
                                                  context,
                                                ).signedOutPhoneRemoteSignOut,
                                        );
                                    }),
                            child: Text(
                              SplyzoLanguageScope.of(context)
                                  .signOutChangeAccount,
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (message != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 16),
                      child: Text(message!),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
}
