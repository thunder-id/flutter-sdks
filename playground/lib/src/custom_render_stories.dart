// Copyright 2026 The ThunderID Authors
// SPDX-License-Identifier: Apache-2.0

import 'package:material_ui/material_ui.dart';
import 'package:thunderid_flutter/thunderid_flutter.dart';

import 'stories.dart';

// Stories that replace a widget's default UI through its `builder`. The builder gets the widget's
// state (rows and paging, values and submit, the loaded record, or a verification step), so any
// Flutter UI can draw it; here, Material's DataTable, TextFields and Card.

const _ou = 'ou-default';

const _users = [
  ManagedUser(id: 'u-ada', ouId: _ou, ouHandle: 'default', type: 'customer', display: 'Ada Lovelace'),
  ManagedUser(id: 'u-grace', ouId: _ou, ouHandle: 'default', type: 'employee', display: 'Grace Hopper'),
  ManagedUser(id: 'u-alan', ouId: _ou, ouHandle: 'default', type: 'employee', display: 'Alan Turing'),
  ManagedUser(id: 'u-katherine', ouId: _ou, ouHandle: 'default', type: 'employee', display: 'Katherine Johnson'),
  ManagedUser(id: 'u-margaret', ouId: _ou, ouHandle: 'default', type: 'customer', display: 'Margaret Hamilton'),
];

const _detailUser = ManagedUser(
  id: 'u-ada',
  ouId: _ou,
  ouHandle: 'default',
  type: 'customer',
  attributes: {'username': 'ada', 'email': 'ada@example.com', 'given_name': 'Ada', 'password': 'never shown'},
  status: AccessStatus(value: AccessStatusValue.locked),
  verifiedAttributes: {},
);

/// The sample user's type schema, which makes its email verifiable.
const EntityTypeSchema _detailUserSchema = {
  'username': {'type': 'string'},
  'email': {'type': 'email'},
  'given_name': {'type': 'string'},
  'password': {'type': 'string', 'credential': true},
};

const _memberships = [
  MembershipGroup(id: 'g-eng', name: 'Engineering', ouId: _ou),
  MembershipGroup(id: 'g-support', name: 'Support', ouId: _ou),
];

final _detailApplication = Application.fromJson({
  'id': 'app-shop',
  'ouId': _ou,
  'name': 'Shop',
  'type': 'browser',
  'inboundAuthConfig': [
    {
      'type': 'oauth2',
      'config': {
        'clientId': 'shop-client',
        'grantTypes': ['authorization_code'],
        'redirectUris': ['https://shop.example.com/callback'],
      },
    },
  ],
});

const _stories = [StoryDef('base', 'Base (sample data)'), StoryDef('connected', 'Connected')];

String _name(ManagedUser user) =>
    resolveManagedIdentityName(id: user.id, display: user.display, attributes: user.attributes);

Widget _themed(StoryContext s, Widget child) => Theme(
      data: ThemeData(
        brightness: s.dark ? Brightness.dark : Brightness.light,
        colorSchemeSeed: const Color(0xFF3688FF),
        useMaterial3: true,
      ),
      child: Material(type: MaterialType.transparency, child: child),
    );

final List<ComponentDef> customRenderComponentDefs = [
  ComponentDef(
    id: 'customFlowVariables',
    name: 'FlowVariablesForm → Material form',
    category: 'Custom rendering',
    stories: _stories,
    controls: const [ControlDef.text('flowId'), ControlDef.text('ouId')],
    defaults: const {'flowId': '', 'ouId': ''},
    build: (context, s) {
      Widget form(BuildContext context, FlowVariablesFormState form) => _FlowVariablesMaterialForm(form: form);
      if (s.story == 'connected') {
        final ouId = s.text('ouId').isEmpty ? ThunderIDProvider.of(context).defaultOuId : s.text('ouId');
        if (s.text('flowId').isEmpty || ouId == null) return const Text('Set flowId and ouId in Controls.');
        return _themed(
          s,
          FlowVariablesForm(
            key: ValueKey('${s.text('flowId')}/$ouId'),
            flowId: s.text('flowId'),
            ouId: ouId,
            onSaved: (values) => s.emit('onSaved(${values.keys.join(', ')})'),
            builder: form,
          ),
        );
      }
      return _themed(
        s,
        BaseFlowVariables(
          variables: const [
            FlowVariableDefinition(
              identifier: 'supportEmail',
              type: FlowVariableTypes.emailInput,
              label: 'Support email',
              defaultValue: 'help@example.com',
            ),
            FlowVariableDefinition(
              identifier: 'showSignUp',
              type: FlowVariableTypes.booleanInput,
              label: 'Show the sign-up link',
              defaultValue: true,
            ),
          ],
          onSubmit: (_, overrides) => s.emit('onSubmit(${overrides.keys.join(', ')})'),
          builder: form,
        ),
      );
    },
    code: (s) => '''
${s.story == 'connected' ? 'FlowVariablesForm(flowId: flowId, ouId: ouId,' : 'BaseFlowVariables(variables: variables, onSubmit: (values, overrides) {},'}
  builder: (context, form) => Column(children: [
    for (final variable in form.variables)
      variable.type == FlowVariableTypes.booleanInput
          ? SwitchListTile(
              title: Text(variable.label ?? variable.identifier),
              value: form.values[variable.identifier] == true,
              onChanged: form.getRule(variable).editable ? (on) => form.onChanged(variable.identifier, on) : null,
            )
          : TextFormField(
              initialValue: '\${form.values[variable.identifier] ?? ''}',
              enabled: form.getRule(variable).editable,
              decoration: InputDecoration(
                labelText: variable.label ?? variable.identifier,
                errorText: form.errors[variable.identifier],
              ),
              onChanged: (text) => form.onChanged(variable.identifier, text),
            ),
    FilledButton(onPressed: form.isSubmitting ? null : form.submit, child: const Text('Save')),
  ]),
)''',
  ),
  ComponentDef(
    id: 'customUserList',
    name: 'UserList → DataTable',
    category: 'Custom rendering',
    stories: _stories,
    controls: const [ControlDef.choice('limit', ['2', '5', '20'])],
    defaults: const {'limit': '2'},
    build: (context, s) {
      final limit = int.tryParse(s.text('limit')) ?? 2;
      return _themed(
        s,
        s.story == 'connected'
            ? UserList(
                limit: limit,
                onSelect: (user) => s.emit('onSelect ${user.id}'),
                builder: (context, list) => _UserTable(list: list),
              )
            : _SampleUserList(key: ValueKey(limit), limit: limit, emit: s.emit),
      );
    },
    code: (s) => '''
${s.story == 'connected' ? 'UserList(limit: ${s.text('limit')},' : 'BaseUserList(users: page, totalResults: total,'}
  builder: (context, list) => Column(children: [
    DataTable(
      columns: const [DataColumn(label: Text('Name')), DataColumn(label: Text('Type'))],
      rows: [
        for (final user in list.rows)
          DataRow(
            selected: user.id == list.selectedId,
            onSelectChanged: (_) => list.onSelect?.call(user),
            cells: [DataCell(Text(user.display ?? user.id)), DataCell(Text(user.type))],
          ),
      ],
    ),
    Row(children: [
      TextButton(onPressed: () => list.onPageChange?.call(list.offset - list.limit), child: const Text('Previous')),
      TextButton(onPressed: () => list.onPageChange?.call(list.offset + list.limit), child: const Text('Next')),
    ]),
  ]),
)''',
  ),
  ComponentDef(
    id: 'customGroupCreate',
    name: 'GroupCreate → Material form',
    category: 'Custom rendering',
    stories: _stories,
    build: (context, s) => _themed(
      s,
      s.story == 'connected'
          ? GroupCreate(
              onCreated: (group) => s.emit('onCreated ${group.id}'),
              builder: (context, form) => _GroupForm(form: form),
            )
          : BaseGroupCreate(
              onSubmit: (submission) => s.emit('onSubmit ${submission.name}'),
              onCancel: () => s.emit('onCancel'),
              builder: (context, form) => _GroupForm(form: form),
            ),
    ),
    code: (s) => '''
${s.story == 'connected' ? 'GroupCreate(onCreated: (group) => open(group.id),' : 'BaseGroupCreate(onSubmit: (submission) {},'}
  builder: (context, form) => Column(children: [
    TextField(decoration: const InputDecoration(labelText: 'Name'), onChanged: form.onNameChanged),
    TextField(decoration: const InputDecoration(labelText: 'Description'), onChanged: form.onDescriptionChanged),
    if (form.error != null) Text(form.error!),
    FilledButton(onPressed: form.isValid && !form.isSubmitting ? form.submit : null, child: const Text('Create group')),
  ]),
)''',
  ),
  ComponentDef(
    id: 'customUserDetails',
    name: 'UserDetails → Card',
    category: 'Custom rendering',
    stories: _stories,
    controls: const [ControlDef.text('userId')],
    defaults: const {'userId': ''},
    build: (context, s) {
      if (s.story == 'connected' && s.text('userId').isEmpty) {
        return const Text('Set userId to an ID from your server.');
      }
      return _themed(
        s,
        s.story == 'connected'
            ? UserDetails(
                userId: s.text('userId'),
                deletable: true,
                lifecycleActions: true,
                attributeVerification: true,
                credentialReset: true,
                onDeleted: () => s.emit('onDeleted'),
                builder: (context, details) => _UserCard(details: details),
              )
            : _SampleUserDetails(s: s),
      );
    },
    code: (s) => '''
${s.story == 'connected' ? "UserDetails(userId: '${s.text('userId')}', deletable: true, lifecycleActions: true, attributeVerification: true, credentialReset: true," : 'BaseUserDetails(user: user, groups: groups, userSchema: userType.schema, onDelete: () {}, lifecycleActions: actions, onLifecycleAction: run, onSendVerification: send, resettableCredentials: credentials, onSendCredentialReset: sendReset,'}
  builder: (context, details) {
    // One operation at a time: no lifecycle action or delete while another runs.
    final busy = details.isRunningLifecycleAction || details.isDeleting || details.isUpdating ||
        details.isSendingVerification || details.isSendingCredentialReset;
    return Card(
      child: Column(children: [
        ListTile(title: Text(details.displayName), subtitle: Text(details.user?.status?.value ?? '')),
        for (final entry in details.attributes.entries) Text('\${entry.key}: \${entry.value}'),
        // A failed send reaches a custom render only as details.error.
        if (details.error case final error?) Text(error),
        Wrap(children: [for (final group in details.groups) Chip(label: Text(group.name))]),
        // Ask before suspending or unsuspending; an unlock can run straight away.
        for (final action in details.lifecycleActions)
          TextButton(onPressed: busy ? null : () => details.onLifecycleAction!(action, null), child: Text(action.name)),
        if (details.sentVerification case final sent?) Text('Link sent to \${sent.maskedDestination ?? 'the user'}'),
        for (final name in details.verifiableAttributes)
          Row(children: [
            Text('\$name: \${details.verifiedAttributes?[name] != null ? 'verified' : 'not verified'}'),
            if (details.sendableAttributes.contains(name))
              TextButton(
                onPressed: details.onSendVerification == null ? null : () => details.onSendVerification!(name),
                child: const Text('Verify'),
              ),
          ]),
        if (details.sentCredentialReset case final sent?) Text('Reset link sent for \$sent'),
        // The current value stops working once the link is sent, so ask first.
        for (final name in details.resettableCredentials)
          TextButton(
            onPressed: details.onSendCredentialReset == null ? null : () => confirmThen(() => details.onSendCredentialReset!(name)),
            child: Text('Send reset link: \$name'),
          ),
        if (details.credentialResetHeld) const Text('No reset while the account is suspended or expired.'),
        if (details.onDelete != null) TextButton(onPressed: busy ? null : details.onDelete, child: const Text('Delete')),
      ]),
    );
  },
)''',
  ),
  ComponentDef(
    id: 'customVerifyAttribute',
    name: 'VerifyAttribute → Card',
    category: 'Custom rendering',
    stories: _stories,
    controls: const [
      ControlDef.choice('attribute', ['email', 'mobile_number']),
      ControlDef.text('flowHandle'),
    ],
    defaults: const {
      'attribute': 'email',
      'flowHandle': AttributeVerification.defaultFlowHandle,
    },
    build: (context, s) => _themed(
      s,
      _CustomVerifyAttribute(
        key: ValueKey(
          '${s.story}|${s.text('attribute')}|${s.text('flowHandle')}',
        ),
        story: s,
      ),
    ),
    code: (s) => '''
${s.story == 'connected' ? 'VerifyAttribute(onCancel: () => close(),' : 'BaseVerifyAttribute('}
  attribute: ${lit(s.text('attribute'))},
  builder: (context, step) => Card(
    child: Column(children: [
      Text(step.title),
      if (step.destinationMessage != null) Text(step.destinationMessage!),
      for (final name in step.inputNames)
        TextField(onChanged: (value) => step.onValueChanged(name, value)),
      if (step.error != null) Text(step.error!),
      if (step.successMessage != null) Text(step.successMessage!),
      if (step.submitActionId != null)
        FilledButton(onPressed: () => step.submit(step.submitActionId!), child: const Text('Verify')),
      if (step.resendActionId != null)
        TextButton(onPressed: () => step.resend(step.resendActionId!), child: const Text('Resend')),
    ]),
  ),
)''',
  ),
  ComponentDef(
    id: 'customApplicationDetails',
    name: 'ApplicationDetails → Card',
    category: 'Custom rendering',
    stories: _stories,
    controls: const [ControlDef.text('applicationId')],
    defaults: const {'applicationId': ''},
    build: (context, s) {
      if (s.story == 'connected' && s.text('applicationId').isEmpty) {
        return const Text('Set applicationId to an ID from your server.');
      }
      return _themed(
        s,
        s.story == 'connected'
            ? ApplicationDetails(
                applicationId: s.text('applicationId'),
                secretRegenerable: true,
                builder: (context, details) => _ApplicationCard(details: details),
              )
            : _SampleApplicationDetails(emit: s.emit),
      );
    },
    code: (s) => '''
${s.story == 'connected' ? "ApplicationDetails(applicationId: '${s.text('applicationId')}', secretRegenerable: true," : 'BaseApplicationDetails(application: application, clientSecret: secret, onRegenerateSecret: regenerate, onSecretDismissed: forget,'}
  builder: (context, details) => Card(
    child: Column(children: [
      ListTile(title: Text(details.application?.name ?? ''), subtitle: Text(details.application?.oauth2Config?.clientId ?? '')),
      if (details.clientSecret != null) ...[
        SelectableText(details.clientSecret!),
        TextButton(onPressed: details.onSecretDismissed, child: const Text('I have copied it')),
      ],
      // Ask for confirmation before calling onRegenerateSecret.
      if (details.onRegenerateSecret != null)
        TextButton(onPressed: () => confirmThen(details.onRegenerateSecret!), child: const Text('Regenerate secret')),
    ]),
  ),
)''',
  ),
];

/// Regenerates a sample secret and forgets it once dismissed, the way an application holding the
/// data would.
class _SampleApplicationDetails extends StatefulWidget {
  final void Function(String action) emit;

  const _SampleApplicationDetails({required this.emit});

  @override
  State<_SampleApplicationDetails> createState() => _SampleApplicationDetailsState();
}

class _SampleApplicationDetailsState extends State<_SampleApplicationDetails> {
  String? _secret;

  @override
  Widget build(BuildContext context) => BaseApplicationDetails(
        application: _detailApplication,
        clientSecret: _secret,
        onRegenerateSecret: () {
          setState(() => _secret = 'sample-secret-${DateTime.now().millisecondsSinceEpoch % 10000}');
          widget.emit('onRegenerateSecret');
        },
        onSecretDismissed: () {
          setState(() => _secret = null);
          widget.emit('onSecretDismissed');
        },
        builder: (context, details) => _ApplicationCard(details: details),
      );
}

/// The application details state drawn as a Material card, with a confirmation dialog before the
/// secret is regenerated.
class _ApplicationCard extends StatelessWidget {
  final ApplicationDetailsState details;

  const _ApplicationCard({required this.details});

  Future<void> _confirmRegenerate(BuildContext context, VoidCallback regenerate) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Regenerate the client secret?'),
        content: const Text('Anything using the current secret stops working.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(
            key: const Key('playground-custom-application-confirm'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Regenerate'),
          ),
        ],
      ),
    );
    if (confirmed ?? false) regenerate();
  }

  @override
  Widget build(BuildContext context) {
    final application = details.application;
    if (details.isLoading && application == null) return const Center(child: CircularProgressIndicator());
    final oauth = application?.oauth2Config;
    final regenerate = details.onRegenerateSecret;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (details.error != null)
              Text(details.error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.apps),
              title: Text(application?.name ?? ''),
              subtitle: Text(oauth?.clientId ?? ''),
            ),
            Wrap(spacing: 6, children: [for (final grant in oauth?.grantTypes ?? const <String>[]) Chip(label: Text(grant))]),
            for (final uri in oauth?.redirectUris ?? const <String>[]) Text(uri),
            if (details.clientSecret != null) ...[
              const SizedBox(height: 8),
              SelectableText(details.clientSecret!, key: const Key('playground-custom-application-secret')),
              TextButton(onPressed: details.onSecretDismissed, child: const Text('I have copied it')),
            ],
            if (regenerate != null)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  key: const Key('playground-custom-application-regenerate'),
                  onPressed: details.isRegeneratingSecret ? null : () => _confirmRegenerate(context, regenerate),
                  child: const Text('Regenerate secret'),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Pages and selects the sample users, the way an application holding the data would.
class _SampleUserList extends StatefulWidget {
  final int limit;
  final void Function(String action) emit;

  const _SampleUserList({super.key, required this.limit, required this.emit});

  @override
  State<_SampleUserList> createState() => _SampleUserListState();
}

class _SampleUserListState extends State<_SampleUserList> {
  int _offset = 0;
  String? _selected;

  @override
  Widget build(BuildContext context) => BaseUserList(
        users: _users.skip(_offset).take(widget.limit).toList(),
        totalResults: _users.length,
        limit: widget.limit,
        offset: _offset,
        selectedUserId: _selected,
        onPageChange: (offset) {
          setState(() => _offset = offset);
          widget.emit('onPageChange $offset');
        },
        onSelect: (user) {
          setState(() => _selected = user.id);
          widget.emit('onSelect ${user.id}');
        },
        builder: (context, list) => _UserTable(list: list),
      );
}

/// The list state drawn as a Material DataTable with a pager.
class _UserTable extends StatelessWidget {
  final AdminListState<ManagedUser> list;

  const _UserTable({required this.list});

  @override
  Widget build(BuildContext context) {
    final onPageChange = list.onPageChange;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (list.isLoading && list.rows.isEmpty) const LinearProgressIndicator(),
        if (list.error != null) Text(list.error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
        DataTable(
          key: const Key('playground-custom-user-table'),
          showCheckboxColumn: false,
          columns: const [DataColumn(label: Text('Name')), DataColumn(label: Text('Type'))],
          rows: [
            for (final user in list.rows)
              DataRow(
                selected: user.id == list.selectedId,
                onSelectChanged: list.onSelect == null ? null : (_) => list.onSelect!(user),
                cells: [DataCell(Text(_name(user))), DataCell(Text(user.type))],
              ),
          ],
        ),
        if (onPageChange != null)
          Row(
            children: [
              TextButton(
                onPressed: list.offset > 0 ? () => onPageChange(list.offset - list.limit) : null,
                child: const Text('Previous'),
              ),
              Expanded(
                child: Text(
                  '${list.offset + 1}–${list.offset + list.rows.length} of ${list.totalResults}',
                  textAlign: TextAlign.center,
                ),
              ),
              TextButton(
                onPressed:
                    list.offset + list.limit < list.totalResults ? () => onPageChange(list.offset + list.limit) : null,
                child: const Text('Next'),
              ),
            ],
          ),
      ],
    );
  }
}

/// The group form state drawn with Material text fields.
class _GroupForm extends StatelessWidget {
  final NamedResourceFormState form;

  const _GroupForm({required this.form});

  @override
  Widget build(BuildContext context) => Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('New group', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 12),
              TextField(
                key: const Key('playground-custom-group-name'),
                decoration: const InputDecoration(labelText: 'Name', border: OutlineInputBorder()),
                onChanged: form.onNameChanged,
              ),
              const SizedBox(height: 12),
              TextField(
                decoration: const InputDecoration(labelText: 'Description', border: OutlineInputBorder()),
                minLines: 2,
                maxLines: 4,
                onChanged: form.onDescriptionChanged,
              ),
              if (form.error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(form.error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  if (form.onCancel != null) TextButton(onPressed: form.onCancel, child: const Text('Cancel')),
                  FilledButton(
                    onPressed: form.isValid && !form.isSubmitting ? form.submit : null,
                    child: Text(form.isSubmitting ? 'Creating…' : 'Create group'),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
}

/// The Base user details with sample data; a sent link shows its sample result.
class _SampleUserDetails extends StatefulWidget {
  final StoryContext s;

  const _SampleUserDetails({required this.s});

  @override
  State<_SampleUserDetails> createState() => _SampleUserDetailsState();
}

class _SampleUserDetailsState extends State<_SampleUserDetails> {
  UserAttributeVerificationResult? _sent;
  String? _resetSent;

  @override
  Widget build(BuildContext context) => BaseUserDetails(
        user: _detailUser,
        groups: _memberships,
        userSchema: _detailUserSchema,
        onDelete: () => widget.s.emit('onDelete'),
        lifecycleActions: const [AccountLifecycleAction.unlock, AccountLifecycleAction.suspend],
        onLifecycleAction: (action, note) => widget.s.emit('onLifecycleAction: ${action.name}'),
        sentVerification: _sent,
        onSendVerification: (attribute) {
          setState(() {
            _resetSent = null;
            _sent = const UserAttributeVerificationResult(channel: 'email', maskedDestination: 'a•••@example.com');
          });
          widget.s.emit('onSendVerification: $attribute');
        },
        resettableCredentials: AdminCredentialReset.resettableCredentials(_detailUserSchema),
        sentCredentialReset: _resetSent,
        onSendCredentialReset: (credential) {
          setState(() {
            _sent = null;
            _resetSent = credential;
          });
          widget.s.emit('onSendCredentialReset: $credential');
        },
        builder: (context, details) => _UserCard(details: details),
      );
}

/// The user details state drawn as a Material card with chips.
class _UserCard extends StatelessWidget {
  final UserDetailsState details;

  const _UserCard({required this.details});

  // One operation at a time: no lifecycle action or delete while another runs.
  bool get _busy =>
      details.isRunningLifecycleAction ||
      details.isDeleting ||
      details.isUpdating ||
      details.isSendingVerification ||
      details.isSendingCredentialReset;

  @override
  Widget build(BuildContext context) {
    final user = details.user;
    if (details.isLoading && user == null) return const Center(child: CircularProgressIndicator());
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: CircleAvatar(child: Text(details.displayName.isEmpty ? '?' : details.displayName[0])),
              title: Text(details.displayName),
              subtitle: Text(
                user == null
                    ? ''
                    : [user.type, user.ouHandle ?? user.ouId, if (user.status != null) user.status!.value].join(' · '),
              ),
            ),
            for (final entry in details.attributes.entries) Text('${entry.key}: ${entry.value}'),
            // A failed send reaches a custom render only here.
            if (details.error case final error?)
              Text(error, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            if (details.sentVerification case final sent?)
              Text(
                'Link sent to ${sent.maskedDestination ?? 'the user'}',
                style: TextStyle(color: Theme.of(context).colorScheme.primary),
              ),
            for (final name in details.verifiableAttributes)
              Row(
                children: [
                  Text('$name: ${details.verifiedAttributes?[name] != null ? 'verified' : 'not verified'}'),
                  if (details.sendableAttributes.contains(name))
                    TextButton(
                      onPressed: switch (details.onSendVerification) {
                        final send? => () => send(name),
                        null => null,
                      },
                      child: Text('Verify', semanticsLabel: 'Verify $name'),
                    ),
                ],
              ),
            if (details.sentCredentialReset case final sent?)
              Text(
                'Reset link sent for $sent',
                style: TextStyle(color: Theme.of(context).colorScheme.primary),
              ),
            for (final name in details.resettableCredentials)
              Row(
                children: [
                  Text('$name: credential'),
                  TextButton(
                    onPressed: switch (details.onSendCredentialReset) {
                      final send? => () => _confirmReset(context, name, send),
                      null => null,
                    },
                    child: Text('Send reset link', semanticsLabel: 'Send reset link $name'),
                  ),
                ],
              ),
            if (details.credentialResetHeld)
              Text(
                'No reset link while the account is suspended or expired.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            const SizedBox(height: 8),
            Wrap(spacing: 6, children: [for (final group in details.groups) Chip(label: Text(group.name))]),
            if (details.lifecycleActions.isNotEmpty)
              Wrap(
                spacing: 6,
                children: [
                  for (final action in details.lifecycleActions)
                    OutlinedButton(
                      onPressed: _busy ? null : () => _runLifecycle(context, action),
                      child: Text(action.name),
                    ),
                ],
              ),
            if (details.onDelete != null)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(onPressed: _busy ? null : details.onDelete, child: const Text('Delete user')),
              ),
          ],
        ),
      ),
    );
  }

  /// Asks before sending a reset link, since the current value stops working once it is sent.
  Future<void> _confirmReset(BuildContext context, String name, ValueChanged<String> send) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        content: Text('Send ${details.displayName} a reset link for $name? The current value stops working.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Send')),
        ],
      ),
    );
    if (confirmed == true) send(name);
  }

  /// Unlocks straight away; asks before suspending or unsuspending, as the specification requires.
  Future<void> _runLifecycle(BuildContext context, AccountLifecycleAction action) async {
    final run = details.onLifecycleAction;
    if (run == null) return;
    if (action == AccountLifecycleAction.unlock) return run(action, null);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        content: Text('${action.name} ${details.displayName}?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(action.name)),
        ],
      ),
    );
    if (confirmed == true) run(action, null);
  }
}

/// Starting a verification sends a message, so the story waits for a tap; Close in the connected
/// story ends it, and a new tap starts another.
class _CustomVerifyAttribute extends StatefulWidget {
  final StoryContext story;

  const _CustomVerifyAttribute({super.key, required this.story});

  @override
  State<_CustomVerifyAttribute> createState() => _CustomVerifyAttributeState();
}

class _CustomVerifyAttributeState extends State<_CustomVerifyAttribute> {
  bool _started = false;

  @override
  Widget build(BuildContext context) {
    final s = widget.story;
    if (!_started) {
      return Align(
        alignment: Alignment.centerLeft,
        child: FilledButton(
          onPressed: () => setState(() => _started = true),
          child: Text('Send a code to ${s.text('attribute')}'),
        ),
      );
    }
    if (s.story == 'connected') {
      return VerifyAttribute(
        attribute: s.text('attribute'),
        flowHandle: s.text('flowHandle'),
        onComplete: () => s.emit('onComplete'),
        onDone: () => s.emit('onDone'),
        onError: (error) => s.emit('onError(${error.code.value})'),
        onCancel: () => setState(() => _started = false),
        builder: (context, step) => _VerificationCard(step: step),
      );
    }
    return BaseVerifyAttribute(
      attribute: s.text('attribute'),
      flowHandle: s.text('flowHandle'),
      onComplete: () => s.emit('onComplete'),
      onDone: () => s.emit('onDone'),
      onError: (error) => s.emit('onError(${error.code.value})'),
      builder: (context, step) => _VerificationCard(step: step),
    );
  }
}

/// A verification step drawn as a Material card: the SDK's inputs, actions and messages, none of its UI.
class _VerificationCard extends StatelessWidget {
  final VerifyAttributeState step;

  const _VerificationCard({required this.step});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final active = step.phase == VerifyAttributePhase.active;
    final submitId = step.submitActionId;
    final resendId = step.resendActionId;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (step.phase == VerifyAttributePhase.loading)
              const LinearProgressIndicator(),
            if (active) ...[
              Text(step.title, style: theme.textTheme.titleLarge),
              if (step.destinationMessage != null)
                Text(step.destinationMessage!),
              for (final name in step.inputNames)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: TextField(
                    key: ValueKey(
                      'playground-custom-verify-$name-${step.stepCount}',
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Code',
                      border: OutlineInputBorder(),
                    ),
                    keyboardType: TextInputType.number,
                    onChanged: (value) => step.onValueChanged(name, value),
                  ),
                ),
            ],
            if (step.error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  step.error!,
                  style: TextStyle(color: theme.colorScheme.error),
                ),
              ),
            if (step.successMessage != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  step.successMessage!,
                  style: TextStyle(color: theme.colorScheme.primary),
                ),
              ),
            const SizedBox(height: 12),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              children: [
                if (step.onCancel != null)
                  TextButton(
                    onPressed: step.onCancel,
                    child: const Text('Close'),
                  ),
                if (resendId != null)
                  TextButton(
                    onPressed:
                        step.isLoading ? null : () => step.resend(resendId),
                    child: const Text('Resend'),
                  ),
                if (active && submitId != null)
                  FilledButton(
                    onPressed:
                        step.isLoading ? null : () => step.submit(submitId),
                    child: Text(step.isLoading ? 'Verifying…' : 'Verify'),
                  ),
                if (step.isAwaitingLink)
                  FilledButton(
                    onPressed: step.isLoading ? null : step.done,
                    child: const Text('Done'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _FlowVariablesMaterialForm extends StatelessWidget {
  final FlowVariablesFormState form;

  const _FlowVariablesMaterialForm({required this.form});

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final variable in form.variables)
            variable.type == FlowVariableTypes.booleanInput
                ? SwitchListTile(
                    title: Text(variable.label ?? variable.identifier),
                    value: form.values[variable.identifier] == true,
                    onChanged:
                        form.getRule(variable).editable ? (on) => form.onChanged(variable.identifier, on) : null,
                  )
                : Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: TextFormField(
                      initialValue: '${form.values[variable.identifier] ?? ''}',
                      enabled: form.getRule(variable).editable,
                      decoration: InputDecoration(
                        labelText: variable.label ?? variable.identifier,
                        errorText: form.errors[variable.identifier],
                      ),
                      onChanged: (text) => form.onChanged(variable.identifier, text),
                    ),
                  ),
          if (form.error != null) Text(form.error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton(onPressed: form.isSubmitting ? null : form.submit, child: const Text('Save')),
          ),
        ],
      );
}
