// Copyright 2026 The ThunderID Authors
// SPDX-License-Identifier: Apache-2.0

import '../../models/flow_models.dart';
import '../../models/management/access_status.dart';
import '../../models/management/administration.dart';
import '../../models/management/entity_type.dart';
import '../../models/management/json_reader.dart';
import '../../models/thunderid_error.dart';
import 'administration_flows.dart';
import 'management_request.dart';
import 'management_transport.dart';
import 'thunderid_management_client.dart';

const String _operation = 'sendUserCredentialReset';

/// Which credentials an administrator can send a reset link for, and when.
abstract final class AdminCredentialReset {
  /// Names of the credentials in a user type's [schema] that a reset link can be sent for, sorted.
  /// Only a text credential qualifies: the reset flow refuses a number credential.
  static List<String> resettableCredentials(EntityTypeSchema? schema) => [
        for (final entry in (schema ?? const <String, dynamic>{}).entries)
          if (entry.value is Map &&
              (entry.value as Map)['credential'] == true &&
              '${(entry.value as Map)['type']}'.toLowerCase() == 'string')
            entry.key,
      ]..sort();

  /// Whether an account in [status] cannot be sent a reset link. The server refuses the reset for a
  /// suspended or expired account; a locked account stays eligible, since a new credential is how
  /// it recovers.
  static bool isHeld(String? status) => status == AccessStatusValue.suspended || status == AccessStatusValue.expired;
}

/// Administrator-initiated credential reset: sending a user a link to set a new value for one of
/// their credentials.
///
/// It runs the server's `ADMIN_INITIATED` flow at `{baseUrl}/flow/execute` with the
/// administrator's token. The flow pauses once the link is sent, and the user finishes it from the
/// link, without the administrator.
extension UserCredentialResetOperations on ThunderIDManagementClient {
  /// Sends [userId] a link to set a new value for their [credential], such as `password`, through
  /// the administrator-initiated reset flow [handle]. Once the link is sent, the flow removes the
  /// current value, so the credential stops working until the user sets a new one. Without a
  /// [handle], the one the server configures (`adminUserCredentialResetFlow`, see
  /// [AdministrationFlowConfigKey.adminUserCredentialReset]) is used, which needs a token that may
  /// read server configuration. With none configured it raises [AdministrationFlowError]
  /// (`sendUserCredentialReset-NotConfiguredError-001`) and sends nothing.
  ///
  /// Returns only when the flow reports the email as sent. Raises [ThunderIDErrorCode.invalidInput]
  /// before any request when [userId] or [credential] is blank, and the usual [IAMApiException]
  /// when the server refuses the request. A refused step raises [AdministrationFlowError] with the
  /// step's code (such as `FET-1114` for a suspended user), and a flow that does not report the
  /// email as sent raises it with `sendUserCredentialReset-UnexpectedStateError-001`; the
  /// credential may already be removed then, so send the link again.
  Future<void> sendUserCredentialReset(
    String userId,
    String credential, {
    String? handle,
    ManagementFetcher? fetcher,
  }) async {
    if (userId.trim().isEmpty || credential.trim().isEmpty) {
      throw const IAMException(
        ThunderIDErrorCode.invalidInput,
        '$_operation: a user identifier and a credential are required.',
      );
    }
    const configKey = AdministrationFlowConfigKey.adminUserCredentialReset;
    final flowHandle = handle != null && handle.trim().isNotEmpty
        ? handle
        : (await resolveAdministrationFlowHandles(const [configKey], fetcher: fetcher))[configKey];
    if (flowHandle == null) {
      throw const AdministrationFlowError(
        'No credential reset flow is configured, so no link was sent. '
            'Configure the "adminUserCredentialResetFlow" handle in the server configuration.',
        '$_operation-NotConfiguredError-001',
      );
    }
    final result = readMap(
      await sendManagementRequest(
        fetcher: fetcher ?? this.fetcher,
        operation: _operation,
        failureMessage: 'Failed to send the credential reset link',
        method: 'POST',
        url: buildServerUrl(_operation, baseUrl, 'flow', id: 'execute'),
        observe: false,
        body: {
          'flowType': FlowType.adminInitiated.value,
          'handle': flowHandle,
          'inputs': {
            AdministrationFlowInput.subject: userId,
            AdministrationFlowInput.credential: credential,
          },
          'verbose': true,
        },
      ),
    );
    final status = readOptionalString(result, 'flowStatus');
    final data = readMap(readMap(result['data'])['additionalData']);
    if (status == 'INCOMPLETE' && data[AdministrationFlowData.emailSent]?.toString() == 'true') return;

    if (status == 'ERROR') {
      final flowError = AdministrationFlowStepError.fromJson(result['error']);
      throw AdministrationFlowError(
        flowError.message?.defaultValue ?? flowError.description?.defaultValue ?? 'The reset link was not sent.',
        flowError.code ?? '$_operation-FlowError-001',
        flowError: flowError,
      );
    }

    throw const AdministrationFlowError(
      'The credential reset flow did not report a sent link. The credential may already be removed, '
          'so send the link again.',
      '$_operation-UnexpectedStateError-001',
    );
  }
}
