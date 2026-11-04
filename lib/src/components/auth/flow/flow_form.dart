// Copyright 2026 The ThunderID Authors
// SPDX-License-Identifier: Apache-2.0

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../flow_template_resolver.dart';
import '../../../models/flow_models.dart';
import '../../thunderid_provider.dart';
import '../buttons/facebook_button.dart';
import '../buttons/github_button.dart';
import '../buttons/google_button.dart';
import '../buttons/linkedin_button.dart';
import '../buttons/microsoft_button.dart';
import '../buttons/outlined_trigger_button.dart';
import '../buttons/passkey_button.dart';

/// Internal widget used by [SignIn] and [SignUp] to render a
/// server-driven flow step. Supports `meta.components` layout when present,
/// with a plain `inputs`/`actions` fallback.
class FlowForm extends StatefulWidget {
  final String applicationId;
  final EmbeddedFlowResponse? currentStep;
  final bool isLoading;

  /// The actionId currently being submitted, if known. When set, only the
  /// button matching this id shows a spinner while `isLoading` is true —
  /// the rest are disabled but keep their label instead of all spinning
  /// together. Null falls back to spinning every button (e.g. builders that
  /// don't track which action is in flight).
  final String? loadingActionId;
  final String? error;

  /// Translated through the flow's i18n and shown in place of [error] when it resolves.
  final FlowErrorText? errorMessage;
  final Future<void> Function(String actionId, Map<String, String> inputs)
      submit;
  final String submitLabel;

  /// The flow metadata to resolve `{{ t(...) }}` and `{{ meta(...) }}` labels from. When set, it is
  /// used instead of fetching the metadata for [applicationId].
  final Map<String, dynamic>? meta;

  /// Submits a `RESEND` component's action. A resend sends no inputs, so the user can ask for a new
  /// code with the code field empty or partly typed. `RESEND` components are rendered only when it
  /// is set.
  final Future<void> Function(String actionId)? resend;

  /// A message about the flow shown above the step, e.g. that it started again after it expired.
  final String? notice;
  /// Values the step's fields start with, by input ref, e.g. a device code the app already has.
  final Map<String, String> initialValues;

  const FlowForm({
    super.key,
    required this.applicationId,
    required this.currentStep,
    required this.isLoading,
    required this.error,
    required this.submit,
    this.loadingActionId,
    this.submitLabel = 'Submit',
    this.errorMessage,
    this.meta,
    this.resend,
    this.notice,
    this.initialValues = const {},
  });

  @override
  State<FlowForm> createState() => _FlowFormState();
}

class _FlowFormState extends State<FlowForm> {
  final _controllers = <String, TextEditingController>{};
  final _linkRecognizers = <TapGestureRecognizer>[];

  /// The choices the step's inputs offer, by input ref: a Resolve OU step after sign-in offers the
  /// organization units the user can sign in to this way.
  Map<String, List<_FieldOption>> _inputOptions = const {};
  FlowTemplateResolver? _resolver;

  @override
  void initState() {
    super.initState();
    final meta = widget.meta;
    if (meta != null) {
      _resolver = FlowTemplateResolver(meta);
    } else if (widget.applicationId.isNotEmpty) {
      Future.microtask(_fetchMeta);
    }
  }

  @override
  void didUpdateWidget(FlowForm oldWidget) {
    super.didUpdateWidget(oldWidget);
    final meta = widget.meta;
    if (meta != null && !identical(meta, oldWidget.meta)) {
      _resolver = FlowTemplateResolver(meta);
    }
  }

  @override
  void dispose() {
    for (final c in _controllers.values) {
      {
      c.dispose();
    }
    for (final r in _linkRecognizers) {
      r.dispose();
    }
    }
    super.dispose();
  }

  Future<void> _fetchMeta() async {
    try {
      final thunder = ThunderIDProvider.of(context);
      final meta = await thunder.client.getFlowMeta(widget.applicationId);
      if (mounted) setState(() => _resolver = FlowTemplateResolver(meta));
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    if (widget.isLoading && widget.currentStep == null) {
      return const Center(child: CircularProgressIndicator());
    }

    final step = widget.currentStep;
    if (step != null &&
        (step.flowStatus == FlowStatus.complete ||
            (step.assertion?.isNotEmpty ?? false))) {
      return const Center(child: CircularProgressIndicator());
    }

    // _renderRichText appends a fresh TapGestureRecognizer per link on every build; dispose the
    // previous build's recognizers first so they don't accumulate across rebuilds.
    for (final r in _linkRecognizers) {
      r.dispose();
    }
    _linkRecognizers.clear();

    final data = step?.data;
    final rawMeta = data?['meta'];
    final components = rawMeta is Map
        ? _readList(rawMeta['components'])
        : const <Map<String, dynamic>>[];
    final inputs = _readList(data?['inputs']);
    final actions = _readList(data?['actions']);
    _inputOptions = {
      for (final input in inputs)
        if (_inputRef(input).isNotEmpty && _readOptions(input['options']).isNotEmpty)
          _inputRef(input): _readOptions(input['options']),
    };

    // An error response carries no UI of its own — the previous step's inputs/actions are
    // stale once the server has rejected the last submission, so show only the error instead
    // of a form the user can no longer meaningfully interact with.
    final hasError = widget.error != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.notice != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: _NoticeBanner(message: widget.notice!),
          ),
        if (!hasError) ...[
          if (components.isNotEmpty) ...[
            ...components.map((c) => _renderComponent(context, c, actions)),
            ..._missingInputWidgets(context, inputs, components),
            if (!_hasActionComponent(components) && actions.isNotEmpty)
              ...actions.map((a) => _renderAction(context, a, actions)),
          ] else ...[
            ...inputs.map(
              (i) => _renderField(
                context,
                {'ref': _inputRef(i), 'label': '', 'type': i['type']},
                _str(i['type']),
              ),
            ),
            if (actions.isNotEmpty)
              ...actions.map((a) => _renderAction(context, a, actions))
            else
              _renderAction(
                context,
                {'label': widget.submitLabel, 'id': 'init'},
                const [],
              ),
          ],
        ],
        if (widget.error != null) _ErrorBanner(message: _resolver?.translate(widget.errorMessage) ?? widget.error!),
      ],
    );
  }

  List<Widget> _missingInputWidgets(
    BuildContext context,
    List<Map<String, dynamic>> inputs,
    List<Map<String, dynamic>> components,
  ) {
    final fieldRefs = _componentFieldRefs(components);
    return inputs.where((i) {
      final ref = _inputRef(i);
      return ref.isNotEmpty && !fieldRefs.contains(ref);
    }).map((i) {
      final ref = _inputRef(i);
      return _renderField(
        context,
        {'ref': ref, 'label': _capitalize(ref), 'type': i['type']},
        _str(i['type']),
      );
    }).toList();
  }

  String _effectiveCategory(Map<String, dynamic> comp) {
    final category = _str(comp['category']);
    if (category.isNotEmpty) return category;
    switch (_str(comp['type'])) {
      case 'DIVIDER':
        return 'DIVIDER';
      case 'RICH_TEXT':
        return 'RICH_TEXT';
      case 'TEXT':
      case 'IMAGE':
      case 'KEY_VALUE_LIST':
        return 'DISPLAY';
      case 'BLOCK':
        return 'BLOCK';
      case 'TEXT_INPUT':
      case 'PASSWORD_INPUT':
      case 'EMAIL_INPUT':
      case 'NUMBER_INPUT':
      case 'OTP_INPUT':
      case 'PHONE_INPUT':
      case 'SELECT':
      // A Resolve OU step before sign-in: the user types the unit, since no unit is ever listed
      // before the user has signed in.
      case 'OU_SELECT':
        return 'FIELD';
      case 'ACTION':
        return 'ACTION';
      default:
        return '';
    }
  }

  Widget _renderComponent(
    BuildContext context,
    Map<String, dynamic> comp,
    List<Map<String, dynamic>> actions,
  ) {
    if (_str(comp['type']) == 'RESEND') {
      return widget.resend == null
          ? const SizedBox.shrink()
          : _renderResend(comp, actions);
    }
    switch (_effectiveCategory(comp)) {
      case 'DISPLAY':
        return _renderDisplay(context, comp, actions);
      case 'DIVIDER':
        return _renderDivider(context, comp);
      case 'RICH_TEXT':
        return _renderRichText(context, comp, actions);
      case 'BLOCK':
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: _readList(comp['components'])
              .map((c) => _renderComponent(context, c, actions))
              .toList(),
        );
      case 'FIELD':
        return _renderField(context, comp, _str(comp['type']));
      case 'ACTION':
        final nested = _readList(comp['components']);
        if (nested.isNotEmpty) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children:
                nested.map((c) => _renderComponent(context, c, actions)).toList(),
          );
        }
        return _renderAction(context, comp, actions);
      default:
        return const SizedBox.shrink();
    }
  }

  Widget _renderDisplay(
    BuildContext context,
    Map<String, dynamic> comp,
    List<Map<String, dynamic>> actions,
  ) {
    final type = _str(comp['type']);
    // The real backend sends an explicit `category: "DISPLAY"` on DIVIDER
    // and RICH_TEXT components too, so `_effectiveCategory` short-circuits
    // to 'DISPLAY' before ever consulting `type`. Dispatch on `type` here
    // so those components still render correctly instead of being dropped.
    if (type == 'DIVIDER') {
      return _renderDivider(context, comp);
    }
    if (type == 'RICH_TEXT') {
      return _renderRichText(context, comp, actions);
    }
    if (type == 'TEXT') {
      final label = _resolve(comp['label']);
      if (label.isEmpty) return const SizedBox.shrink();
      // Each heading level steps down the type scale, matching the Android SDK.
      // HEADING_5 and HEADING_6 stay body text, since the step templates use
      // HEADING_6 as a subtitle.
      final textTheme = Theme.of(context).textTheme;
      final heading = switch (_str(comp['variant'])) {
        'HEADING_1' => textTheme.headlineSmall,
        'HEADING_2' => textTheme.titleLarge,
        'HEADING_3' => textTheme.titleMedium,
        'HEADING_4' => textTheme.titleSmall,
        _ => null,
      };
      final style = heading?.copyWith(fontWeight: FontWeight.bold) ??
          textTheme.bodyMedium;
      final align =
          _str(comp['align']) == 'center' ? TextAlign.center : TextAlign.start;
      return Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Text(label, style: style, textAlign: align),
      );
    }
    if (type == 'KEY_VALUE_LIST') {
      return _renderKeyValueList(context, comp);
    }
    if (type == 'IMAGE') {
      final src = _str(comp['src']);
      if (src.isEmpty || src.startsWith('{{')) return const SizedBox.shrink();
      final h = double.tryParse(_str(comp['height']));
      return Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Image.network(src, height: h),
      );
    }
    return const SizedBox.shrink();
  }

  Widget _renderKeyValueList(BuildContext context, Map<String, dynamic> comp) {
    final source = _str(comp['source']);
    final pairs = KeyValuePair.list(
      source.isEmpty ? null : widget.currentStep?.additionalData?[source],
    );
    // An empty panel tells the user nothing, so a list with no pairs renders nothing at all.
    if (pairs.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final label = _resolve(comp['label']);
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (label.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                label,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
              border: Border.all(color: theme.colorScheme.outlineVariant),
              borderRadius: BorderRadius.circular(8),
            ),
            // Two columns rather than a row each, so every value starts at the same edge however
            // long the labels beside them are.
            child: Table(
              columnWidths: const {0: IntrinsicColumnWidth(), 1: FlexColumnWidth()},
              defaultVerticalAlignment: TableCellVerticalAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                for (final (index, pair) in pairs.indexed)
                  TableRow(
                    children: [
                      // A TableRow cannot be wrapped in MergeSemantics, so the label cell announces
                      // the whole row and the value cell stays silent: screen readers read
                      // "Email: alice@example.com" as one item rather than two unrelated ones.
                      Semantics(
                        label: '${_resolve(pair.label)}: ${pair.value}',
                        excludeSemantics: true,
                        child: Padding(
                          padding: EdgeInsets.only(right: 24, top: index == 0 ? 0 : 12),
                          child: Text(
                            _resolve(pair.label),
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ),
                      ExcludeSemantics(
                        child: Padding(
                          padding: EdgeInsets.only(top: index == 0 ? 0 : 12),
                          child: Text(
                            pair.value,
                            style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w500),
                          ),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _renderDivider(BuildContext context, Map<String, dynamic> comp) {
    final label = _resolve(comp['label'], fallback: 'Or');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          const Expanded(child: Divider()),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Text(label, style: Theme.of(context).textTheme.bodySmall),
          ),
          const Expanded(child: Divider()),
        ],
      ),
    );
  }

  Widget _renderRichText(
    BuildContext context,
    Map<String, dynamic> comp,
    List<Map<String, dynamic>> actions,
  ) {
    final html = _resolve(comp['label']);
    if (html.isEmpty) return const SizedBox.shrink();

    // Anchors carry either an `href` (an external URL to open) or a
    // `data-action-ref` (a sentinel identifying a flow action to submit in-app,
    // matching the web SDK's sentinel-anchor contract). There's no DOM/browser
    // navigation on mobile, so `data-action-ref` always wins when present.
    final linkPattern = RegExp(r'<a\b([^>]*)>(.*?)</a>', dotAll: true);
    final attrPattern = RegExp(r'([\w-]+)\s*=\s*"([^"]*)"');
    final spans = <InlineSpan>[];
    var cursor = 0;
    for (final match in linkPattern.allMatches(html)) {
      if (match.start > cursor) {
        final plain = _stripTags(html.substring(cursor, match.start));
        if (plain.trim().isNotEmpty) spans.add(TextSpan(text: plain));
      }
      final attrs = <String, String>{};
      for (final attrMatch in attrPattern.allMatches(match.group(1) ?? '')) {
        attrs[attrMatch.group(1)!.toLowerCase()] = attrMatch.group(2) ?? '';
      }
      final actionRef = attrs['data-action-ref'] ?? '';
      final href = attrs['href'] ?? '';
      final linkText = _stripTags(match.group(2) ?? '').trim();
      final onTap = actionRef.isNotEmpty
          ? () => _dispatchRichTextAction(actionRef, actions)
          : () => _openLink(href);
      final recognizer = TapGestureRecognizer()..onTap = onTap;
      _linkRecognizers.add(recognizer);
      spans.add(
        TextSpan(
          text: linkText,
          style: TextStyle(
            color: Theme.of(context).colorScheme.primary,
            decoration: TextDecoration.underline,
          ),
          recognizer: recognizer,
        ),
      );
      cursor = match.end;
    }
    if (cursor < html.length) {
      final plain = _stripTags(html.substring(cursor));
      if (plain.trim().isNotEmpty) spans.add(TextSpan(text: plain));
    }
    if (spans.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 16),
      child: Text.rich(
        TextSpan(
          style: Theme.of(context).textTheme.bodyMedium,
          children: spans,
        ),
      ),
    );
  }

  void _dispatchRichTextAction(
    String actionRef,
    List<Map<String, dynamic>> actions,
  ) {
    if (widget.isLoading) return;
    final actionId = _findActionId(actionRef, actions);
    widget.submit(actionId, _controllers.map((k, v) => MapEntry(k, v.text)));
  }

  String _stripTags(String value) => value.replaceAll(RegExp(r'<[^>]+>'), '');

  Future<void> _openLink(String url) async {
    if (url.isEmpty || url.startsWith('{{')) return;
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    if (uri.scheme.toLowerCase() != 'http' && uri.scheme.toLowerCase() != 'https') {
      return;
    }
    await launchUrl(uri);
  }

  Widget _renderField(
    BuildContext context,
    Map<String, dynamic> comp,
    String type,
  ) {
    final ref = _fieldRef(comp);
    if (ref.isEmpty) return const SizedBox.shrink();
    _controllers.putIfAbsent(ref, () => TextEditingController(text: widget.initialValues[ref] ?? ''));
    final isPassword = type.toLowerCase().contains('password');
    final label = _resolve(comp['label'], fallback: _capitalize(ref));
    final componentOptions = _readOptions(comp['options']);
    final options = componentOptions.isNotEmpty ? componentOptions : (_inputOptions[ref] ?? const []);
    if (options.isNotEmpty) return _renderSelect(comp, ref, label, options);
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      // A widget Key is internal to the Flutter tree and never reaches the platform
      // accessibility tree, so it cannot be targeted by anything driving the app from outside
      // (UI Automator, XCUITest, and black-box runners such as Maestro). Semantics.identifier
      // is what maps to resource-id on Android and accessibilityIdentifier on iOS. The Key is
      // kept as well so widget tests can keep finding these fields by key.
      child: Semantics(
        identifier: 'thunderid-field-${_fieldTestId(comp)}',
        child: TextField(
          key: Key('thunderid-field-$ref'),
          controller: _controllers[ref],
          decoration: InputDecoration(
            labelText: label,
            hintText: _resolve(comp['placeholder'], fallback: _capitalize(ref)),
            floatingLabelBehavior: FloatingLabelBehavior.always,
            border: const OutlineInputBorder(),
          ),
          obscureText: isPassword,
          keyboardType: switch (type.toUpperCase()) {
            _ when isPassword => TextInputType.visiblePassword,
            'OTP_INPUT' || 'NUMBER_INPUT' => TextInputType.number,
            'PHONE_INPUT' => TextInputType.phone,
            _ => TextInputType.emailAddress,
          },
          autocorrect: false,
        ),
      ),
    );
  }

  /// A field the server offers choices for, such as the organization units a Resolve OU step offers
  /// after sign-in. The chosen value is submitted like any typed one.
  Widget _renderSelect(Map<String, dynamic> comp, String ref, String label, List<_FieldOption> options) {
    final controller = _controllers[ref]!;
    final selected = options.any((o) => o.value == controller.text) ? controller.text : null;
    final placeholder = _resolve(comp['placeholder']);
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Semantics(
        identifier: 'thunderid-field-${_fieldTestId(comp)}',
        child: InputDecorator(
          decoration: InputDecoration(
            labelText: label,
            floatingLabelBehavior: FloatingLabelBehavior.always,
            border: const OutlineInputBorder(),
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              key: Key('thunderid-field-$ref'),
              value: selected,
              isExpanded: true,
              isDense: true,
              hint: placeholder.isEmpty ? null : Text(placeholder),
              items: [
                for (final option in options)
                  DropdownMenuItem(value: option.value, child: Text(_resolve(option.label, fallback: option.value))),
              ],
              onChanged: widget.isLoading ? null : (value) => setState(() => controller.text = value ?? ''),
            ),
          ),
        ),
      ),
    );
  }

  List<_FieldOption> _readOptions(dynamic value) {
    if (value is! List) return const [];
    return [
      for (final option in value)
        if (option is String && option.isNotEmpty)
          _FieldOption(option, option)
        else if (option is Map && _str(option['value'], fallback: _str(option['id'])).isNotEmpty)
          _FieldOption(
            _str(option['value'], fallback: _str(option['id'])),
            _str(option['label'], fallback: _str(option['value'], fallback: _str(option['id']))),
          ),
    ];
  }

  Widget _renderAction(
    BuildContext context,
    Map<String, dynamic> comp,
    List<Map<String, dynamic>> actions,
  ) {
    final label = _resolve(comp['label'], fallback: widget.submitLabel);
    final metaActionId = _str(comp['ref'], fallback: _str(comp['id']));
    final action = _findAction(metaActionId, actions);
    final actionId = action == null ? 'submit' : _actionSubmitId(action);
    final eventType = _str(
      comp['eventType'],
      fallback: _str(action?['eventType']),
    );

    // Only the button whose actionId matches the in-flight submission shows a
    // spinner; the rest stay disabled (to prevent overlapping submits) but
    // keep their label instead of all spinning together.
    final isActiveAction =
        widget.loadingActionId == null || widget.loadingActionId == actionId;
    final isSpinning = widget.isLoading && isActiveAction;
    final isBlocked = widget.isLoading && !isActiveAction;

    if (eventType.toUpperCase() == 'TRIGGER') {
      void onPressed() => widget.submit(
            actionId,
            _controllers.map((k, v) => MapEntry(k, v.text)),
          );
      final hint =
          '$metaActionId $label ${_str(comp['icon'])}'.toLowerCase();
      if (hint.contains('google')) {
        return GoogleButton(
          label: label,
          isLoading: isSpinning,
          disabled: isBlocked,
          onPressed: onPressed,
        );
      }
      if (hint.contains('github')) {
        return GitHubButton(
          label: label,
          isLoading: isSpinning,
          disabled: isBlocked,
          onPressed: onPressed,
        );
      }
      if (hint.contains('facebook')) {
        return FacebookButton(
          label: label,
          isLoading: isSpinning,
          disabled: isBlocked,
          onPressed: onPressed,
        );
      }
      if (hint.contains('microsoft')) {
        return MicrosoftButton(
          label: label,
          isLoading: isSpinning,
          disabled: isBlocked,
          onPressed: onPressed,
        );
      }
      if (hint.contains('linkedin')) {
        return LinkedInButton(
          label: label,
          isLoading: isSpinning,
          disabled: isBlocked,
          onPressed: onPressed,
        );
      }
      if (hint.contains('passkey')) {
        return PasskeyButton(
          label: label,
          isLoading: isSpinning,
          disabled: isBlocked,
          onPressed: onPressed,
        );
      }
      return OutlinedTriggerButton(
        label: label,
        isLoading: isSpinning,
        disabled: isBlocked,
        onPressed: onPressed,
      );
    }

    final variant = _str(
      comp['variant'],
      fallback: _str(action?['variant']),
    );
    final onPressed = widget.isLoading
        ? null
        : () => widget.submit(
              actionId,
              _controllers.map((k, v) => MapEntry(k, v.text)),
            );
    final child = isSpinning
        ? const SizedBox(
            height: 20,
            width: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        : Text(label);
    final key = Key('thunderid-action-$actionId');

    return Padding(
      padding: const EdgeInsets.only(top: 8),
      // See the note on the field above: the Key alone is invisible outside the Flutter tree,
      // so the identifier is what an external driver can actually target.
      child: Semantics(
        identifier: 'thunderid-action-$actionId',
        child: isOutlinedVariant(variant)
            ? OutlinedButton(key: key, onPressed: onPressed, child: child)
            : FilledButton(key: key, onPressed: onPressed, child: child),
      ),
    );
  }

  /// A `RESEND` button: an outlined action that submits through [FlowForm.resend], with no inputs.
  Widget _renderResend(
    Map<String, dynamic> comp,
    List<Map<String, dynamic>> actions,
  ) {
    final ref = _str(comp['ref'], fallback: _str(comp['id']));
    final actionId = actions.isEmpty
        ? _str(ref, fallback: 'submit')
        : _findActionId(ref, actions);
    final label = _resolve(comp['label'], fallback: widget.submitLabel);
    final isSpinning = widget.isLoading && widget.loadingActionId == actionId;
    final key = Key('thunderid-action-$actionId');
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Semantics(
        identifier: 'thunderid-action-$actionId',
        child: OutlinedButton(
          key: key,
          onPressed: widget.isLoading ? null : () => widget.resend!(actionId),
          child: isSpinning
              ? const SizedBox(
                  height: 20,
                  width: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(label),
        ),
      ),
    );
  }

  String _findActionId(
    String metaActionId,
    List<Map<String, dynamic>> actions,
  ) {
    final action = _findAction(metaActionId, actions);
    return action == null ? 'submit' : _actionSubmitId(action);
  }

  /// The action a component submits, so its id and its fallback fields (eventType, variant)
  /// always come from the same action, positional `action_N` ids included.
  Map<String, dynamic>? _findAction(
    String metaActionId,
    List<Map<String, dynamic>> actions,
  ) {
    if (actions.isEmpty) return null;
    final byRef = actions.firstWhere(
      (a) => _str(a['ref']) == metaActionId,
      orElse: () => const {},
    );
    if (byRef.isNotEmpty) return byRef;
    final byId = actions.firstWhere(
      (a) => _str(a['id']) == metaActionId,
      orElse: () => const {},
    );
    if (byId.isNotEmpty) return byId;
    final idx = _actionIndex(metaActionId);
    if (idx != null && idx >= 0 && idx < actions.length) {
      return actions[idx];
    }
    return actions.first;
  }

  String _actionSubmitId(Map<String, dynamic> a) => _str(
        a['ref'],
        fallback: _str(
          a['id'],
          fallback: _str(a['nextNode'], fallback: 'submit'),
        ),
      );

  int? _actionIndex(String id) {
    if (!id.startsWith('action_')) return null;
    final parsed = int.tryParse(id.substring('action_'.length));
    return (parsed != null && parsed > 0) ? parsed - 1 : null;
  }

  Set<String> _componentFieldRefs(List<Map<String, dynamic>> comps) {
    final refs = <String>{};
    void walk(List<Map<String, dynamic>> list) {
      for (final c in list) {
        if (_effectiveCategory(c) == 'FIELD') {
          final ref = _fieldRef(c);
          if (ref.isNotEmpty) refs.add(ref);
        }
        walk(_readList(c['components']));
      }
    }

    walk(comps);
    return refs;
  }

  bool _hasActionComponent(List<Map<String, dynamic>> comps) {
    bool found = false;
    void walk(List<Map<String, dynamic>> list) {
      for (final c in list) {
        if (_effectiveCategory(c) == 'ACTION') {
          found = true;
          return;
        }
        walk(_readList(c['components']));
        if (found) return;
      }
    }

    walk(comps);
    return found;
  }

  List<Map<String, dynamic>> _readList(dynamic value) {
    if (value is! List) return const [];
    return value
        .whereType<Map>()
        .map((m) => m.map((k, v) => MapEntry('$k', v)))
        .toList();
  }

  String _str(dynamic v, {String fallback = ''}) =>
      (v is String && v.isNotEmpty) ? v : fallback;

  String _capitalize(String s) =>
      s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

  String _fieldRef(Map<String, dynamic> comp) => _str(
        comp['ref'],
        fallback: _str(
          comp['identifier'],
          fallback: _str(comp['name'], fallback: _str(comp['id'])),
        ),
      );

  /// The value used to build a field's accessibility identifier.
  ///
  /// Deliberately different from [_fieldRef], which prefers `ref` because that is the key the
  /// flow submission is built from. The iOS and Android SDKs tag their fields with the server's
  /// `identifier` instead (`thunderid-field-username`, not `thunderid-field-input_001`), so
  /// preferring `identifier` here keeps one set of selectors working across all three platforms.
  String _fieldTestId(Map<String, dynamic> comp) => _str(
        comp['identifier'],
        fallback: _str(comp['name'], fallback: _fieldRef(comp)),
      );

  String _inputRef(Map<String, dynamic> input) => _str(
        input['name'],
        fallback: _str(
          input['identifier'],
          fallback: _str(input['ref'], fallback: _str(input['id'])),
        ),
      );

  String _resolve(dynamic value, {String fallback = ''}) {
    final s = value is String ? value.trim() : '';
    if (s.isEmpty) return fallback;
    final resolved = _resolver?.resolve(s) ?? s;
    return resolved.isEmpty ? fallback : resolved;
  }
}

/// One choice of a select field: the value submitted and the label shown.
class _FieldOption {
  final String value;
  final String label;

  const _FieldOption(this.value, this.label);
}

/// Styled error banner shown in place of the (now stale) form after a flow step fails.
class _ErrorBanner extends StatelessWidget {
  final String message;

  const _ErrorBanner({required this.message});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colorScheme.errorContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.error_outline, color: colorScheme.onErrorContainer, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: TextStyle(color: colorScheme.onErrorContainer, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }
}

/// Styled banner that tells the user about the flow, e.g. that it started again after it expired.
class _NoticeBanner extends StatelessWidget {
  final String message;

  const _NoticeBanner({required this.message});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: colorScheme.primaryContainer,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.info_outline, color: colorScheme.onPrimaryContainer, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                message,
                style: TextStyle(color: colorScheme.onPrimaryContainer, fontSize: 13),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Whether a non-TRIGGER action asks for the outlined, secondary look rather than the filled primary
/// one. A missing variant keeps the filled look, so flows that never set one render as before.
@visibleForTesting
bool isOutlinedVariant(String variant) => const {'SECONDARY', 'OUTLINED'}.contains(variant.toUpperCase());
