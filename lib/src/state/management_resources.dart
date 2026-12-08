// Copyright 2026 The ThunderID Authors
// SPDX-License-Identifier: Apache-2.0

import '../api/management/account_lifecycle.dart';
import '../api/management/administration_flows.dart';
import '../api/management/connections.dart';
import '../api/management/flows.dart';
import '../api/management/management_transport.dart';
import '../api/management/thunderid_management_client.dart';
import '../api/management/user_attribute_verification.dart';
import '../api/management/user_credential_reset.dart';
import '../models/management/administration.dart';
import '../models/management/agent.dart';
import '../models/management/application.dart';
import '../models/management/connection.dart';
import '../models/management/entity_type.dart';
import '../models/management/flow_definition.dart';
import '../models/management/flow_variable.dart';
import '../models/management/group.dart';
import '../models/management/managed_user.dart';
import '../models/management/management_page.dart';
import '../models/management/role.dart';
import '../models/management/sharing_policy.dart';
import 'resource_notifiers.dart';

/// Query key prefixes, shared with the React SDK so invalidation behaves the same way.
abstract final class ManagementQueryKeys {
  static const String user = 'user';
  static const String users = 'users';
  static const String userTypes = 'user-types';
  static const String group = 'group';
  static const String groups = 'groups';
  static const String groupMembers = 'group-members';
  static const String memberships = 'group-memberships';
  static const String role = 'role';
  static const String roles = 'roles';
  static const String roleAssignments = 'role-assignments';
  static const String agent = 'agent';
  static const String agents = 'agents';
  static const String agentTypes = 'agent-types';

  /// One of the signed-in user's own agents.
  static const String meAgent = 'me-agent';

  /// The signed-in user's own agents.
  static const String meAgents = 'me-agents';
  static const String application = 'application';
  static const String applications = 'applications';
  static const String administrationFlows = 'administration-flows';
  static const String flows = 'flows';
  static const String flowVariableDefinitions = 'flow-variable-definitions';
  static const String flowVariableValues = 'flow-variable-values';
  static const String project = 'project';
  static const String projects = 'projects';
  static const String organizationUnit = 'organization-unit';
  static const String organizationUnits = 'organization-units';
  static const String organizationUnitMembers = 'organization-unit-members';
  static const String sharingPolicies = 'sharing-policies';
  static const String overlayRules = 'overlay-rules';
}

/// Variables of [ManagementResources.updateUserMutation].
typedef UpdateUserVariables = ({String userId, UpdateManagedUserRequest data});

/// Variables of [ManagementResources.sendUserAttributeVerificationMutation]: the user, the
/// attribute to verify and the flow handle, which is read from the server configuration when null.
typedef SendUserAttributeVerificationVariables = ({String userId, String attribute, String? handle});

/// Variables of [ManagementResources.sendUserCredentialResetMutation]: the user, the credential to
/// reset and the flow handle, which is read from the server configuration when null.
typedef SendUserCredentialResetVariables = ({String userId, String credential, String? handle});

/// Variables of [ManagementResources.updateGroupMutation].
typedef UpdateGroupVariables = ({String groupId, UpdateGroupRequest data});

/// Variables of the group member mutations.
typedef GroupMembersVariables = ({String groupId, List<GroupMember> members});

/// Variables of [ManagementResources.updateRoleMutation].
typedef UpdateRoleVariables = ({String roleId, UpdateRoleRequest data});

/// Variables of the role assignment mutations.
typedef RoleAssignmentsVariables = ({String roleId, List<RoleAssignment> assignments});

/// Variables of [ManagementResources.updateAgentMutation].
typedef UpdateAgentVariables = ({String agentId, UpdateAgentRequest data});

/// Variables of [ManagementResources.updateApplicationMutation].
typedef UpdateApplicationVariables = ({String applicationId, UpdateApplicationRequest data});

/// Variables of [ManagementResources.updateFlowVariablesMutation]: the flow, the organization unit,
/// and every value it sets.
typedef UpdateFlowVariablesVariables = ({String flowId, String ouId, FlowVariableValues values});

/// Variables of [ManagementResources.accountLifecycleMutation]: the identity, the action, and the
/// operator's optional note.
typedef AccountLifecycleVariables = ({String subject, AccountLifecycleAction action, String? operatorNote});

/// The state layer over [ThunderIDManagementClient]: each method returns a [ResourceQuery] or
/// [ResourceMutation] for one management operation, the Flutter counterpart of the React SDK's
/// hooks (`useGetUsers` is [usersQuery], `useCreateUser` is [createUserMutation], and so on).
///
/// Queries and mutations created from the same instance share one [invalidator], so a write
/// reloads every live read it affects. Callers own what they create and must dispose it.
/// Obtain the provider's instance from `ThunderIDProvider.of(context).managementResources`.
class ManagementResources {
  final ThunderIDManagementClient client;
  final ResourceInvalidator invalidator;

  ManagementResources(this.client, {ResourceInvalidator? invalidator})
      : invalidator = invalidator ?? ResourceInvalidator();

  ResourceQuery<T> _query<T>(ResourceQueryKey key, Future<T> Function() fetch, bool enabled) =>
      ResourceQuery<T>(fetch, key: key, invalidator: invalidator, enabled: enabled);

  ResourceMutation<V, R> _mutation<V, R>(
    Future<R> Function(V variables) mutate,
    List<ResourceQueryKey> Function(V variables) invalidates,
    void Function(R data, V variables)? onSuccess,
    void Function(Object error, V variables)? onError,
  ) =>
      ResourceMutation<V, R>(
        mutate,
        invalidates: invalidates,
        invalidator: invalidator,
        onSuccess: onSuccess,
        onError: onError,
      );

  // ── Users ───────────────────────────────────────────────────────────────

  ResourceQuery<ManagementPage<ManagedUser>> usersQuery({
    String? filter,
    int? limit,
    int? offset,
    bool enabled = true,
    ManagementFetcher? fetcher,
  }) =>
      _query(
        [ManagementQueryKeys.users, {'filter': filter, 'limit': limit, 'offset': offset}],
        () => client.getUsers(filter: filter, limit: limit, offset: offset, fetcher: fetcher),
        enabled,
      );

  ResourceQuery<ManagedUser> userQuery(String? userId, {bool enabled = true, ManagementFetcher? fetcher}) =>
      _query(
        [ManagementQueryKeys.user, userId],
        () => client.getUser(userId!, fetcher: fetcher),
        enabled && userId != null,
      );

  ResourceQuery<ManagementPage<MembershipGroup>> userGroupsQuery(
    String? userId, {
    int? limit,
    int? offset,
    bool enabled = true,
    ManagementFetcher? fetcher,
  }) =>
      _query(
        [ManagementQueryKeys.memberships, 'user', userId, {'limit': limit, 'offset': offset}],
        () => client.getUserGroups(userId!, limit: limit, offset: offset, fetcher: fetcher),
        enabled && userId != null,
      );

  ResourceQuery<ManagementPage<ManagedUserType>> userTypesQuery({
    int? limit,
    int? offset,
    bool enabled = true,
    ManagementFetcher? fetcher,
  }) =>
      _query(
        [ManagementQueryKeys.userTypes, {'limit': limit, 'offset': offset}],
        () => client.getUserTypes(limit: limit, offset: offset, fetcher: fetcher),
        enabled,
      );

  /// The user type named [handle], with its schema, or `null` when no user type has that handle.
  /// It pages through the user types to find the handle, then reads that type.
  ResourceQuery<ManagedUserTypeDetails?> userTypeByHandleQuery(
    String? handle, {
    bool enabled = true,
    ManagementFetcher? fetcher,
  }) =>
      _query(
        [ManagementQueryKeys.userTypes, 'handle', handle],
        () async {
          var offset = 0;
          while (true) {
            final page = await client.getUserTypes(limit: 100, offset: offset, fetcher: fetcher);
            for (final type in page.items) {
              if (type.handle == handle) return client.getUserType(type.id, fetcher: fetcher);
            }
            offset += page.items.length;
            if (page.items.isEmpty || offset >= page.totalResults) return null;
          }
        },
        enabled && handle != null,
      );

  ResourceMutation<CreateManagedUserRequest, ManagedUser> createUserMutation({
    void Function(ManagedUser data, CreateManagedUserRequest variables)? onSuccess,
    void Function(Object error, CreateManagedUserRequest variables)? onError,
    ManagementFetcher? fetcher,
  }) =>
      _mutation(
        (CreateManagedUserRequest payload) => client.createUser(payload, fetcher: fetcher),
        (_) => [
          [ManagementQueryKeys.users],
        ],
        onSuccess,
        onError,
      );

  ResourceMutation<UpdateUserVariables, ManagedUser> updateUserMutation({
    void Function(ManagedUser data, UpdateUserVariables variables)? onSuccess,
    void Function(Object error, UpdateUserVariables variables)? onError,
    ManagementFetcher? fetcher,
  }) =>
      _mutation(
        (UpdateUserVariables v) => client.updateUser(v.userId, v.data, fetcher: fetcher),
        (UpdateUserVariables v) => [
          [ManagementQueryKeys.user, v.userId],
          [ManagementQueryKeys.users],
        ],
        onSuccess,
        onError,
      );

  /// Sends a user a link to verify an attribute, through the administrator-initiated verification
  /// flow named by the variables' handle (see
  /// [UserAttributeVerificationOperations.sendUserAttributeVerification]), then reloads the user.
  ResourceMutation<SendUserAttributeVerificationVariables, UserAttributeVerificationResult>
      sendUserAttributeVerificationMutation({
    void Function(UserAttributeVerificationResult data, SendUserAttributeVerificationVariables variables)? onSuccess,
    void Function(Object error, SendUserAttributeVerificationVariables variables)? onError,
    ManagementFetcher? fetcher,
  }) =>
          _mutation(
            (SendUserAttributeVerificationVariables v) =>
                client.sendUserAttributeVerification(v.userId, v.attribute, handle: v.handle, fetcher: fetcher),
            (SendUserAttributeVerificationVariables v) => [
              [ManagementQueryKeys.user, v.userId],
            ],
            onSuccess,
            onError,
          );

  /// Sends a user a link to set a new value for a credential, through the administrator-initiated
  /// reset flow named by the variables' handle (see
  /// [UserCredentialResetOperations.sendUserCredentialReset]), then reloads the user. Its data is
  /// the credential the link was sent for.
  ResourceMutation<SendUserCredentialResetVariables, String> sendUserCredentialResetMutation({
    void Function(String credential, SendUserCredentialResetVariables variables)? onSuccess,
    void Function(Object error, SendUserCredentialResetVariables variables)? onError,
    ManagementFetcher? fetcher,
  }) =>
      _mutation(
        (SendUserCredentialResetVariables v) async {
          await client.sendUserCredentialReset(v.userId, v.credential, handle: v.handle, fetcher: fetcher);
          return v.credential;
        },
        (SendUserCredentialResetVariables v) => [
          [ManagementQueryKeys.user, v.userId],
        ],
        onSuccess,
        onError,
      );

  /// Deletes a user. [administrationMode] picks how (see [ThunderIDManagementClient.deleteUser]).
  ResourceMutation<String, void> deleteUserMutation({
    void Function(void data, String userId)? onSuccess,
    void Function(Object error, String userId)? onError,
    AdministrationMode administrationMode = AdministrationMode.native,
    ManagementFetcher? fetcher,
  }) =>
      _mutation(
        (String userId) => client.deleteUser(userId, administrationMode: administrationMode, fetcher: fetcher),
        (_) => [
          [ManagementQueryKeys.users],
        ],
        onSuccess,
        onError,
      );

  // ── Groups ──────────────────────────────────────────────────────────────

  ResourceQuery<ManagementPage<Group>> groupsQuery({
    String? filter,
    int? limit,
    int? offset,
    bool enabled = true,
    ManagementFetcher? fetcher,
  }) =>
      _query(
        [ManagementQueryKeys.groups, {'filter': filter, 'limit': limit, 'offset': offset}],
        () => client.getGroups(filter: filter, limit: limit, offset: offset, fetcher: fetcher),
        enabled,
      );

  ResourceQuery<Group> groupQuery(String? groupId, {bool enabled = true, ManagementFetcher? fetcher}) => _query(
        [ManagementQueryKeys.group, groupId],
        () => client.getGroup(groupId!, fetcher: fetcher),
        enabled && groupId != null,
      );

  ResourceQuery<ManagementPage<GroupMember>> groupMembersQuery(
    String? groupId, {
    int? limit,
    int? offset,
    bool enabled = true,
    ManagementFetcher? fetcher,
  }) =>
      _query(
        [ManagementQueryKeys.groupMembers, groupId, {'limit': limit, 'offset': offset}],
        () => client.getGroupMembers(groupId!, limit: limit, offset: offset, fetcher: fetcher),
        enabled && groupId != null,
      );

  ResourceMutation<CreateGroupRequest, Group> createGroupMutation({
    void Function(Group data, CreateGroupRequest variables)? onSuccess,
    void Function(Object error, CreateGroupRequest variables)? onError,
    ManagementFetcher? fetcher,
  }) =>
      _mutation(
        (CreateGroupRequest payload) => client.createGroup(payload, fetcher: fetcher),
        (_) => [
          [ManagementQueryKeys.groups],
          [ManagementQueryKeys.memberships],
        ],
        onSuccess,
        onError,
      );

  ResourceMutation<UpdateGroupVariables, Group> updateGroupMutation({
    void Function(Group data, UpdateGroupVariables variables)? onSuccess,
    void Function(Object error, UpdateGroupVariables variables)? onError,
    ManagementFetcher? fetcher,
  }) =>
      _mutation(
        (UpdateGroupVariables v) => client.updateGroup(v.groupId, v.data, fetcher: fetcher),
        (UpdateGroupVariables v) => [
          [ManagementQueryKeys.group, v.groupId],
          [ManagementQueryKeys.groups],
          [ManagementQueryKeys.memberships],
        ],
        onSuccess,
        onError,
      );

  /// Deletes a group. [administrationMode] picks how (see [ThunderIDManagementClient.deleteGroup]).
  ResourceMutation<String, void> deleteGroupMutation({
    void Function(void data, String groupId)? onSuccess,
    void Function(Object error, String groupId)? onError,
    AdministrationMode administrationMode = AdministrationMode.native,
    ManagementFetcher? fetcher,
  }) =>
      _mutation(
        (String groupId) => client.deleteGroup(groupId, administrationMode: administrationMode, fetcher: fetcher),
        (_) => [
          [ManagementQueryKeys.groups],
          [ManagementQueryKeys.memberships],
          [ManagementQueryKeys.roleAssignments],
        ],
        onSuccess,
        onError,
      );

  ResourceMutation<GroupMembersVariables, Group?> addGroupMembersMutation({
    void Function(Group? data, GroupMembersVariables variables)? onSuccess,
    void Function(Object error, GroupMembersVariables variables)? onError,
    ManagementFetcher? fetcher,
  }) =>
      _mutation(
        (GroupMembersVariables v) => client.addGroupMembers(v.groupId, v.members, fetcher: fetcher),
        _groupMembershipKeys,
        onSuccess,
        onError,
      );

  /// Removes group members. [administrationMode] picks how (see
  /// [ThunderIDManagementClient.removeGroupMembers]).
  ResourceMutation<GroupMembersVariables, Group?> removeGroupMembersMutation({
    void Function(Group? data, GroupMembersVariables variables)? onSuccess,
    void Function(Object error, GroupMembersVariables variables)? onError,
    AdministrationMode administrationMode = AdministrationMode.native,
    ManagementFetcher? fetcher,
  }) =>
      _mutation(
        (GroupMembersVariables v) => client.removeGroupMembers(
          v.groupId,
          v.members,
          administrationMode: administrationMode,
          fetcher: fetcher,
        ),
        _groupMembershipKeys,
        onSuccess,
        onError,
      );

  static List<ResourceQueryKey> _groupMembershipKeys(GroupMembersVariables v) => [
        [ManagementQueryKeys.group, v.groupId],
        [ManagementQueryKeys.groupMembers, v.groupId],
        [ManagementQueryKeys.memberships],
        [ManagementQueryKeys.roleAssignments],
      ];

  // ── Roles ───────────────────────────────────────────────────────────────

  ResourceQuery<ManagementPage<Role>> rolesQuery({
    int? limit,
    int? offset,
    bool enabled = true,
    ManagementFetcher? fetcher,
  }) =>
      _query(
        [ManagementQueryKeys.roles, {'limit': limit, 'offset': offset}],
        () => client.getRoles(limit: limit, offset: offset, fetcher: fetcher),
        enabled,
      );

  ResourceQuery<Role> roleQuery(String? roleId, {bool enabled = true, ManagementFetcher? fetcher}) => _query(
        [ManagementQueryKeys.role, roleId],
        () => client.getRole(roleId!, fetcher: fetcher),
        enabled && roleId != null,
      );

  ResourceQuery<ManagementPage<RoleAssignment>> roleAssignmentsQuery(
    String? roleId, {
    RoleAssigneeType? type,
    int? limit,
    int? offset,
    bool enabled = true,
    ManagementFetcher? fetcher,
  }) =>
      _query(
        [
          ManagementQueryKeys.roleAssignments,
          roleId,
          {'limit': limit, 'offset': offset, 'type': type?.value},
        ],
        () => client.getRoleAssignments(roleId!, type: type, limit: limit, offset: offset, fetcher: fetcher),
        enabled && roleId != null,
      );

  ResourceMutation<CreateRoleRequest, Role> createRoleMutation({
    void Function(Role data, CreateRoleRequest variables)? onSuccess,
    void Function(Object error, CreateRoleRequest variables)? onError,
    ManagementFetcher? fetcher,
  }) =>
      _mutation(
        (CreateRoleRequest payload) => client.createRole(payload, fetcher: fetcher),
        (_) => [
          [ManagementQueryKeys.roles],
          [ManagementQueryKeys.roleAssignments],
        ],
        onSuccess,
        onError,
      );

  ResourceMutation<UpdateRoleVariables, Role> updateRoleMutation({
    void Function(Role data, UpdateRoleVariables variables)? onSuccess,
    void Function(Object error, UpdateRoleVariables variables)? onError,
    ManagementFetcher? fetcher,
  }) =>
      _mutation(
        (UpdateRoleVariables v) => client.updateRole(v.roleId, v.data, fetcher: fetcher),
        (UpdateRoleVariables v) => [
          [ManagementQueryKeys.role, v.roleId],
          [ManagementQueryKeys.roles],
        ],
        onSuccess,
        onError,
      );

  /// Deletes a role. [administrationMode] picks how (see [ThunderIDManagementClient.deleteRole]).
  ResourceMutation<String, void> deleteRoleMutation({
    void Function(void data, String roleId)? onSuccess,
    void Function(Object error, String roleId)? onError,
    AdministrationMode administrationMode = AdministrationMode.native,
    ManagementFetcher? fetcher,
  }) =>
      _mutation(
        (String roleId) => client.deleteRole(roleId, administrationMode: administrationMode, fetcher: fetcher),
        (_) => [
          [ManagementQueryKeys.roles],
          [ManagementQueryKeys.roleAssignments],
        ],
        onSuccess,
        onError,
      );

  ResourceMutation<RoleAssignmentsVariables, void> addRoleAssignmentsMutation({
    void Function(void data, RoleAssignmentsVariables variables)? onSuccess,
    void Function(Object error, RoleAssignmentsVariables variables)? onError,
    ManagementFetcher? fetcher,
  }) =>
      _mutation(
        (RoleAssignmentsVariables v) => client.addRoleAssignments(v.roleId, v.assignments, fetcher: fetcher),
        (_) => [
          [ManagementQueryKeys.roleAssignments],
        ],
        onSuccess,
        onError,
      );

  /// Removes role assignments. [administrationMode] picks how (see
  /// [ThunderIDManagementClient.removeRoleAssignments]).
  ResourceMutation<RoleAssignmentsVariables, void> removeRoleAssignmentsMutation({
    void Function(void data, RoleAssignmentsVariables variables)? onSuccess,
    void Function(Object error, RoleAssignmentsVariables variables)? onError,
    AdministrationMode administrationMode = AdministrationMode.native,
    ManagementFetcher? fetcher,
  }) =>
      _mutation(
        (RoleAssignmentsVariables v) => client.removeRoleAssignments(
          v.roleId,
          v.assignments,
          administrationMode: administrationMode,
          fetcher: fetcher,
        ),
        (_) => [
          [ManagementQueryKeys.roleAssignments],
        ],
        onSuccess,
        onError,
      );

  // ── Agents ──────────────────────────────────────────────────────────────

  /// [projectId] lists one project's agents; the server takes no [filter] with it other than one
  /// on `ouId`.
  ResourceQuery<ManagementPage<Agent>> agentsQuery({
    String? filter,
    String? projectId,
    int? limit,
    int? offset,
    bool enabled = true,
    ManagementFetcher? fetcher,
  }) =>
      _query(
        [
          ManagementQueryKeys.agents,
          {'filter': filter, 'projectId': projectId, 'limit': limit, 'offset': offset},
        ],
        () => client.getAgents(filter: filter, projectId: projectId, limit: limit, offset: offset, fetcher: fetcher),
        enabled,
      );

  ResourceQuery<Agent> agentQuery(String? agentId, {bool enabled = true, ManagementFetcher? fetcher}) => _query(
        [ManagementQueryKeys.agent, agentId],
        () => client.getAgent(agentId!, fetcher: fetcher),
        enabled && agentId != null,
      );

  ResourceQuery<ManagementPage<MembershipGroup>> agentGroupsQuery(
    String? agentId, {
    int? limit,
    int? offset,
    bool enabled = true,
    ManagementFetcher? fetcher,
  }) =>
      _query(
        [ManagementQueryKeys.memberships, 'agent', agentId, {'limit': limit, 'offset': offset}],
        () => client.getAgentGroups(agentId!, limit: limit, offset: offset, fetcher: fetcher),
        enabled && agentId != null,
      );

  ResourceQuery<ManagementPage<String>> agentRolesQuery(
    String? agentId, {
    int? limit,
    int? offset,
    bool enabled = true,
    ManagementFetcher? fetcher,
  }) =>
      _query(
        [ManagementQueryKeys.roleAssignments, 'agent', agentId, {'limit': limit, 'offset': offset}],
        () => client.getAgentRoles(agentId!, limit: limit, offset: offset, fetcher: fetcher),
        enabled && agentId != null,
      );

  ResourceQuery<ManagementPage<AgentType>> agentTypesQuery({
    int? limit,
    int? offset,
    bool enabled = true,
    ManagementFetcher? fetcher,
  }) =>
      _query(
        [ManagementQueryKeys.agentTypes, {'limit': limit, 'offset': offset}],
        () => client.getAgentTypes(limit: limit, offset: offset, fetcher: fetcher),
        enabled,
      );

  ResourceMutation<CreateAgentRequest, Agent> createAgentMutation({
    void Function(Agent data, CreateAgentRequest variables)? onSuccess,
    void Function(Object error, CreateAgentRequest variables)? onError,
    ManagementFetcher? fetcher,
  }) =>
      _mutation(
        (CreateAgentRequest payload) => client.createAgent(payload, fetcher: fetcher),
        (_) => [
          [ManagementQueryKeys.agents],
        ],
        onSuccess,
        onError,
      );

  ResourceMutation<UpdateAgentVariables, Agent> updateAgentMutation({
    void Function(Agent data, UpdateAgentVariables variables)? onSuccess,
    void Function(Object error, UpdateAgentVariables variables)? onError,
    ManagementFetcher? fetcher,
  }) =>
      _mutation(
        (UpdateAgentVariables v) => client.updateAgent(v.agentId, v.data, fetcher: fetcher),
        (UpdateAgentVariables v) => [
          [ManagementQueryKeys.agent, v.agentId],
          [ManagementQueryKeys.agents],
        ],
        onSuccess,
        onError,
      );

  ResourceMutation<String, void> deleteAgentMutation({
    void Function(void data, String agentId)? onSuccess,
    void Function(Object error, String agentId)? onError,
    ManagementFetcher? fetcher,
  }) =>
      _mutation(
        (String agentId) => client.deleteAgent(agentId, fetcher: fetcher),
        (_) => [
          [ManagementQueryKeys.agents],
        ],
        onSuccess,
        onError,
      );

  // ── Applications ────────────────────────────────────────────────────────

  /// [projectId] lists one project's applications.
  ResourceQuery<ManagementPage<BasicApplication>> applicationsQuery({
    String? projectId,
    int? limit,
    int? offset,
    bool enabled = true,
    ManagementFetcher? fetcher,
  }) =>
      _query(
        [ManagementQueryKeys.applications, {'projectId': projectId, 'limit': limit, 'offset': offset}],
        () => client.getApplications(projectId: projectId, limit: limit, offset: offset, fetcher: fetcher),
        enabled,
      );

  ResourceQuery<Application> applicationQuery(
    String? applicationId, {
    bool enabled = true,
    ManagementFetcher? fetcher,
  }) =>
      _query(
        [ManagementQueryKeys.application, applicationId],
        () => client.getApplication(applicationId!, fetcher: fetcher),
        enabled && applicationId != null,
      );

  ResourceMutation<CreateApplicationRequest, Application> createApplicationMutation({
    void Function(Application data, CreateApplicationRequest variables)? onSuccess,
    void Function(Object error, CreateApplicationRequest variables)? onError,
    ManagementFetcher? fetcher,
  }) =>
      _mutation(
        (CreateApplicationRequest payload) => client.createApplication(payload, fetcher: fetcher),
        (_) => [
          [ManagementQueryKeys.applications],
        ],
        onSuccess,
        onError,
      );

  ResourceMutation<UpdateApplicationVariables, Application> updateApplicationMutation({
    void Function(Application data, UpdateApplicationVariables variables)? onSuccess,
    void Function(Object error, UpdateApplicationVariables variables)? onError,
    ManagementFetcher? fetcher,
  }) =>
      _mutation(
        (UpdateApplicationVariables v) => client.updateApplication(v.applicationId, v.data, fetcher: fetcher),
        (UpdateApplicationVariables v) => [
          [ManagementQueryKeys.application, v.applicationId],
          [ManagementQueryKeys.applications],
        ],
        onSuccess,
        onError,
      );

  /// Deletes an application. [administrationMode] picks how (see
  /// [ThunderIDManagementClient.deleteApplication]).
  ResourceMutation<String, void> deleteApplicationMutation({
    void Function(void data, String applicationId)? onSuccess,
    void Function(Object error, String applicationId)? onError,
    AdministrationMode administrationMode = AdministrationMode.native,
    ManagementFetcher? fetcher,
  }) =>
      _mutation(
        (String applicationId) => client.deleteApplication(
          applicationId,
          administrationMode: administrationMode,
          fetcher: fetcher,
        ),
        (_) => [
          [ManagementQueryKeys.applications],
          [ManagementQueryKeys.roleAssignments],
        ],
        onSuccess,
        onError,
      );

  /// Regenerates an application's client secret. The new secret is in the result's
  /// `clientSecret`, readable only there. [administrationMode] picks how (see
  /// [ThunderIDManagementClient.regenerateClientSecret]).
  ResourceMutation<String, RegenerateClientSecretResult> regenerateClientSecretMutation({
    void Function(RegenerateClientSecretResult data, String applicationId)? onSuccess,
    void Function(Object error, String applicationId)? onError,
    AdministrationMode administrationMode = AdministrationMode.native,
    ManagementFetcher? fetcher,
  }) =>
      _mutation(
        (String applicationId) => client.regenerateClientSecret(
          applicationId,
          administrationMode: administrationMode,
          fetcher: fetcher,
        ),
        (String applicationId) => [
          [ManagementQueryKeys.application, applicationId],
        ],
        onSuccess,
        onError,
      );

  // ── Flows ───────────────────────────────────────────────────────────────

  /// Lists flows; with [ouId], the ones that organization unit owns followed by the ones shared
  /// with it (see [FlowOperations.getFlows]).
  ResourceQuery<ManagementPage<ManagedFlow>> flowsQuery({
    String? flowType,
    String? ouId,
    int? limit,
    int? offset,
    bool enabled = true,
    ManagementFetcher? fetcher,
  }) =>
      _query(
        [
          ManagementQueryKeys.flows,
          {'flowType': flowType, 'ouId': ouId, 'limit': limit, 'offset': offset},
        ],
        () => client.getFlows(flowType: flowType, ouId: ouId, limit: limit, offset: offset, fetcher: fetcher),
        enabled,
      );

  /// [flowId] as the organization unit [ouId] sees it, which carries the variables it declares
  /// (read them with `getFlowVariableDefinitions`).
  ResourceQuery<FlowDefinition> flowVariableDefinitionsQuery(
    String? flowId,
    String? ouId, {
    bool enabled = true,
    ManagementFetcher? fetcher,
  }) =>
      _query(
        [ManagementQueryKeys.flowVariableDefinitions, flowId, ouId],
        () => client.getFlow(flowId!, ouId: ouId, fetcher: fetcher),
        enabled && flowId != null && ouId != null,
      );

  /// The values the organization unit [ouId] has set for [flowId]'s variables.
  ResourceQuery<FlowVariables> flowVariableValuesQuery(
    String? flowId,
    String? ouId, {
    bool enabled = true,
    ManagementFetcher? fetcher,
  }) =>
      _query(
        [ManagementQueryKeys.flowVariableValues, flowId, ouId],
        () => client.getFlowVariables(flowId!, ouId!, fetcher: fetcher),
        enabled && flowId != null && ouId != null,
      );

  /// What the organization unit [ouId] may do with [flowId]'s variables.
  ResourceQuery<ResolvedOverlay> flowOverlayRulesQuery(
    String? flowId,
    String? ouId, {
    bool enabled = true,
    ManagementFetcher? fetcher,
  }) =>
      _query(
        [ManagementQueryKeys.flowVariableDefinitions, 'overlay', flowId, ouId],
        () => client.getFlowOverlayRules(flowId!, ouId!, fetcher: fetcher),
        enabled && flowId != null && ouId != null,
      );

  /// The first 100 connections the organization unit [ouId] owns or has shared into it, the
  /// choices of a connection variable.
  ResourceQuery<ManagementPage<ConnectionInstance>> flowVariableConnectionsQuery(
    String? ouId, {
    bool enabled = true,
    ManagementFetcher? fetcher,
  }) =>
      _query(
        [ManagementQueryKeys.flowVariableDefinitions, 'connections', ouId],
        () => client.getConnections(ouId: ouId, limit: 100, fetcher: fetcher),
        enabled && ouId != null,
      );

  /// Replaces the values an organization unit holds for a flow's variables, then reloads them.
  ResourceMutation<UpdateFlowVariablesVariables, FlowVariables> updateFlowVariablesMutation({
    void Function(FlowVariables data, UpdateFlowVariablesVariables variables)? onSuccess,
    void Function(Object error, UpdateFlowVariablesVariables variables)? onError,
    ManagementFetcher? fetcher,
  }) =>
      _mutation(
        (UpdateFlowVariablesVariables v) => client.updateFlowVariables(v.flowId, v.ouId, v.values, fetcher: fetcher),
        (UpdateFlowVariablesVariables v) => [
          [ManagementQueryKeys.flowVariableValues, v.flowId, v.ouId],
        ],
        onSuccess,
        onError,
      );

  // ── Account lifecycle ───────────────────────────────────────────────────

  /// The account lifecycle flows the server configures for [kind], keyed by `flow` server-config
  /// key (see [AccountLifecycleSubjectKind.flowConfigKeys]). Pass the result to
  /// [getAccountLifecycleActions]. Reading it needs a token that may read the server
  /// configuration.
  ResourceQuery<Map<String, String>> accountLifecycleFlowsQuery(
    AccountLifecycleSubjectKind kind, {
    bool enabled = true,
    ManagementFetcher? fetcher,
  }) =>
      _query(
        [ManagementQueryKeys.administrationFlows, 'account-lifecycle', kind.name],
        () => client.resolveAdministrationFlows(kind.flowConfigKeys.values.toList(), fetcher: fetcher),
        enabled,
      );

  /// The handle of the administrator-initiated attribute verification flow, keyed by
  /// [AdministrationFlowConfigKey.adminAttributeVerification]; the map is empty when none is
  /// configured. Reading it needs a token that may read the server configuration.
  ResourceQuery<Map<String, String>> adminAttributeVerificationHandleQuery({
    bool enabled = true,
    ManagementFetcher? fetcher,
  }) =>
      _query(
        [ManagementQueryKeys.administrationFlows, 'attribute-verification'],
        () => client.resolveAdministrationFlowHandles(
          const [AdministrationFlowConfigKey.adminAttributeVerification],
          fetcher: fetcher,
        ),
        enabled,
      );

  /// The handle of the administrator-initiated credential reset flow, keyed by
  /// [AdministrationFlowConfigKey.adminUserCredentialReset]; the map is empty when none is
  /// configured. Reading it needs a token that may read the server configuration.
  ResourceQuery<Map<String, String>> adminUserCredentialResetHandleQuery({
    bool enabled = true,
    ManagementFetcher? fetcher,
  }) =>
      _query(
        [ManagementQueryKeys.administrationFlows, 'credential-reset'],
        () => client.resolveAdministrationFlowHandles(
          const [AdministrationFlowConfigKey.adminUserCredentialReset],
          fetcher: fetcher,
        ),
        enabled,
      );

  /// Suspends, unsuspends or unlocks an identity of [kind] through its administration flow (see
  /// [AccountLifecycleOperations.runAccountLifecycleAction]), then reloads the identity and its
  /// list.
  ResourceMutation<AccountLifecycleVariables, AccountLifecycleResult> accountLifecycleMutation(
    AccountLifecycleSubjectKind kind, {
    void Function(AccountLifecycleResult data, AccountLifecycleVariables variables)? onSuccess,
    void Function(Object error, AccountLifecycleVariables variables)? onError,
    ManagementFetcher? fetcher,
  }) =>
      _mutation(
        (AccountLifecycleVariables v) => client.runAccountLifecycleAction(
          kind,
          v.action,
          v.subject,
          operatorNote: v.operatorNote,
          fetcher: fetcher,
        ),
        (AccountLifecycleVariables v) => switch (kind) {
          AccountLifecycleSubjectKind.user => [
              [ManagementQueryKeys.user, v.subject],
              [ManagementQueryKeys.users],
            ],
          AccountLifecycleSubjectKind.agent => [
              [ManagementQueryKeys.agent, v.subject],
              [ManagementQueryKeys.agents],
            ],
          AccountLifecycleSubjectKind.application => [
              [ManagementQueryKeys.application, v.subject],
              [ManagementQueryKeys.applications],
            ],
        },
        onSuccess,
        onError,
      );
}
