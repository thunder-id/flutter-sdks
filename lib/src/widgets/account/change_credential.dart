// Copyright 2026 The ThunderID Authors
// SPDX-License-Identifier: Apache-2.0

import 'package:material_ui/material_ui.dart';

import '../../i18n/thunderid_i18n.dart';
import '../../models/thunderid_error.dart';
import '../internal/account_style.dart';
import '../internal/step_up.dart';
import '../thunderid_provider.dart';

/// The form field a credential-update failure belongs to.
enum CredentialField {
  /// The current value is missing or does not match the credential the user holds.
  currentValue,

  /// The new value failed a server-side check.
  newValue,

  /// The failure has no single field to blame; show it at form level.
  form,
}

/// The derived state a change-credential form needs to render and gate submission.
///
/// The current value is optional and does not affect validity, so a user who has not set the
/// credential yet can set a first one.
class CredentialFormEvaluation {
  final bool confirmMatches;
  final bool meetsPolicy;
  final bool isValid;
  final bool patternChecked;
  final bool patternPassed;

  const CredentialFormEvaluation({
    required this.confirmMatches,
    required this.meetsPolicy,
    required this.isValid,
    required this.patternChecked,
    required this.patternPassed,
  });
}

/// Evaluates a change-credential form against an optional regex policy.
///
/// An uncompilable pattern is treated as passing, matching the Android/iOS SDKs: the client
/// stays lenient so a misconfigured schema can't lock a user out of their own credential change.
CredentialFormEvaluation evaluateCredentialForm(
  String newValue,
  String confirm,
  String? regex,
) {
  final patternChecked = regex != null && regex.isNotEmpty;
  var patternPassed = true;
  if (patternChecked) {
    try {
      patternPassed = RegExp(regex).hasMatch(newValue);
    } on FormatException {
      patternPassed = true;
    }
  }
  final meetsPolicy = !patternChecked || patternPassed;
  final confirmMatches = newValue == confirm;
  final isValid = newValue.isNotEmpty && confirm.isNotEmpty && meetsPolicy && confirmMatches;
  return CredentialFormEvaluation(
    confirmMatches: confirmMatches,
    meetsPolicy: meetsPolicy,
    isValid: isValid,
    patternChecked: patternChecked,
    patternPassed: patternPassed,
  );
}

const _currentRequiredCode = 'USR-1047';
const _currentInvalidCode = 'USR-1048';

/// Maps a failure from the credential write path onto the field that caused it. The server
/// codes `USR-1047` (current value missing) and `USR-1048` (current value does not match) belong
/// to the current value, `AUTH-4011` (sign in again) to the form, and any other `invalidInput` is
/// the new value failing a server-side check.
CredentialField mapCredentialError(ThunderIDErrorCode code, {String? serverCode}) {
  if (serverCode == _currentRequiredCode || serverCode == _currentInvalidCode) {
    return CredentialField.currentValue;
  }
  if (serverCode == AuthenticationChallenge.recentAuthenticationRequiredCode) return CredentialField.form;
  return code == ThunderIDErrorCode.invalidInput ? CredentialField.newValue : CredentialField.form;
}

/// Substitutes `{credential}`/`{credentialLower}` into a translation template.
String substituteCredential(String template, String displayName) => template
    .replaceAll('{credential}', displayName)
    .replaceAll('{credentialLower}', displayName.toLowerCase());

/// Resolves and substitutes a change-credential i18n key in one call.
String translateCredential(ThunderIDI18n i18n, String displayName, String key) =>
    substituteCredential(i18n.resolve(key), displayName);

/// Title-cases a credential name for use as its default display name, e.g. `pin` -> `Pin`.
String titleCaseCredential(String name) =>
    name.isEmpty ? name : name[0].toUpperCase() + name.substring(1);

/// State handed to [BaseChangeCredential]'s builder.
///
/// Reads live off its owning [_BaseChangeCredentialState] through getters, rather than
/// capturing values once at construction. A holder built before the underlying values change -
/// notably a full-screen edit page pushed via `Navigator.push`, which lives outside this
/// widget's own rebuild scope and so is never rebuilt by its `setState` calls - would otherwise
/// keep displaying the values (and `evaluation`, and therefore whether submitting is even
/// allowed) from the moment it was pushed, not the moment the user finished typing.
class ChangeCredentialState {
  final _BaseChangeCredentialState _owner;

  const ChangeCredentialState._(this._owner);

  String get credentialDisplayName => _owner._displayName;
  String get currentValue => _owner._currentValue;
  String get newValue => _owner._newValue;
  String get confirmValue => _owner._confirmValue;
  String? get error => _owner._error;
  bool get loading => _owner._loading;
  bool get success => _owner._success;
  bool get unavailable => _owner._unavailable;

  /// Set when the last submit failed because the user has to sign in again (`AUTH-4011`).
  AuthenticationChallenge? get authenticationChallenge => _owner._authenticationChallenge;

  CredentialFormEvaluation get evaluation =>
      evaluateCredentialForm(_owner._newValue, _owner._confirmValue, _owner._regex);

  String? fieldError(CredentialField field) => _owner._fieldErrors[field];

  void onCurrentValueChanged(String value) => _owner._setCurrentValue(value);
  void onNewValueChanged(String value) => _owner._setNewValue(value);
  void onConfirmValueChanged(String value) => _owner._setConfirmValue(value);

  /// Resolves once the submission settles, success or failure. Read [success]/[error]/
  /// [fieldError] afterward (not this call's return value) for the outcome.
  Future<void> submit() => _owner._submit();

  /// Clears the typed values on Cancel, matching the Android/iOS SDKs. Field/form errors are
  /// deliberately left as-is here - both sibling SDKs only clear those at the start of the next
  /// submit, not on cancel.
  void resetValues() => _owner._resetValues();
}

/// Headless change-credential form (unstyled variant). Fetches the schema-derived policy for
/// [attribute], holds the network call and error routing, and hands its [ChangeCredentialState]
/// to [builder], mirroring the [BaseUserProfile] split.
///
/// The current value is sent only when filled. The server checks it when the user holds the
/// credential, and asks for a recent sign-in when the user sets a first one; the form then signs
/// the user in again and retries once (see [onReauthenticationRequired]).
class BaseChangeCredential extends StatefulWidget {
  final String attribute;
  final String? credentialDisplayName;
  final String? policyRegex;
  final VoidCallback? onSuccess;
  final VoidCallback? onError;

  /// Called when the server asks the user to sign in again before setting the credential, with
  /// the most seconds the new sign-in may be old, when the server gave it. When set, the form
  /// calls it instead of signing the user in again itself, and does not retry. When not set, the
  /// form signs the user in again (in the browser for a redirect session, by running the sign-in
  /// flow in a dialog for an app-native one) and retries the change once.
  final void Function(int? maxAge)? onReauthenticationRequired;
  final Widget Function(BuildContext context, ChangeCredentialState state) builder;

  const BaseChangeCredential({
    super.key,
    this.attribute = 'password',
    this.credentialDisplayName,
    this.policyRegex,
    this.onSuccess,
    this.onError,
    this.onReauthenticationRequired,
    required this.builder,
  });

  @override
  State<BaseChangeCredential> createState() => _BaseChangeCredentialState();
}

class _BaseChangeCredentialState extends State<BaseChangeCredential> {
  // Counts submissions; closing the editor bumps it, so a pending one neither signs in again nor reports a failure.
  int _submission = 0;

  /// Lets a pending change finish, but without a re-sign-in, a retry or a failure report.
  void _cancelSubmission() => _submission++;

  late String _displayName = widget.credentialDisplayName ?? titleCaseCredential(widget.attribute);
  String _currentValue = '';
  String _newValue = '';
  String _confirmValue = '';
  String? _error;
  bool _loading = false;
  bool _success = false;
  bool _unavailable = false;
  String? _regex;
  AuthenticationChallenge? _authenticationChallenge;
  final Map<CredentialField, String> _fieldErrors = {};

  @override
  void initState() {
    super.initState();
    Future.microtask(_loadPolicy);
  }

  Future<void> _loadPolicy() async {
    if (!mounted) return;
    final thunder = ThunderIDProvider.of(context);
    try {
      final schema = await thunder.client.getUserSchema();
      final entry = schema[widget.attribute];
      if (!mounted) return;
      setState(() {
        _regex = widget.policyRegex ?? entry?.regex;
        _unavailable = entry?.credential != true;
        if (widget.credentialDisplayName == null && entry?.displayName != null) {
          _displayName = entry!.displayName!;
        }
      });
    } catch (_) {
      // A schema fetch failure leaves the form usable with no policy to check against, matching
      // Android/iOS: an unreachable schema shouldn't block a credential change outright.
    }
  }

  Future<void> _submit() async {
    final evaluation = evaluateCredentialForm(_newValue, _confirmValue, _regex);
    if (!evaluation.isValid || _loading || _unavailable) return;
    final thunder = ThunderIDProvider.of(context);
    setState(() {
      _error = null;
      _fieldErrors.clear();
      _authenticationChallenge = null;
      _success = false;
      _loading = true;
    });
    // The pending change stays in memory for the one retry after a re-sign-in.
    final submission = ++_submission;
    final attribute = widget.attribute;
    final currentValue = _currentValue;
    final newValue = _newValue;
    final reauthenticationMessage =
        translateCredential(thunder.i18n, _displayName, 'changeCredential.reauthentication.error');
    try {
      await runWithStepUp<void>(
        // Closing the editor, even while the method lookup or the re-sign-in is pending, stops the retry.
        reauthenticator: widget.onReauthenticationRequired == null
            ? () async {
                final reauthenticate = await reauthenticatorFor(context, message: reauthenticationMessage);
                if (reauthenticate == null) return null;
                return (maxAge) async =>
                    submission == _submission && await reauthenticate(maxAge) && submission == _submission;
              }
            : null,
        operation: () => thunder.client.updateUserCredentials(
          attribute: attribute,
          currentValue: currentValue,
          newValue: newValue,
        ),
      );
      if (!mounted) return;
      setState(() {
        _currentValue = '';
        _newValue = '';
        _confirmValue = '';
        _success = true;
      });
      widget.onSuccess?.call();
    } on ReauthenticationFailed catch (failure) {
      if (!mounted || submission != _submission) return;
      setState(() {
        _error = isAnotherAccount(failure)
            ? thunder.i18n.resolve('reauthentication.differentUser')
            : translateCredential(thunder.i18n, _displayName, 'changeCredential.reauthentication.error');
      });
      widget.onError?.call();
    } on IAMException catch (e) {
      if (!mounted || submission != _submission) return;
      setState(() => _applyError(thunder.i18n, e));
      final challenge = _authenticationChallenge;
      if (challenge != null) widget.onReauthenticationRequired?.call(challenge.maxAge);
      widget.onError?.call();
    } catch (_) {
      if (!mounted || submission != _submission) return;
      setState(() {
        _error = translateCredential(thunder.i18n, _displayName, 'changeCredential.generic.error');
      });
      widget.onError?.call();
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _applyError(ThunderIDI18n i18n, IAMException e) {
    final serverCode = e.serverError?.code;
    final challenge = e.authenticationChallenge;
    if (challenge != null || serverCode == AuthenticationChallenge.recentAuthenticationRequiredCode) {
      _authenticationChallenge = challenge ??
          const AuthenticationChallenge(error: AuthenticationChallenge.insufficientUserAuthentication);
      _error = translateCredential(i18n, _displayName, 'changeCredential.reauthentication.error');
      return;
    }
    final message = e.serverError?.readableMessage ??
        translateCredential(i18n, _displayName, 'changeCredential.generic.error');
    switch (mapCredentialError(e.code, serverCode: serverCode)) {
      case CredentialField.currentValue:
        _fieldErrors[CredentialField.currentValue] = translateCredential(
          i18n,
          _displayName,
          serverCode == _currentRequiredCode
              ? 'changeCredential.current.required.error'
              : 'changeCredential.current.invalid.error',
        );
      case CredentialField.newValue:
        _fieldErrors[CredentialField.newValue] = message;
      case CredentialField.form:
        _error = message;
    }
  }

  void _setCurrentValue(String value) => setState(() => _currentValue = value);
  void _setNewValue(String value) => setState(() => _newValue = value);
  void _setConfirmValue(String value) => setState(() => _confirmValue = value);

  void _resetValues() => setState(() {
        _currentValue = '';
        _newValue = '';
        _confirmValue = '';
      });

  @override
  Widget build(BuildContext context) {
    return widget.builder(context, ChangeCredentialState._(this));
  }
}

/// Styled change-credential row (spec §8.3 styled variant), presented the same way as a
/// [UserProfile] field row. Tapping its Update link pushes a full-screen form collecting the
/// current value, the new value and its confirmation. The current value is optional, so a user
/// who has not set the credential yet can set a first one.
///
/// The display name always comes from the schema's `displayName` for [attribute] (falling back
/// to the title-cased attribute name). Rename it from the ThunderID console rather than
/// overriding it in code: this widget has no parameter for that, so the schema stays the single
/// source of truth.
class ChangeCredential extends StatelessWidget {
  final String attribute;
  final VoidCallback? onSuccess;

  /// See [BaseChangeCredential.onReauthenticationRequired].
  final void Function(int? maxAge)? onReauthenticationRequired;

  /// Whether to draw the row's bottom divider, matching [UserProfile]'s field rows. Set to
  /// `false` on the last credential row in a list to avoid a trailing divider.
  final bool showDivider;

  const ChangeCredential({
    super.key,
    this.attribute = 'password',
    this.onSuccess,
    this.onReauthenticationRequired,
    this.showDivider = true,
  });

  @override
  Widget build(BuildContext context) {
    final i18n = ThunderIDProvider.of(context).i18n;
    return BaseChangeCredential(
      attribute: attribute,
      onSuccess: onSuccess,
      onReauthenticationRequired: onReauthenticationRequired,
      builder: (context, state) {
        return ThunderAccountRow(
          label: state.credentialDisplayName,
          value: state.unavailable ? i18n.resolve('changeCredential.unavailable.description') : '',
          editLabel: i18n.resolve('changeCredential.update'),
          showDivider: showDivider,
          identifier: 'thunderid-action-openCredential-$attribute',
          onEdit: state.unavailable ? null : () => _openEditor(context, state, i18n),
        );
      },
    );
  }

  Future<void> _openEditor(BuildContext context, ChangeCredentialState state, ThunderIDI18n i18n) async {
    await Navigator.of(context).push(
      PageRouteBuilder<void>(
        opaque: true,
        transitionsBuilder: (context, animation, secondaryAnimation, child) =>
            FadeTransition(opacity: animation, child: child),
        pageBuilder: (context, animation, secondaryAnimation) =>
            _ChangeCredentialEditPage(state: state, i18n: i18n),
      ),
    );
  }
}

class _ChangeCredentialEditPage extends StatefulWidget {
  final ChangeCredentialState state;
  final ThunderIDI18n i18n;

  const _ChangeCredentialEditPage({required this.state, required this.i18n});

  @override
  State<_ChangeCredentialEditPage> createState() => _ChangeCredentialEditPageState();
}

class _ChangeCredentialEditPageState extends State<_ChangeCredentialEditPage> {
  bool _submitting = false;

  @override
  void dispose() {
    // Closing the editor while a change is pending keeps it from signing in again.
    if (_submitting) widget.state._owner._cancelSubmission();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() => _submitting = true);
    await widget.state.submit();
    if (!mounted) return;
    setState(() => _submitting = false);
    if (widget.state.success) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final i18n = widget.i18n;
    final state = widget.state;
    final evaluation = state.evaluation;
    final newInvalid = state.newValue.isNotEmpty && evaluation.patternChecked && !evaluation.patternPassed;
    final confirmMismatch = state.confirmValue.isNotEmpty && !evaluation.confirmMatches;

    final fieldError = newInvalid
        ? (state.fieldError(CredentialField.newValue) ??
            translateCredential(i18n, state.credentialDisplayName, 'changeCredential.requirements.pattern'))
        : confirmMismatch
            ? translateCredential(i18n, state.credentialDisplayName, 'changeCredential.mismatch.error')
            : state.fieldError(CredentialField.newValue);

    return ThunderAccountEditPage(
      title: translateCredential(i18n, state.credentialDisplayName, 'changeCredential.heading'),
      description: translateCredential(i18n, state.credentialDisplayName, 'changeCredential.description'),
      cancelLabel: i18n.resolve('userProfile.cancel'),
      saveLabel: i18n.resolve('userProfile.save'),
      backLabel: i18n.resolve('changeCredential.section'),
      cancelIdentifier: 'thunderid-action-cancelCredential',
      saveIdentifier: 'thunderid-action-submitCredential',
      onCancel: () {
        state.resetValues();
        Navigator.of(context).pop();
      },
      onSave: evaluation.isValid && !_submitting ? _submit : null,
      errorText: state.error ?? fieldError,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ThunderAccountField(
            label: translateCredential(
              i18n,
              state.credentialDisplayName,
              'changeCredential.current.label',
            ),
            identifier: 'thunderid-field-currentCredential',
            obscureText: true,
            placeholder: translateCredential(
              i18n,
              state.credentialDisplayName,
              'changeCredential.current.placeholder',
            ),
            helperText: translateCredential(
              i18n,
              state.credentialDisplayName,
              'changeCredential.current.hint',
            ),
            errorText: state.fieldError(CredentialField.currentValue),
            onChanged: (value) {
              state.onCurrentValueChanged(value);
              setState(() {});
            },
          ),
          const SizedBox(height: 16),
          ThunderAccountField(
            label:
                translateCredential(i18n, state.credentialDisplayName, 'changeCredential.new.label'),
            identifier: 'thunderid-field-newCredential',
            obscureText: true,
            // state.onNewValueChanged updates BaseChangeCredential's own state, which lives
            // outside this page's rebuild scope (it was reached via Navigator.push, not as a
            // descendant), so its setState alone would not repaint this page. The extra
            // setState(() {}) is what makes the Save button's enabled state, and the mismatch/
            // pattern hints below, actually track each keystroke here.
            onChanged: (value) {
              state.onNewValueChanged(value);
              setState(() {});
            },
          ),
          const SizedBox(height: 16),
          ThunderAccountField(
            label: translateCredential(
              i18n,
              state.credentialDisplayName,
              'changeCredential.confirm.label',
            ),
            identifier: 'thunderid-field-confirmCredential',
            obscureText: true,
            onChanged: (value) {
              state.onConfirmValueChanged(value);
              setState(() {});
            },
          ),
        ],
      ),
    );
  }
}
