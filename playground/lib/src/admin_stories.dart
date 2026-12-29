// Copyright 2026 The ThunderID Authors
// SPDX-License-Identifier: Apache-2.0

import 'package:material_ui/material_ui.dart';
import 'package:thunderid_flutter/thunderid_flutter.dart';

import 'stories.dart';

// Stories for the admin components. Each has a Connected story (the real widget, talking to the
// management API with the signed-in user's token) and a Base story (the presentational variant
// fed the sample records below, so it renders without a server).

/// Ids picked in a Connected list story, used by the detail stories when their id control is
/// empty: select a row in GroupList, then open GroupMembers or GroupDetails.
final Map<String, String> _picked = {};

const _ou = 'ou-default';

const _sampleUsers = [
  ManagedUser(
    id: 'u-ada',
    ouId: _ou,
    ouHandle: 'default',
    type: 'customer',
    attributes: {'username': 'ada', 'email': 'ada@example.com', 'given_name': 'Ada', 'family_name': 'Lovelace'},
  ),
  ManagedUser(id: 'u-grace', ouId: _ou, ouHandle: 'default', type: 'employee', display: 'Grace Hopper'),
  ManagedUser(id: 'u-alan', ouId: _ou, ouHandle: 'default', type: 'employee', isReadOnly: true, display: 'Alan Turing'),
];

const _sampleGroups = [
  Group(id: 'g-eng', name: 'Engineering', ouId: _ou, ouHandle: 'default', description: 'Builds the product'),
  Group(id: 'g-support', name: 'Support', ouId: _ou, ouHandle: 'default', description: 'Answers customers'),
];

const _sampleMemberships = [
  MembershipGroup(id: 'g-eng', name: 'Engineering', ouId: _ou),
  MembershipGroup(id: 'g-support', name: 'Support', ouId: _ou),
];

const _sampleRoles = [
  Role(
    id: 'r-admin',
    name: 'Administrator',
    ouId: _ou,
    description: 'Manages everything',
    permissions: [
      RoleResourcePermissions(resourceServerId: 'rs-system', permissions: ['system']),
      RoleResourcePermissions(resourceServerId: 'rs-orders', permissions: ['orders:read', 'orders:write']),
    ],
  ),
  Role(id: 'r-viewer', name: 'Viewer', ouId: _ou, description: 'Read-only access', isReadOnly: true),
];

/// The permissions each sample resource server's actions grant, to pick from when editing.
const _samplePermissionOptions = {
  'rs-system': ['system'],
  'rs-orders': ['orders:read', 'orders:write', 'orders:delete'],
};

const _sampleAgents = [
  Agent(
    id: 'a-concierge',
    name: 'Concierge',
    ouId: _ou,
    ouHandle: 'default',
    type: 'assistant',
    description: 'Books travel for employees',
    clientId: 'concierge-client',
    owner: AgentOwner(id: 'u-ada'),
  ),
  Agent(id: 'a-triage', name: 'Ticket triage', ouId: _ou, type: 'worker', clientId: 'triage-client'),
  Agent(
    id: 'a-spending',
    name: 'Spending assistant',
    ouId: _ou,
    type: 'assistant',
    clientId: 'spending-client',
    owner: AgentOwner(id: 'u-ada'),
    kind: AgentKind.personal,
  ),
];

const _sampleMembers = [
  GroupMember(id: 'u-ada', type: GroupMemberType.user, display: 'Ada Lovelace'),
  GroupMember(id: 'a-concierge', type: GroupMemberType.agent, display: 'Concierge'),
];

const _sampleMemberCandidates = {
  GroupMemberType.user: [IdentityCandidate(id: 'u-grace', label: 'Grace Hopper')],
  GroupMemberType.agent: [IdentityCandidate(id: 'a-triage', label: 'Ticket triage')],
};

const _sampleAssignments = [
  RoleAssignment(id: 'u-ada', type: RoleAssigneeType.user, display: 'Ada Lovelace'),
  RoleAssignment(id: 'g-eng', type: RoleAssigneeType.group, display: 'Engineering'),
];

const _sampleAssigneeCandidates = {
  RoleAssigneeType.user: [IdentityCandidate(id: 'u-grace', label: 'Grace Hopper')],
  RoleAssigneeType.group: [IdentityCandidate(id: 'g-support', label: 'Support')],
  RoleAssigneeType.agent: [IdentityCandidate(id: 'a-concierge', label: 'Concierge')],
};

const _sampleTypes = [
  AdminSelectOption(value: 'customer', label: 'Customer'),
  AdminSelectOption(value: 'employee', label: 'Employee'),
];

const _sampleAgentTypes = [
  AdminSelectOption(value: 'assistant', label: 'Assistant'),
  AdminSelectOption(value: 'worker', label: 'Worker'),
];

const _sampleApplications = [
  BasicApplication(id: 'app-shop', name: 'Shop', clientId: 'shop-client', type: 'browser', status: 'ACTIVE'),
  BasicApplication(id: 'app-billing', name: 'Billing', clientId: 'billing-client', type: 'm2m', status: 'SUSPENDED'),
];

final _sampleApplication = Application.fromJson({
  'id': 'app-shop',
  'ouId': _ou,
  'name': 'Shop',
  'description': 'Storefront',
  'type': 'browser',
  'url': 'https://shop.example.com',
  'status': {'value': 'ACTIVE'},
  'inboundAuthConfig': [
    {
      'type': 'oauth2',
      'config': {
        'clientId': 'shop-client',
        'grantTypes': ['authorization_code', 'refresh_token'],
        'responseTypes': ['code'],
        'redirectUris': ['https://shop.example.com/callback'],
        'publicClient': false,
      },
    },
  ],
});

const _sampleFlows = [
  ManagedFlow(id: 'f-login', handle: 'login', name: 'Login', flowType: 'AUTHENTICATION', isOwnedByOU: false),
  ManagedFlow(id: 'f-signup', handle: 'signup', name: 'Sign-up', flowType: 'REGISTRATION', isOwnedByOU: false),
];

const _sampleVariables = [
  FlowVariableDefinition(
    identifier: 'supportEmail',
    type: FlowVariableTypes.emailInput,
    label: 'Support email',
    description: 'Shown on the sign-in page',
    defaultValue: 'help@example.com',
  ),
  FlowVariableDefinition(
    identifier: 'mfa',
    type: FlowVariableTypes.select,
    label: 'Second factor',
    defaultValue: 'EMAIL_OTP',
    options: ['SMS_OTP', 'EMAIL_OTP', 'TOTP'],
  ),
  FlowVariableDefinition(
    identifier: 'showSignUp',
    type: FlowVariableTypes.booleanInput,
    label: 'Show the sign-up link',
    defaultValue: true,
  ),
];

/// The unit may set the email and the second factor (but not TOTP); the sign-up link is the owner's.
const _sampleOverlay = ResolvedOverlay(
  isOwnedByOU: false,
  rules: {
    'variables.supportEmail': OverlayRule(editable: true),
    'variables.mfa': OverlayRule(editable: true, excludedValues: ['TOTP']),
  },
);

const _sampleProjects = [
  Project(id: 'p-storefront', handle: 'storefront', displayName: 'Storefront', description: 'Customer apps'),
  Project(id: 'p-backoffice', handle: 'backoffice', displayName: 'Back office', createdAt: '2026-01-02T03:04:05Z'),
];

const _sampleUnits = [
  BasicOrganizationUnit(id: 'ou-eng', handle: 'engineering', name: 'Engineering', description: 'Builds the product'),
  BasicOrganizationUnit(id: 'ou-sales', handle: 'sales', name: 'Sales'),
];

const _sampleUnit = OrganizationUnit(
  id: 'ou-eng',
  handle: 'engineering',
  name: 'Engineering',
  description: 'Builds the product',
  parent: 'ou-root',
);

final _samplePolicies = [
  SharingPolicy.fromJson(const {
    'id': 'pol-children',
    'initiatingOuId': 'ou-root',
    'version': 1,
    'childUnits': {
      'mode': 'all',
      'excludedOuIds': ['ou-sales'],
    },
  }),
  SharingPolicy.fromJson(const {
    'id': 'pol-chosen',
    'version': 3,
    'childUnits': {
      'mode': 'selected',
      'units': [
        {'ouId': 'ou-eng', 'reach': 'subtree'},
      ],
    },
  }),
];

const _sharingTypes = ['user', 'application', 'role', 'flow'];

// ── Controls ──────────────────────────────────────────────────────────────

const _states = ['data', 'loading', 'empty', 'forbidden'];
const _detailStates = ['data', 'loading', 'forbidden'];

/// The sample user's type schema, which makes its email verifiable and its password resettable.
const EntityTypeSchema _sampleUserSchema = {
  'username': {'type': 'string'},
  'email': {'type': 'email'},
  'password': {'type': 'string', 'credential': true},
  'given_name': {'type': 'string'},
  'family_name': {'type': 'string'},
};

/// The sample user's email verification record, and what a sent sample link reports.
const _sampleVerifiedEmail = {'email': VerifiedAttribute(verifiedAt: '2026-11-03T10:00:00Z')};
const _sampleSentVerification =
    UserAttributeVerificationResult(channel: 'email', emailSent: true, maskedDestination: 'a•••@example.com');

const _userDetailsBaseControls = [
  ControlDef.choice('state', _detailStates),
  ControlDef.choice('status', _accessStatuses),
  ControlDef.toggle('deletable'),
  ControlDef.toggle('editable'),
  ControlDef.toggle('lifecycleActions'),
  ControlDef.toggle('attributeVerification'),
  ControlDef.toggle('emailVerified'),
  ControlDef.toggle('linkSent'),
  ControlDef.toggle('credentialReset'),
  ControlDef.toggle('resetSent'),
];

const _accessStatuses = [
  AccessStatusValue.active,
  AccessStatusValue.locked,
  AccessStatusValue.suspended,
  AccessStatusValue.expired,
];

const _administrationModes = ['native', 'flow'];

AdministrationMode _mode(StoryContext s) =>
    s.text('administrationMode') == 'flow' ? AdministrationMode.flow : AdministrationMode.native;

/// The lifecycle actions a Base story offers for [status], as if the server configured every flow.
List<AccountLifecycleAction> _sampleLifecycleActions(AccountLifecycleSubjectKind kind, String status) =>
    getAccountLifecycleActions(kind, status, {for (final key in kind.flowConfigKeys.values) key: 'sample'});

AccountLifecycleCallback _emitLifecycle(StoryContext s) =>
    (action, note) => s.emit(note == null ? 'onLifecycleAction: ${action.name}' : 'onLifecycleAction: ${action.name}, $note');

const _listDefaults = {'title': '', 'limit': '10', 'state': 'data'};
const _connectedListControls = [ControlDef.text('title'), ControlDef.choice('limit', ['5', '10', '20'])];
const _baseListControls = [ControlDef.text('title'), ControlDef.choice('state', _states)];

const _createDefaults = {'title': '', 'submitting': false, 'showError': false};
const _connectedCreateControls = [ControlDef.text('ouId'), ControlDef.text('title')];
const _baseCreateControls = [ControlDef.text('title'), ControlDef.toggle('submitting'), ControlDef.toggle('showError')];

// ── Helpers ───────────────────────────────────────────────────────────────

/// Follows the preview's light/dark toggle; admin components theme from preferences.
ThunderIDPreferences _prefs(StoryContext s) =>
    ThunderIDPreferences(theme: ThemePreferences(mode: s.dark ? 'dark' : 'light'));

String? _opt(StoryContext s, String key) => s.text(key).isEmpty ? null : s.text(key);

/// The id a detail story renders: its control, else the row last picked in a list story.
String _id(StoryContext s, String control, String kind) => _opt(s, control) ?? _picked[kind] ?? '';

/// Flutter snippet: one named argument per line, empty entries dropped.
String _snippet(String widget, List<String?> args) {
  final lines = args.whereType<String>();
  return lines.isEmpty ? 'const $widget()' : '$widget(\n${lines.map((a) => '  $a,\n').join()})';
}

String? _litArg(StoryContext s, String key) => _opt(s, key) == null ? null : '$key: ${lit(s.text(key))}';

/// A forbidden error translated by the SDK, the way a Base component should receive it.
String? _error(BuildContext context, StoryContext s, String fallbackKey) => s.text('state') != 'forbidden'
    ? null
    : toManagementErrorMessage(
        ThunderIDProvider.of(context).i18n.resolve,
        const IAMApiException(ThunderIDErrorCode.forbidden, 'sample', statusCode: 403, operation: 'sample'),
        fallbackKey,
      );

String? _stateArgs(StoryContext s, String fallbackKey) => switch (s.text('state')) {
      'loading' => 'isLoading: true',
      'forbidden' => "error: toManagementErrorMessage(i18n.resolve, error, '$fallbackKey')",
      _ => null,
    };

Widget _needsId(String control, String list) => Padding(
      padding: const EdgeInsets.all(12),
      child: Text(
        'Set $control in Controls, or select a row in the Connected $list story.',
        textAlign: TextAlign.center,
        style: const TextStyle(fontSize: 13),
      ),
    );

ValueChanged<T> _select<T>(StoryContext s, String kind, String Function(T item) id) => (item) {
      _picked[kind] = id(item);
      s.emit('onSelect(${id(item)})');
    };

/// A list component: Connected (paged from the server) and Base (sample rows).
ComponentDef _list<T>({
  required String id,
  required String name,
  required String kind,
  required String itemsArg,
  required String errorKey,
  required List<T> sample,
  required String Function(T item) itemId,
  required Widget Function(StoryContext s, int limit, ValueChanged<T> onSelect) connected,
  required Widget Function(StoryContext s, List<T> items, String? error, ValueChanged<T> onSelect) base,
  List<ControlDef> extraConnected = const [],
  List<String? Function(StoryContext s)> extraArgs = const [],
}) =>
    ComponentDef(
      id: id,
      name: name,
      category: 'Admin',
      defaults: _listDefaults,
      controls: [..._connectedListControls, ...extraConnected],
      stories: const [
        StoryDef('connected', 'Connected'),
        StoryDef('base', 'Base (sample data)', controls: _baseListControls),
      ],
      build: (context, s) {
        final onSelect = _select<T>(s, kind, itemId);
        if (s.story == 'base') {
          return base(s, s.text('state') == 'empty' ? <T>[] : sample, _error(context, s, errorKey), onSelect);
        }
        final limit = int.tryParse(s.text('limit')) ?? 10;
        return KeyedSubtree(
          key: ValueKey('$id/$limit/${extraArgs.map((a) => a(s)).join()}'),
          child: connected(s, limit, onSelect),
        );
      },
      code: (s) => s.story == 'base'
          ? _snippet('Base$name', [
              '$itemsArg: ${s.text('state') == 'empty' ? 'const []' : itemsArg}',
              _stateArgs(s, errorKey),
              _litArg(s, 'title'),
              'onSelect: (item) {}',
            ])
          : _snippet(name, [
              if (s.text('limit') != '20') 'limit: ${s.text('limit')}',
              for (final arg in extraArgs) arg(s),
              _litArg(s, 'title'),
              'onSelect: (item) {}',
            ]),
    );

/// A create form: Connected (creates through the API in ouId) and Base (hands back the form).
ComponentDef _create({
  required String id,
  required String name,
  required String errorKey,
  required Widget Function(StoryContext s) connected,
  required Widget Function(BuildContext context, StoryContext s, String? error) base,
  List<String> baseArgs = const [],
  List<ControlDef> extraConnected = const [],
}) =>
    ComponentDef(
      id: id,
      name: name,
      category: 'Admin',
      defaults: _createDefaults,
      controls: [..._connectedCreateControls, ...extraConnected],
      stories: const [
        StoryDef('connected', 'Connected'),
        StoryDef('base', 'Base (no request)', controls: _baseCreateControls),
      ],
      build: (context, s) => s.story == 'base'
          ? base(
              context,
              s,
              s.flag('showError') ? ThunderIDProvider.of(context).i18n.resolve(errorKey) : null,
            )
          : KeyedSubtree(key: ValueKey('$id/${s.text('ouId')}'), child: connected(s)),
      code: (s) => s.story == 'base'
          ? _snippet('Base$name', [
              ...baseArgs,
              if (s.flag('submitting')) 'isSubmitting: true',
              if (s.flag('showError')) "error: i18n.resolve('$errorKey')",
              _litArg(s, 'title'),
              'onSubmit: (submission) {}',
              'onCancel: () {}',
            ])
          : _snippet(name, [
              _litArg(s, 'ouId'),
              if (id == 'agentCreate') _litArg(s, 'owner'),
              if (id == 'applicationCreate') 'onDone: () {}',
              _litArg(s, 'title'),
              'onCreated: (created) {}',
              'onCancel: () {}',
            ]),
    );

void Function(T) _emitWith<T>(StoryContext s, String action, String Function(T value) describe) =>
    (value) => s.emit('$action(${describe(value)})');

// ── Components ────────────────────────────────────────────────────────────

final List<ComponentDef> adminComponentDefs = [
  ComponentDef(
    id: 'sharedFlowList',
    name: 'SharedFlowList',
    category: 'Admin',
    defaults: const {'ouId': '', 'ownership': 'shared', 'limit': '10', 'title': '', 'state': 'data'},
    controls: const [
      ControlDef.text('ouId'),
      ControlDef.choice('ownership', ['shared', 'owned', 'all']),
      ControlDef.choice('limit', ['5', '10', '20']),
      ControlDef.text('title'),
    ],
    stories: const [
      StoryDef('connected', 'Connected'),
      StoryDef('base', 'Base (sample data)', controls: _baseListControls),
    ],
    build: (context, s) {
      final onSelect = _select<ManagedFlow>(s, 'flow', (f) => f.id);
      if (s.story == 'base') {
        final flows = s.text('state') == 'empty' ? const <ManagedFlow>[] : _sampleFlows;
        return BaseSharedFlowList(
          flows: flows,
          isLoading: s.text('state') == 'loading',
          error: _error(context, s, 'admin.flows.list.error'),
          title: _opt(s, 'title'),
          onSelect: onSelect,
          preferences: _prefs(s),
        );
      }
      final ouId = _opt(s, 'ouId') ?? ThunderIDProvider.of(context).defaultOuId;
      if (ouId == null) return _needsId('ouId', 'organization unit');
      final ownership = SharedFlowOwnership.values.byName(s.text('ownership'));
      final limit = int.tryParse(s.text('limit')) ?? 10;
      return SharedFlowList(
        key: ValueKey('sharedFlowList/$ouId/${ownership.name}/$limit'),
        ouId: ouId,
        ownership: ownership,
        limit: limit,
        title: _opt(s, 'title'),
        onSelect: onSelect,
        preferences: _prefs(s),
      );
    },
    code: (s) => s.story == 'base'
        ? _snippet('BaseSharedFlowList', [
            'flows: ${s.text('state') == 'empty' ? 'const []' : 'flows'}',
            _stateArgs(s, 'admin.flows.list.error'),
            _litArg(s, 'title'),
            'onSelect: (flow) {}',
          ])
        : _snippet('SharedFlowList', [
            'ouId: ${lit(_opt(s, 'ouId') ?? 'ou-id')}',
            if (s.text('ownership') != 'shared') 'ownership: SharedFlowOwnership.${s.text('ownership')}',
            if (s.text('limit') != '20') 'limit: ${s.text('limit')}',
            _litArg(s, 'title'),
            'onSelect: (flow) {}',
          ]),
  ),
  ComponentDef(
    id: 'flowVariablesForm',
    name: 'FlowVariablesForm',
    category: 'Admin',
    defaults: const {'flowId': '', 'ouId': '', 'scopeNotice': true, 'readOnly': false, 'submitting': false},
    controls: const [
      ControlDef.text('flowId'),
      ControlDef.text('ouId'),
      ControlDef.toggle('scopeNotice'),
      ControlDef.toggle('readOnly'),
    ],
    stories: const [
      StoryDef('connected', 'Connected'),
      StoryDef(
        'base',
        'Base (sample data)',
        controls: [ControlDef.toggle('scopeNotice'), ControlDef.toggle('readOnly'), ControlDef.toggle('submitting')],
      ),
    ],
    build: (context, s) {
      if (s.story == 'base') {
        return BaseFlowVariables(
          variables: _sampleVariables,
          overlay: _sampleOverlay,
          initialValues: const {'supportEmail': 'desk@example.com'},
          ouName: 'Retail',
          ownerName: 'Acme',
          showScopeNotice: s.flag('scopeNotice'),
          readOnly: s.flag('readOnly'),
          isSubmitting: s.flag('submitting'),
          onSubmit: (_, overrides) => s.emit('onSubmit(${overrides.keys.join(', ')})'),
          preferences: _prefs(s),
        );
      }
      final flowId = _id(s, 'flowId', 'flow');
      final ouId = _opt(s, 'ouId') ?? ThunderIDProvider.of(context).defaultOuId;
      if (flowId.isEmpty || ouId == null) return _needsId('flowId and ouId', 'SharedFlowList');
      return FlowVariablesForm(
        key: ValueKey('flowVariablesForm/$flowId/$ouId'),
        flowId: flowId,
        ouId: ouId,
        showScopeNotice: s.flag('scopeNotice'),
        readOnly: s.flag('readOnly'),
        onSaved: (values) => s.emit('onSaved(${values.keys.join(', ')})'),
        preferences: _prefs(s),
      );
    },
    code: (s) => s.story == 'base'
        ? _snippet('BaseFlowVariables', [
            'variables: variables',
            'overlay: overlay',
            if (s.flag('scopeNotice')) 'showScopeNotice: true',
            if (s.flag('readOnly')) 'readOnly: true',
            if (s.flag('submitting')) 'isSubmitting: true',
            'onSubmit: (values, overrides) {}',
          ])
        : _snippet('FlowVariablesForm', [
            'flowId: ${lit(_id(s, 'flowId', 'flow').isEmpty ? 'flow-id' : _id(s, 'flowId', 'flow'))}',
            'ouId: ${lit(_opt(s, 'ouId') ?? 'ou-id')}',
            if (s.flag('scopeNotice')) 'showScopeNotice: true',
            if (s.flag('readOnly')) 'readOnly: true',
            'onSaved: (values) {}',
          ]),
  ),
  _list<ManagedUser>(
    id: 'userList',
    name: 'UserList',
    kind: 'user',
    itemsArg: 'users',
    errorKey: 'admin.users.list.error',
    sample: _sampleUsers,
    itemId: (u) => u.id,
    extraConnected: const [ControlDef.text('filter')],
    extraArgs: [(s) => _litArg(s, 'filter')],
    connected: (s, limit, onSelect) =>
        UserList(limit: limit, filter: _opt(s, 'filter'), title: _opt(s, 'title'), onSelect: onSelect, preferences: _prefs(s)),
    base: (s, items, error, onSelect) => BaseUserList(
      users: items,
      isLoading: s.text('state') == 'loading',
      error: error,
      title: _opt(s, 'title'),
      onSelect: onSelect,
      totalResults: items.length,
      preferences: _prefs(s),
    ),
  ),
  _create(
    id: 'userCreate',
    name: 'UserCreate',
    errorKey: 'admin.users.create.error',
    baseArgs: const ['userTypes: userTypes'],
    connected: (s) => UserCreate(
      ouId: _opt(s, 'ouId'),
      title: _opt(s, 'title'),
      onCreated: _emitWith(s, 'onCreated', (u) => u.id),
      onCancel: () => s.emit('onCancel'),
      preferences: _prefs(s),
    ),
    base: (context, s, error) => BaseUserCreate(
      userTypes: _sampleTypes,
      isSubmitting: s.flag('submitting'),
      error: error,
      title: _opt(s, 'title'),
      onSubmit: _emitWith(s, 'onSubmit', (sub) => '${sub.type}, ${sub.attributes.keys.join('/')}'),
      onCancel: () => s.emit('onCancel'),
      preferences: _prefs(s),
    ),
  ),
  ComponentDef(
    id: 'userDetails',
    name: 'UserDetails',
    category: 'Admin',
    defaults: const {
      'userId': '',
      'deletable': false,
      'editable': true,
      'lifecycleActions': true,
      'attributeVerification': true,
      'emailVerified': false,
      'linkSent': false,
      'credentialReset': true,
      'resetSent': false,
      'administrationMode': 'native',
      'status': AccessStatusValue.locked,
      'state': 'data',
    },
    controls: const [
      ControlDef.text('userId'),
      ControlDef.toggle('deletable'),
      ControlDef.toggle('editable'),
      ControlDef.toggle('lifecycleActions'),
      ControlDef.toggle('attributeVerification'),
      ControlDef.toggle('credentialReset'),
      ControlDef.choice('administrationMode', _administrationModes),
    ],
    stories: const [
      StoryDef('connected', 'Connected'),
      StoryDef('base', 'Base (sample data)', controls: _userDetailsBaseControls),
      StoryDef(
        'verificationSent',
        'Verification link sent',
        preset: {'attributeVerification': true, 'linkSent': true, 'emailVerified': false},
        controls: _userDetailsBaseControls,
      ),
      StoryDef(
        'emailVerified',
        'Email verified',
        preset: {'attributeVerification': true, 'linkSent': false, 'emailVerified': true},
        controls: _userDetailsBaseControls,
      ),
      StoryDef(
        'credentialResetSent',
        'Credential reset link sent',
        preset: {'credentialReset': true, 'resetSent': true, 'linkSent': false, 'status': AccessStatusValue.locked},
        controls: _userDetailsBaseControls,
      ),
      StoryDef(
        'credentialResetHeld',
        'Credential reset held (suspended)',
        preset: {'credentialReset': true, 'resetSent': false, 'linkSent': false, 'status': AccessStatusValue.suspended},
        controls: _userDetailsBaseControls,
      ),
    ],
    build: (context, s) {
      if (s.story != 'connected') {
        final sample = _sampleUsers.first;
        final status = s.text('status');
        return BaseUserDetails(
          user: s.text('state') == 'data'
              ? ManagedUser(
                  id: sample.id,
                  ouId: sample.ouId,
                  ouHandle: sample.ouHandle,
                  type: sample.type,
                  attributes: sample.attributes,
                  status: AccessStatus(value: status),
                  verifiedAttributes: s.flag('emailVerified') ? _sampleVerifiedEmail : const {},
                )
              : null,
          groups: _sampleMemberships,
          userSchema: _sampleUserSchema,
          isLoading: s.text('state') == 'loading',
          error: _error(context, s, 'admin.users.details.error'),
          onDelete: s.flag('deletable') ? () => s.emit('onDelete') : null,
          onUpdate: s.flag('editable') ? _emitWith(s, 'onUpdate', (a) => '${a.length} attributes') : null,
          lifecycleActions: _sampleLifecycleActions(AccountLifecycleSubjectKind.user, status),
          onLifecycleAction: s.flag('lifecycleActions') ? _emitLifecycle(s) : null,
          onSendVerification:
              s.flag('attributeVerification') ? _emitWith(s, 'onSendVerification', (String a) => a) : null,
          sentVerification: s.flag('linkSent') ? _sampleSentVerification : null,
          resettableCredentials: AdminCredentialReset.resettableCredentials(_sampleUserSchema),
          onSendCredentialReset:
              s.flag('credentialReset') ? _emitWith(s, 'onSendCredentialReset', (String c) => c) : null,
          sentCredentialReset: s.flag('resetSent') ? 'password' : null,
          preferences: _prefs(s),
        );
      }
      final userId = _id(s, 'userId', 'user');
      if (userId.isEmpty) return _needsId('userId', 'UserList');
      return UserDetails(
        key: ValueKey('userDetails/$userId'),
        userId: userId,
        deletable: s.flag('deletable'),
        editable: s.flag('editable'),
        lifecycleActions: s.flag('lifecycleActions'),
        attributeVerification: s.flag('attributeVerification'),
        credentialReset: s.flag('credentialReset'),
        administrationMode: _mode(s),
        onDeleted: () => s.emit('onDeleted'),
        preferences: _prefs(s),
      );
    },
    code: (s) => s.story != 'connected'
        ? _snippet('BaseUserDetails', [
            'user: user',
            'groups: groups',
            'userSchema: userType.schema',
            _stateArgs(s, 'admin.users.details.error'),
            if (s.flag('deletable')) 'onDelete: () {}',
            if (s.flag('editable')) 'onUpdate: (attributes) {}',
            if (s.flag('lifecycleActions')) 'lifecycleActions: lifecycleActions',
            if (s.flag('lifecycleActions')) 'onLifecycleAction: (action, operatorNote) {}',
            if (s.flag('attributeVerification'))
              'onSendVerification: (attribute) => client.sendUserAttributeVerification(user.id, attribute)',
            if (s.flag('attributeVerification') && s.flag('linkSent')) 'sentVerification: sentVerification',
            // `reset` is resources.sendUserCredentialResetMutation(); mutate keeps a refusal in reset.error.
            if (s.flag('credentialReset'))
              'resettableCredentials: AdminCredentialReset.resettableCredentials(userType.schema)',
            // Clear the last result first, so a refused retry does not show the earlier success.
            if (s.flag('credentialReset'))
              'onSendCredentialReset: (credential) {\n'
                  '    reset.reset();\n'
                  '    reset.mutate((userId: user.id, credential: credential, handle: null));\n'
                  '  }',
            if (s.flag('credentialReset') && s.text('state') != 'forbidden')
              "error: toManagementErrorMessage(i18n.resolve, reset.error, 'admin.users.details.credentials.error')",
            if (s.flag('credentialReset')) 'isSendingCredentialReset: reset.isLoading',
            if (s.flag('credentialReset')) 'sentCredentialReset: reset.data',
          ])
        : _snippet('UserDetails', [
            'userId: ${lit(_id(s, 'userId', 'user').isEmpty ? 'user-id' : _id(s, 'userId', 'user'))}',
            if (s.flag('deletable')) 'deletable: true',
            if (s.flag('editable')) 'editable: true',
            if (s.flag('lifecycleActions')) 'lifecycleActions: true',
            if (s.flag('attributeVerification')) 'attributeVerification: true',
            if (s.flag('credentialReset')) 'credentialReset: true',
            if (_mode(s) == AdministrationMode.flow) 'administrationMode: AdministrationMode.flow',
            'onDeleted: () {}',
          ]),
  ),
  _list<Group>(
    id: 'groupList',
    name: 'GroupList',
    kind: 'group',
    itemsArg: 'groups',
    errorKey: 'admin.groups.list.error',
    sample: _sampleGroups,
    itemId: (g) => g.id,
    connected: (s, limit, onSelect) =>
        GroupList(limit: limit, title: _opt(s, 'title'), onSelect: onSelect, preferences: _prefs(s)),
    base: (s, items, error, onSelect) => BaseGroupList(
      groups: items,
      isLoading: s.text('state') == 'loading',
      error: error,
      title: _opt(s, 'title'),
      onSelect: onSelect,
      totalResults: items.length,
      preferences: _prefs(s),
    ),
  ),
  _create(
    id: 'groupCreate',
    name: 'GroupCreate',
    errorKey: 'admin.groups.create.error',
    connected: (s) => GroupCreate(
      ouId: _opt(s, 'ouId'),
      title: _opt(s, 'title'),
      onCreated: _emitWith(s, 'onCreated', (g) => g.id),
      onCancel: () => s.emit('onCancel'),
      preferences: _prefs(s),
    ),
    base: (context, s, error) => BaseGroupCreate(
      isSubmitting: s.flag('submitting'),
      error: error,
      title: _opt(s, 'title'),
      onSubmit: _emitWith(s, 'onSubmit', (sub) => sub.name),
      onCancel: () => s.emit('onCancel'),
      preferences: _prefs(s),
    ),
  ),
  ComponentDef(
    id: 'groupMembers',
    name: 'GroupMembers',
    category: 'Admin',
    defaults: const {'groupId': '', 'editable': true, 'ouId': '', 'administrationMode': 'native', 'state': 'data'},
    controls: const [
      ControlDef.text('groupId'),
      ControlDef.toggle('editable'),
      ControlDef.text('ouId'),
      ControlDef.choice('administrationMode', _administrationModes),
    ],
    stories: const [
      StoryDef('connected', 'Connected'),
      StoryDef('base', 'Base (sample data)', controls: [ControlDef.choice('state', _states), ControlDef.toggle('editable')]),
    ],
    build: (context, s) {
      if (s.story == 'base') {
        final editable = s.flag('editable');
        return BaseGroupMembers(
          members: s.text('state') == 'empty' ? const [] : _sampleMembers,
          candidates: editable ? _sampleMemberCandidates : null,
          onAdd: editable ? _emitWith(s, 'onAdd', (m) => '${m.type.value}:${m.id}') : null,
          onRemove: editable ? _emitWith(s, 'onRemove', (m) => '${m.type.value}:${m.id}') : null,
          isLoading: s.text('state') == 'loading',
          error: _error(context, s, 'admin.groups.members.error'),
          preferences: _prefs(s),
        );
      }
      final groupId = _id(s, 'groupId', 'group');
      if (groupId.isEmpty) return _needsId('groupId', 'GroupList');
      return GroupMembers(
        key: ValueKey('groupMembers/$groupId/${s.flag('editable')}'),
        groupId: groupId,
        editable: s.flag('editable'),
        ouId: _opt(s, 'ouId'),
        administrationMode: _mode(s),
        preferences: _prefs(s),
      );
    },
    code: (s) => s.story == 'base'
        ? _snippet('BaseGroupMembers', [
            'members: ${s.text('state') == 'empty' ? 'const []' : 'members'}',
            if (s.flag('editable')) 'candidates: {GroupMemberType.user: userCandidates}',
            if (s.flag('editable')) 'onAdd: (member) {}',
            if (s.flag('editable')) 'onRemove: (member) {}',
            _stateArgs(s, 'admin.groups.members.error'),
          ])
        : _snippet('GroupMembers', [
            'groupId: ${lit(_id(s, 'groupId', 'group').isEmpty ? 'group-id' : _id(s, 'groupId', 'group'))}',
            if (s.flag('editable')) 'editable: true',
            if (_opt(s, 'ouId') != null) 'ouId: ${lit(_opt(s, 'ouId')!)}',
            if (_mode(s) == AdministrationMode.flow) 'administrationMode: AdministrationMode.flow',
          ]),
  ),
  ComponentDef(
    id: 'groupDetails',
    name: 'GroupDetails',
    category: 'Admin',
    defaults: const {
      'groupId': '',
      'editable': false,
      'deletable': false,
      'administrationMode': 'native',
      'state': 'data',
    },
    controls: const [
      ControlDef.text('groupId'),
      ControlDef.toggle('editable'),
      ControlDef.toggle('deletable'),
      ControlDef.choice('administrationMode', _administrationModes),
    ],
    stories: const [
      StoryDef('connected', 'Connected'),
      StoryDef(
        'base',
        'Base (sample data)',
        controls: [ControlDef.choice('state', _detailStates), ControlDef.toggle('deletable')],
      ),
    ],
    build: (context, s) {
      if (s.story == 'base') {
        return BaseGroupDetails(
          group: s.text('state') == 'data' ? _sampleGroups.first : null,
          isLoading: s.text('state') == 'loading',
          error: _error(context, s, 'admin.groups.details.error'),
          onDelete: s.flag('deletable') ? () => s.emit('onDelete') : null,
          sections: [BaseGroupMembers(members: _sampleMembers, preferences: _prefs(s))],
          preferences: _prefs(s),
        );
      }
      final groupId = _id(s, 'groupId', 'group');
      if (groupId.isEmpty) return _needsId('groupId', 'GroupList');
      return GroupDetails(
        key: ValueKey('groupDetails/$groupId'),
        groupId: groupId,
        editable: s.flag('editable'),
        deletable: s.flag('deletable'),
        administrationMode: _mode(s),
        onDeleted: () => s.emit('onDeleted'),
        preferences: _prefs(s),
      );
    },
    code: (s) => s.story == 'base'
        ? _snippet('BaseGroupDetails', [
            'group: group',
            'sections: [GroupMembers(groupId: group.id, ouId: group.ouId)]',
            _stateArgs(s, 'admin.groups.details.error'),
            if (s.flag('deletable')) 'onDelete: () {}',
          ])
        : _snippet('GroupDetails', [
            'groupId: ${lit(_id(s, 'groupId', 'group').isEmpty ? 'group-id' : _id(s, 'groupId', 'group'))}',
            if (s.flag('editable')) 'editable: true',
            if (s.flag('deletable')) 'deletable: true',
            if (_mode(s) == AdministrationMode.flow) 'administrationMode: AdministrationMode.flow',
            'onDeleted: () {}',
          ]),
  ),
  _list<Role>(
    id: 'roleList',
    name: 'RoleList',
    kind: 'role',
    itemsArg: 'roles',
    errorKey: 'admin.roles.list.error',
    sample: _sampleRoles,
    itemId: (r) => r.id,
    connected: (s, limit, onSelect) =>
        RoleList(limit: limit, title: _opt(s, 'title'), onSelect: onSelect, preferences: _prefs(s)),
    base: (s, items, error, onSelect) => BaseRoleList(
      roles: items,
      isLoading: s.text('state') == 'loading',
      error: error,
      title: _opt(s, 'title'),
      onSelect: onSelect,
      totalResults: items.length,
      preferences: _prefs(s),
    ),
  ),
  _create(
    id: 'roleCreate',
    name: 'RoleCreate',
    errorKey: 'admin.roles.create.error',
    connected: (s) => RoleCreate(
      ouId: _opt(s, 'ouId'),
      title: _opt(s, 'title'),
      onCreated: _emitWith(s, 'onCreated', (r) => r.id),
      onCancel: () => s.emit('onCancel'),
      preferences: _prefs(s),
    ),
    base: (context, s, error) => BaseRoleCreate(
      isSubmitting: s.flag('submitting'),
      error: error,
      title: _opt(s, 'title'),
      onSubmit: _emitWith(s, 'onSubmit', (sub) => sub.name),
      onCancel: () => s.emit('onCancel'),
      preferences: _prefs(s),
    ),
  ),
  ComponentDef(
    id: 'rolePermissions',
    name: 'RolePermissions',
    category: 'Admin',
    defaults: const {'roleId': '', 'editable': true, 'state': 'data', 'resourceNames': true},
    controls: const [ControlDef.text('roleId'), ControlDef.toggle('editable')],
    stories: const [
      StoryDef('connected', 'Connected'),
      StoryDef(
        'base',
        'Base (sample data)',
        controls: [ControlDef.choice('state', _states), ControlDef.toggle('resourceNames'), ControlDef.toggle('editable')],
      ),
    ],
    build: (context, s) {
      final editable = s.flag('editable');
      if (s.story == 'base') {
        return BaseRolePermissions(
          permissions: s.text('state') == 'empty' ? const [] : _sampleRoles.first.permissions,
          resourceServerNames: s.flag('resourceNames') ? const {'rs-system': 'System API', 'rs-orders': 'Orders API'} : const {},
          availablePermissions: editable ? _samplePermissionOptions : null,
          onAdd: editable ? _emitWith(s, 'onAdd', (p) => '${p.resourceServerId}:${p.permission}') : null,
          onRemove: editable ? _emitWith(s, 'onRemove', (p) => '${p.resourceServerId}:${p.permission}') : null,
          isLoading: s.text('state') == 'loading',
          error: _error(context, s, 'admin.roles.permissions.error'),
          preferences: _prefs(s),
        );
      }
      final roleId = _id(s, 'roleId', 'role');
      if (roleId.isEmpty) return _needsId('roleId', 'RoleList');
      return RolePermissions(
        key: ValueKey('rolePermissions/$roleId/$editable'),
        roleId: roleId,
        editable: editable,
        preferences: _prefs(s),
      );
    },
    code: (s) => s.story == 'base'
        ? _snippet('BaseRolePermissions', [
            'permissions: ${s.text('state') == 'empty' ? 'const []' : 'role.permissions'}',
            if (s.flag('resourceNames')) "resourceServerNames: const {'rs-system': 'System API'}",
            if (s.flag('editable')) ...[
              "availablePermissions: const {'rs-orders': ['orders:read', 'orders:write', 'orders:delete']}",
              'onAdd: (permission) {}',
              'onRemove: (permission) {}',
            ],
            _stateArgs(s, 'admin.roles.permissions.error'),
          ])
        : _snippet('RolePermissions', [
            'roleId: ${lit(_id(s, 'roleId', 'role').isEmpty ? 'role-id' : _id(s, 'roleId', 'role'))}',
            if (s.flag('editable')) 'editable: true',
          ]),
  ),
  ComponentDef(
    id: 'roleAssignments',
    name: 'RoleAssignments',
    category: 'Admin',
    defaults: const {'roleId': '', 'editable': true, 'ouId': '', 'administrationMode': 'native', 'state': 'data'},
    controls: const [
      ControlDef.text('roleId'),
      ControlDef.toggle('editable'),
      ControlDef.text('ouId'),
      ControlDef.choice('administrationMode', _administrationModes),
    ],
    stories: const [
      StoryDef('connected', 'Connected'),
      StoryDef('base', 'Base (sample data)', controls: [ControlDef.choice('state', _states), ControlDef.toggle('editable')]),
    ],
    build: (context, s) {
      if (s.story == 'base') {
        final editable = s.flag('editable');
        return BaseRoleAssignments(
          assignments: s.text('state') == 'empty' ? const [] : _sampleAssignments,
          candidates: editable ? _sampleAssigneeCandidates : null,
          onAssign: editable ? _emitWith(s, 'onAssign', (a) => '${a.type.value}:${a.id}') : null,
          onUnassign: editable ? _emitWith(s, 'onUnassign', (a) => '${a.type.value}:${a.id}') : null,
          isLoading: s.text('state') == 'loading',
          error: _error(context, s, 'admin.roles.assignments.error'),
          preferences: _prefs(s),
        );
      }
      final roleId = _id(s, 'roleId', 'role');
      if (roleId.isEmpty) return _needsId('roleId', 'RoleList');
      return RoleAssignments(
        key: ValueKey('roleAssignments/$roleId/${s.flag('editable')}'),
        roleId: roleId,
        editable: s.flag('editable'),
        ouId: _opt(s, 'ouId'),
        administrationMode: _mode(s),
        preferences: _prefs(s),
      );
    },
    code: (s) => s.story == 'base'
        ? _snippet('BaseRoleAssignments', [
            'assignments: ${s.text('state') == 'empty' ? 'const []' : 'assignments'}',
            if (s.flag('editable')) 'candidates: {RoleAssigneeType.user: userCandidates}',
            if (s.flag('editable')) 'onAssign: (assignment) {}',
            if (s.flag('editable')) 'onUnassign: (assignment) {}',
            _stateArgs(s, 'admin.roles.assignments.error'),
          ])
        : _snippet('RoleAssignments', [
            'roleId: ${lit(_id(s, 'roleId', 'role').isEmpty ? 'role-id' : _id(s, 'roleId', 'role'))}',
            if (s.flag('editable')) 'editable: true',
            if (_opt(s, 'ouId') != null) 'ouId: ${lit(_opt(s, 'ouId')!)}',
            if (_mode(s) == AdministrationMode.flow) 'administrationMode: AdministrationMode.flow',
          ]),
  ),
  ComponentDef(
    id: 'roleDetails',
    name: 'RoleDetails',
    category: 'Admin',
    defaults: const {
      'roleId': '',
      'editable': false,
      'deletable': false,
      'administrationMode': 'native',
      'state': 'data',
    },
    controls: const [
      ControlDef.text('roleId'),
      ControlDef.toggle('editable'),
      ControlDef.toggle('deletable'),
      ControlDef.choice('administrationMode', _administrationModes),
    ],
    stories: const [
      StoryDef('connected', 'Connected'),
      StoryDef(
        'base',
        'Base (sample data)',
        controls: [ControlDef.choice('state', _detailStates), ControlDef.toggle('deletable')],
      ),
    ],
    build: (context, s) {
      if (s.story == 'base') {
        return BaseRoleDetails(
          role: s.text('state') == 'data' ? _sampleRoles.first : null,
          isLoading: s.text('state') == 'loading',
          error: _error(context, s, 'admin.roles.details.error'),
          onDelete: s.flag('deletable') ? () => s.emit('onDelete') : null,
          sections: [
            BaseRolePermissions(permissions: _sampleRoles.first.permissions, preferences: _prefs(s)),
            BaseRoleAssignments(assignments: _sampleAssignments, preferences: _prefs(s)),
          ],
          preferences: _prefs(s),
        );
      }
      final roleId = _id(s, 'roleId', 'role');
      if (roleId.isEmpty) return _needsId('roleId', 'RoleList');
      return RoleDetails(
        key: ValueKey('roleDetails/$roleId'),
        roleId: roleId,
        editable: s.flag('editable'),
        deletable: s.flag('deletable'),
        administrationMode: _mode(s),
        onDeleted: () => s.emit('onDeleted'),
        preferences: _prefs(s),
      );
    },
    code: (s) => s.story == 'base'
        ? _snippet('BaseRoleDetails', [
            'role: role',
            'sections: [RolePermissions(roleId: role.id), RoleAssignments(roleId: role.id, ouId: role.ouId)]',
            _stateArgs(s, 'admin.roles.details.error'),
            if (s.flag('deletable')) 'onDelete: () {}',
          ])
        : _snippet('RoleDetails', [
            'roleId: ${lit(_id(s, 'roleId', 'role').isEmpty ? 'role-id' : _id(s, 'roleId', 'role'))}',
            if (s.flag('editable')) 'editable: true',
            if (s.flag('deletable')) 'deletable: true',
            if (_mode(s) == AdministrationMode.flow) 'administrationMode: AdministrationMode.flow',
            'onDeleted: () {}',
          ]),
  ),
  _list<Agent>(
    id: 'agentList',
    name: 'AgentList',
    kind: 'agent',
    itemsArg: 'agents',
    errorKey: 'admin.agents.list.error',
    sample: _sampleAgents,
    itemId: (a) => a.id,
    connected: (s, limit, onSelect) =>
        AgentList(limit: limit, title: _opt(s, 'title'), onSelect: onSelect, preferences: _prefs(s)),
    base: (s, items, error, onSelect) => BaseAgentList(
      agents: items,
      isLoading: s.text('state') == 'loading',
      error: error,
      title: _opt(s, 'title'),
      onSelect: onSelect,
      totalResults: items.length,
      preferences: _prefs(s),
    ),
  ),
  _create(
    id: 'agentCreate',
    name: 'AgentCreate',
    errorKey: 'admin.agents.create.error',
    baseArgs: const ['agentTypes: agentTypes'],
    extraConnected: const [ControlDef.text('owner')],
    connected: (s) => AgentCreate(
      ouId: _opt(s, 'ouId'),
      owner: _opt(s, 'owner'),
      title: _opt(s, 'title'),
      onCreated: _emitWith(s, 'onCreated', (a) => a.id),
      onCancel: () => s.emit('onCancel'),
      preferences: _prefs(s),
    ),
    base: (context, s, error) => BaseAgentCreate(
      agentTypes: _sampleAgentTypes,
      isSubmitting: s.flag('submitting'),
      error: error,
      title: _opt(s, 'title'),
      onSubmit: _emitWith(s, 'onSubmit', (sub) => '${sub.name}, ${sub.type}'),
      onCancel: () => s.emit('onCancel'),
      preferences: _prefs(s),
    ),
  ),
  ComponentDef(
    id: 'agentDetails',
    name: 'AgentDetails',
    category: 'Admin',
    defaults: const {
      'agentId': '',
      'deletable': false,
      'lifecycleActions': true,
      'status': AccessStatusValue.active,
      'state': 'data',
    },
    controls: const [ControlDef.text('agentId'), ControlDef.toggle('deletable'), ControlDef.toggle('lifecycleActions')],
    stories: const [
      StoryDef('connected', 'Connected'),
      StoryDef(
        'base',
        'Base (sample data)',
        controls: [
          ControlDef.choice('state', _detailStates),
          ControlDef.choice('status', _accessStatuses),
          ControlDef.toggle('deletable'),
          ControlDef.toggle('lifecycleActions'),
        ],
      ),
    ],
    build: (context, s) {
      if (s.story == 'base') {
        final sample = _sampleAgents.first;
        final status = s.text('status');
        return BaseAgentDetails(
          agent: s.text('state') == 'data'
              ? Agent(
                  id: sample.id,
                  name: sample.name,
                  ouId: sample.ouId,
                  ouHandle: sample.ouHandle,
                  type: sample.type,
                  description: sample.description,
                  clientId: sample.clientId,
                  owner: sample.owner,
                  status: AccessStatus(value: status),
                )
              : null,
          lifecycleActions: _sampleLifecycleActions(AccountLifecycleSubjectKind.agent, status),
          onLifecycleAction: s.flag('lifecycleActions') ? _emitLifecycle(s) : null,
          groups: _sampleMemberships.take(1).toList(),
          roles: const ['Administrator'],
          isLoading: s.text('state') == 'loading',
          error: _error(context, s, 'admin.agents.details.error'),
          onDelete: s.flag('deletable') ? () => s.emit('onDelete') : null,
          preferences: _prefs(s),
        );
      }
      final agentId = _id(s, 'agentId', 'agent');
      if (agentId.isEmpty) return _needsId('agentId', 'AgentList');
      return AgentDetails(
        key: ValueKey('agentDetails/$agentId'),
        agentId: agentId,
        deletable: s.flag('deletable'),
        lifecycleActions: s.flag('lifecycleActions'),
        onDeleted: () => s.emit('onDeleted'),
        preferences: _prefs(s),
      );
    },
    code: (s) => s.story == 'base'
        ? _snippet('BaseAgentDetails', [
            'agent: agent',
            'groups: groups',
            'roles: roleNames',
            _stateArgs(s, 'admin.agents.details.error'),
            if (s.flag('deletable')) 'onDelete: () {}',
            if (s.flag('lifecycleActions')) 'lifecycleActions: lifecycleActions',
            if (s.flag('lifecycleActions')) 'onLifecycleAction: (action, operatorNote) {}',
          ])
        : _snippet('AgentDetails', [
            'agentId: ${lit(_id(s, 'agentId', 'agent').isEmpty ? 'agent-id' : _id(s, 'agentId', 'agent'))}',
            if (s.flag('deletable')) 'deletable: true',
            if (s.flag('lifecycleActions')) 'lifecycleActions: true',
            'onDeleted: () {}',
          ]),
  ),
  _list<BasicApplication>(
    id: 'applicationList',
    name: 'ApplicationList',
    kind: 'application',
    itemsArg: 'applications',
    errorKey: 'admin.applications.list.error',
    sample: _sampleApplications,
    itemId: (a) => a.id,
    connected: (s, limit, onSelect) =>
        ApplicationList(limit: limit, title: _opt(s, 'title'), onSelect: onSelect, preferences: _prefs(s)),
    base: (s, items, error, onSelect) => BaseApplicationList(
      applications: items,
      isLoading: s.text('state') == 'loading',
      error: error,
      title: _opt(s, 'title'),
      onSelect: onSelect,
      totalResults: items.length,
      preferences: _prefs(s),
    ),
  ),
  _create(
    id: 'applicationCreate',
    name: 'ApplicationCreate',
    errorKey: 'admin.applications.create.error',
    connected: (s) => ApplicationCreate(
      ouId: _opt(s, 'ouId'),
      title: _opt(s, 'title'),
      // The secret is shown once in the component; never log it.
      onCreated: _emitWith(s, 'onCreated', (r) => '${r.application.id}, secret: ${r.clientSecret != null}'),
      onDone: () => s.emit('onDone'),
      onCancel: () => s.emit('onCancel'),
      preferences: _prefs(s),
    ),
    base: (context, s, error) => BaseApplicationCreate(
      isSubmitting: s.flag('submitting'),
      error: error,
      title: _opt(s, 'title'),
      onSubmit: _emitWith(s, 'onSubmit', (sub) => '${sub.name}, ${sub.type}, ${sub.grantTypes.join('/')}'),
      onCancel: () => s.emit('onCancel'),
      preferences: _prefs(s),
    ),
  ),
  ComponentDef(
    id: 'applicationDetails',
    name: 'ApplicationDetails',
    category: 'Admin',
    defaults: const {
      'applicationId': '',
      'deletable': false,
      'editable': true,
      'secretRegenerable': false,
      'lifecycleActions': true,
      'administrationMode': 'native',
      'state': 'data',
    },
    controls: const [
      ControlDef.text('applicationId'),
      ControlDef.toggle('deletable'),
      ControlDef.toggle('editable'),
      ControlDef.toggle('secretRegenerable'),
      ControlDef.toggle('lifecycleActions'),
      ControlDef.choice('administrationMode', _administrationModes),
    ],
    stories: const [
      StoryDef('connected', 'Connected'),
      StoryDef(
        'base',
        'Base (sample data)',
        controls: [
          ControlDef.choice('state', _detailStates),
          ControlDef.toggle('deletable'),
          ControlDef.toggle('editable'),
          ControlDef.toggle('secretRegenerable'),
          ControlDef.toggle('lifecycleActions'),
        ],
      ),
    ],
    build: (context, s) {
      if (s.story == 'base') {
        return BaseApplicationDetails(
          application: s.text('state') == 'data' ? _sampleApplication : null,
          isLoading: s.text('state') == 'loading',
          error: _error(context, s, 'admin.applications.details.error'),
          onDelete: s.flag('deletable') ? () => s.emit('onDelete') : null,
          onUpdate: s.flag('editable') ? _emitWith(s, 'onUpdate', (e) => e.name) : null,
          onRegenerateSecret: s.flag('secretRegenerable') ? () => s.emit('onRegenerateSecret') : null,
          lifecycleActions: _sampleLifecycleActions(
            AccountLifecycleSubjectKind.application,
            _sampleApplication.status?.value ?? AccessStatusValue.active,
          ),
          onLifecycleAction: s.flag('lifecycleActions') ? _emitLifecycle(s) : null,
          preferences: _prefs(s),
        );
      }
      final applicationId = _id(s, 'applicationId', 'application');
      if (applicationId.isEmpty) return _needsId('applicationId', 'ApplicationList');
      return ApplicationDetails(
        key: ValueKey('applicationDetails/$applicationId'),
        applicationId: applicationId,
        deletable: s.flag('deletable'),
        editable: s.flag('editable'),
        secretRegenerable: s.flag('secretRegenerable'),
        lifecycleActions: s.flag('lifecycleActions'),
        administrationMode: _mode(s),
        onDeleted: () => s.emit('onDeleted'),
        preferences: _prefs(s),
      );
    },
    code: (s) => s.story == 'base'
        ? _snippet('BaseApplicationDetails', [
            'application: application',
            _stateArgs(s, 'admin.applications.details.error'),
            if (s.flag('deletable')) 'onDelete: () {}',
            if (s.flag('editable')) 'onUpdate: (edit) {}',
            if (s.flag('secretRegenerable')) 'onRegenerateSecret: () {}',
            if (s.flag('lifecycleActions')) 'lifecycleActions: lifecycleActions',
            if (s.flag('lifecycleActions')) 'onLifecycleAction: (action, operatorNote) {}',
          ])
        : _snippet('ApplicationDetails', [
            'applicationId: ${lit(_id(s, 'applicationId', 'application').isEmpty ? 'application-id' : _id(s, 'applicationId', 'application'))}',
            if (s.flag('deletable')) 'deletable: true',
            if (s.flag('editable')) 'editable: true',
            if (s.flag('secretRegenerable')) 'secretRegenerable: true',
            if (s.flag('lifecycleActions')) 'lifecycleActions: true',
            if (_mode(s) == AdministrationMode.flow) 'administrationMode: AdministrationMode.flow',
            'onDeleted: () {}',
          ]),
  ),

  // ── Projects, organization units and sharing ──────────────────────────
  _list<Project>(
    id: 'projectList',
    name: 'ProjectList',
    kind: 'project',
    itemsArg: 'projects',
    errorKey: 'admin.projects.list.error',
    sample: _sampleProjects,
    itemId: (p) => p.id,
    connected: (s, limit, onSelect) =>
        ProjectList(limit: limit, title: _opt(s, 'title'), onSelect: onSelect, preferences: _prefs(s)),
    base: (s, items, error, onSelect) => BaseProjectList(
      projects: items,
      isLoading: s.text('state') == 'loading',
      error: error,
      title: _opt(s, 'title'),
      onSelect: onSelect,
      totalResults: items.length,
      preferences: _prefs(s),
    ),
  ),
  ComponentDef(
    id: 'projectCreate',
    name: 'ProjectCreate',
    category: 'Admin',
    defaults: _createDefaults,
    controls: const [ControlDef.text('title')],
    stories: const [
      StoryDef('connected', 'Connected'),
      StoryDef('base', 'Base (no request)', controls: _baseCreateControls),
    ],
    build: (context, s) => s.story == 'base'
        ? BaseProjectCreate(
            isSubmitting: s.flag('submitting'),
            error: s.flag('showError') ? ThunderIDProvider.of(context).i18n.resolve('admin.projects.create.error') : null,
            title: _opt(s, 'title'),
            onSubmit: _emitWith(s, 'onSubmit', (r) => r.handle),
            onCancel: () => s.emit('onCancel'),
            preferences: _prefs(s),
          )
        : ProjectCreate(
            title: _opt(s, 'title'),
            onCreated: _emitWith(s, 'onCreated', (p) => p.id),
            onCancel: () => s.emit('onCancel'),
            preferences: _prefs(s),
          ),
    code: (s) => _snippet(s.story == 'base' ? 'BaseProjectCreate' : 'ProjectCreate', [
      if (s.story == 'base' && s.flag('submitting')) 'isSubmitting: true',
      if (s.story == 'base' && s.flag('showError')) "error: i18n.resolve('admin.projects.create.error')",
      _litArg(s, 'title'),
      s.story == 'base' ? 'onSubmit: (request) {}' : 'onCreated: (project) {}',
      'onCancel: () {}',
    ]),
  ),
  ComponentDef(
    id: 'projectDetails',
    name: 'ProjectDetails',
    category: 'Admin',
    defaults: const {'projectId': '', 'editable': true, 'deletable': false, 'state': 'data'},
    controls: const [ControlDef.text('projectId'), ControlDef.toggle('editable'), ControlDef.toggle('deletable')],
    stories: const [
      StoryDef('connected', 'Connected'),
      StoryDef(
        'base',
        'Base (sample data)',
        controls: [ControlDef.choice('state', _detailStates), ControlDef.toggle('editable'), ControlDef.toggle('deletable')],
      ),
    ],
    build: (context, s) {
      if (s.story == 'base') {
        return BaseProjectDetails(
          project: s.text('state') == 'data' ? _sampleProjects.first : null,
          isLoading: s.text('state') == 'loading',
          error: _error(context, s, 'admin.projects.details.error'),
          onUpdate: s.flag('editable') ? _emitWith(s, 'onUpdate', (r) => r.displayName) : null,
          onDelete: s.flag('deletable') ? () => s.emit('onDelete') : null,
          preferences: _prefs(s),
        );
      }
      final projectId = _id(s, 'projectId', 'project');
      if (projectId.isEmpty) return _needsId('projectId', 'ProjectList');
      return ProjectDetails(
        key: ValueKey('projectDetails/$projectId'),
        projectId: projectId,
        editable: s.flag('editable'),
        deletable: s.flag('deletable'),
        onDeleted: () => s.emit('onDeleted'),
        preferences: _prefs(s),
      );
    },
    code: (s) => s.story == 'base'
        ? _snippet('BaseProjectDetails', [
            'project: project',
            _stateArgs(s, 'admin.projects.details.error'),
            if (s.flag('editable')) 'onUpdate: (request) {}',
            if (s.flag('deletable')) 'onDelete: () {}',
          ])
        : _snippet('ProjectDetails', [
            'projectId: ${lit(_id(s, 'projectId', 'project').isEmpty ? 'project-id' : _id(s, 'projectId', 'project'))}',
            if (s.flag('editable')) 'editable: true',
            if (s.flag('deletable')) 'deletable: true',
            'onDeleted: () {}',
          ]),
  ),
  ComponentDef(
    id: 'projectSwitcher',
    name: 'ProjectSwitcher',
    category: 'Admin',
    defaults: const {'limit': '10', 'state': 'data'},
    controls: const [ControlDef.choice('limit', ['5', '10', '20'])],
    stories: const [
      StoryDef('connected', 'Connected'),
      StoryDef('base', 'Base (sample data)', controls: [ControlDef.choice('state', _states)]),
    ],
    build: (context, s) {
      if (s.story == 'base') {
        final projects = s.text('state') == 'empty' ? const <Project>[] : _sampleProjects;
        return BaseProjectSwitcher(
          projects: projects,
          currentId: projects.isEmpty ? null : projects.first.id,
          isLoading: s.text('state') == 'loading',
          error: _error(context, s, 'admin.projects.list.error'),
          onSelect: _emitWith(s, 'onSelect', (p) => p.id),
          onClear: () => s.emit('onClear'),
          preferences: _prefs(s),
        );
      }
      final limit = int.tryParse(s.text('limit')) ?? 10;
      return ProjectSwitcher(
        key: ValueKey('projectSwitcher/$limit'),
        limit: limit,
        onSelect: _emitWith(s, 'onSelect', (p) => p.id),
        preferences: _prefs(s),
      );
    },
    code: (s) => s.story == 'base'
        ? _snippet('BaseProjectSwitcher', [
            'projects: projects',
            'currentId: currentProjectId',
            _stateArgs(s, 'admin.projects.list.error'),
            'onSelect: (project) {}',
            'onClear: () {}',
          ])
        : _snippet('ProjectSwitcher', [
            if (s.text('limit') != '20') 'limit: ${s.text('limit')}',
            'onSelect: (project) {}',
          ]),
  ),
  _list<BasicOrganizationUnit>(
    id: 'organizationUnitList',
    name: 'OrganizationUnitList',
    kind: 'organizationUnit',
    itemsArg: 'units',
    errorKey: 'admin.organization_units.list.error',
    sample: _sampleUnits,
    itemId: (u) => u.id,
    extraConnected: const [ControlDef.text('parentId')],
    extraArgs: [(s) => _litArg(s, 'parentId')],
    connected: (s, limit, onSelect) => OrganizationUnitList(
      parentId: _opt(s, 'parentId'),
      limit: limit,
      title: _opt(s, 'title'),
      onSelect: onSelect,
      preferences: _prefs(s),
    ),
    base: (s, items, error, onSelect) => BaseOrganizationUnitList(
      units: items,
      isLoading: s.text('state') == 'loading',
      error: error,
      title: _opt(s, 'title'),
      onSelect: onSelect,
      totalResults: items.length,
      preferences: _prefs(s),
    ),
  ),
  ComponentDef(
    id: 'organizationUnitCreate',
    name: 'OrganizationUnitCreate',
    category: 'Admin',
    defaults: const {..._createDefaults, 'parentId': ''},
    controls: const [ControlDef.text('parentId'), ControlDef.text('title')],
    stories: const [
      StoryDef('connected', 'Connected'),
      StoryDef('base', 'Base (no request)', controls: _baseCreateControls),
    ],
    build: (context, s) => s.story == 'base'
        ? BaseOrganizationUnitCreate(
            parents: [for (final unit in _sampleUnits) AdminSelectOption(value: unit.id, label: unit.name)],
            isSubmitting: s.flag('submitting'),
            error: s.flag('showError')
                ? ThunderIDProvider.of(context).i18n.resolve('admin.organization_units.create.error')
                : null,
            title: _opt(s, 'title'),
            onSubmit: _emitWith(s, 'onSubmit', (r) => '${r.handle}, parent ${r.parent ?? '-'}'),
            onCancel: () => s.emit('onCancel'),
            preferences: _prefs(s),
          )
        : OrganizationUnitCreate(
            key: ValueKey('organizationUnitCreate/${s.text('parentId')}'),
            parentId: _opt(s, 'parentId'),
            title: _opt(s, 'title'),
            onCreated: _emitWith(s, 'onCreated', (u) => u.id),
            onCancel: () => s.emit('onCancel'),
            preferences: _prefs(s),
          ),
    code: (s) => s.story == 'base'
        ? _snippet('BaseOrganizationUnitCreate', [
            'parents: parentOptions',
            if (s.flag('submitting')) 'isSubmitting: true',
            if (s.flag('showError')) "error: i18n.resolve('admin.organization_units.create.error')",
            _litArg(s, 'title'),
            'onSubmit: (request) {}',
            'onCancel: () {}',
          ])
        : _snippet('OrganizationUnitCreate', [
            _litArg(s, 'parentId'),
            _litArg(s, 'title'),
            'onCreated: (unit) {}',
            'onCancel: () {}',
          ]),
  ),
  ComponentDef(
    id: 'organizationUnitDetails',
    name: 'OrganizationUnitDetails',
    category: 'Admin',
    defaults: const {'organizationUnitId': '', 'editable': false, 'deletable': false, 'state': 'data'},
    controls: const [
      ControlDef.text('organizationUnitId'),
      ControlDef.toggle('editable'),
      ControlDef.toggle('deletable'),
    ],
    stories: const [
      StoryDef('connected', 'Connected'),
      StoryDef(
        'base',
        'Base (sample data)',
        controls: [ControlDef.choice('state', _detailStates), ControlDef.toggle('editable'), ControlDef.toggle('deletable')],
      ),
    ],
    build: (context, s) {
      if (s.story == 'base') {
        return BaseOrganizationUnitDetails(
          unit: s.text('state') == 'data' ? _sampleUnit : null,
          childUnits: const [BasicOrganizationUnit(id: 'ou-platform', handle: 'platform', name: 'Platform')],
          users: const [OrganizationUnitUser(id: 'u-ada', display: 'Ada Lovelace')],
          groups: const [OrganizationUnitGroup(id: 'g-eng', name: 'Engineering')],
          roles: const [OrganizationUnitRole(id: 'r-admin', name: 'Administrator')],
          isLoading: s.text('state') == 'loading',
          error: _error(context, s, 'admin.organization_units.details.error'),
          onSelectChild: _emitWith(s, 'onSelectChild', (u) => u.id),
          onUpdate: s.flag('editable') ? _emitWith(s, 'onUpdate', (e) => e.handle) : null,
          onDelete: s.flag('deletable') ? () => s.emit('onDelete') : null,
          preferences: _prefs(s),
        );
      }
      final unitId = _id(s, 'organizationUnitId', 'organizationUnit');
      if (unitId.isEmpty) return _needsId('organizationUnitId', 'OrganizationUnitList');
      return OrganizationUnitDetails(
        key: ValueKey('organizationUnitDetails/$unitId'),
        organizationUnitId: unitId,
        editable: s.flag('editable'),
        deletable: s.flag('deletable'),
        onSelectChild: _select<BasicOrganizationUnit>(s, 'organizationUnit', (u) => u.id),
        onDeleted: () => s.emit('onDeleted'),
        preferences: _prefs(s),
      );
    },
    code: (s) => s.story == 'base'
        ? _snippet('BaseOrganizationUnitDetails', [
            'unit: unit',
            'childUnits: children',
            'users: users',
            'groups: groups',
            'roles: roles',
            _stateArgs(s, 'admin.organization_units.details.error'),
            if (s.flag('editable')) 'onUpdate: (edit) {}',
            if (s.flag('deletable')) 'onDelete: () {}',
          ])
        : _snippet('OrganizationUnitDetails', [
            'organizationUnitId: ${lit(_id(s, 'organizationUnitId', 'organizationUnit').isEmpty ? 'ou-id' : _id(s, 'organizationUnitId', 'organizationUnit'))}',
            if (s.flag('editable')) 'editable: true',
            if (s.flag('deletable')) 'deletable: true',
            'onDeleted: () {}',
          ]),
  ),
  ComponentDef(
    id: 'sharingPolicies',
    name: 'SharingPolicies',
    category: 'Admin',
    defaults: const {'resourceType': 'application', 'resourceId': '', 'ouId': '', 'editable': false, 'state': 'data'},
    controls: const [
      ControlDef.choice('resourceType', _sharingTypes),
      ControlDef.text('resourceId'),
      ControlDef.text('ouId'),
      ControlDef.toggle('editable'),
    ],
    stories: const [
      StoryDef('connected', 'Connected'),
      StoryDef('base', 'Base (sample data)', controls: [ControlDef.choice('state', _states), ControlDef.toggle('editable')]),
    ],
    build: (context, s) {
      if (s.story == 'base') {
        final editable = s.flag('editable');
        return BaseSharingPolicies(
          policies: s.text('state') == 'empty' ? const [] : _samplePolicies,
          isLoading: s.text('state') == 'loading',
          error: _error(context, s, 'admin.sharing.error'),
          onCreate: editable ? _emitWith(s, 'onCreate', (r) => '${r.childUnits?['mode']}') : null,
          onUpdate: editable ? (policy, request) => s.emit('onUpdate(${policy.id}, v${request.version})') : null,
          onDelete: editable ? _emitWith(s, 'onDelete', (p) => p.id) : null,
          preferences: _prefs(s),
        );
      }
      final type = SharingResourceType.values.firstWhere(
        (t) => t.value == s.text('resourceType'),
        orElse: () => SharingResourceType.application,
      );
      final resourceId = _opt(s, 'resourceId') ?? _picked[type.value] ?? '';
      if (resourceId.isEmpty) return _needsId('resourceId', '${type.name[0].toUpperCase()}${type.name.substring(1)}List');
      return SharingPolicies(
        key: ValueKey('sharingPolicies/${type.value}/$resourceId/${s.text('ouId')}'),
        resourceType: type,
        resourceId: resourceId,
        ouId: _opt(s, 'ouId'),
        editable: s.flag('editable'),
        preferences: _prefs(s),
      );
    },
    code: (s) => s.story == 'base'
        ? _snippet('BaseSharingPolicies', [
            'policies: ${s.text('state') == 'empty' ? 'const []' : 'policies'}',
            _stateArgs(s, 'admin.sharing.error'),
            if (s.flag('editable')) 'onCreate: (request) {}',
            if (s.flag('editable')) 'onUpdate: (policy, request) {}',
            if (s.flag('editable')) 'onDelete: (policy) {}',
          ])
        : _snippet('SharingPolicies', [
            'resourceType: SharingResourceType.${s.text('resourceType')}',
            'resourceId: ${lit(_opt(s, 'resourceId') ?? 'resource-id')}',
            _litArg(s, 'ouId'),
            if (s.flag('editable')) 'editable: true',
          ]),
  ),
];
