package dev.thunderid.flutter

import android.app.Activity
import android.content.Context
import android.net.Uri
import io.flutter.plugin.common.MethodChannel.Result
import dev.thunderid.android.*
import dev.thunderid.android.api.account.ManagedSession
import dev.thunderid.android.api.account.ManagedSessionRevocationResponse
import dev.thunderid.android.api.account.Passkey
import dev.thunderid.android.api.account.PasskeyAttestationResponse
import dev.thunderid.android.api.account.PasskeyRegistrationCredential
import dev.thunderid.android.api.account.UpdateMeAgentRequest
import dev.thunderid.android.api.management.AccessStatus
import dev.thunderid.android.api.management.Agent
import dev.thunderid.android.api.management.AgentOwner
import dev.thunderid.android.api.management.BasicAgent
import dev.thunderid.android.api.management.OAuth2Config
import dev.thunderid.android.api.auth.FederatedAuthSession
import dev.thunderid.android.api.auth.OrganizationUnitSwitchResult
import dev.thunderid.android.api.auth.SwitchOrganizationUnitOptions
import dev.thunderid.android.api.auth.customTabBrowser
import dev.thunderid.android.api.auth.PasskeyClient
import kotlinx.coroutines.CancellationException
import java.security.MessageDigest
import java.security.SecureRandom
import java.util.Base64

/**
 * Routes Flutter method channel calls to the native Android ThunderIDClient (spec §7.1).
 * All OAuth2/OIDC and token management logic lives in the ThunderID Android SDK.
 */
class ThunderIDMethodHandler(private val context: Context) {
    private val client = ThunderIDClient()
    private val passkeyClient = PasskeyClient()

    /**
     * Set by [ThunderIDFlutterPlugin] from its `ActivityAware` callbacks. Required for
     * `continueFederatedAuth` since launching a Custom Tab needs an Activity context; falls back
     * to the application context (set at construction) if no Activity is currently attached.
     */
    var activity: Activity? = null

    /** Secure stores opened for sign-in on a backend, by preferences name. */
    private val secureStores = mutableMapOf<String, StorageAdapter>()

    suspend fun handle(method: String, args: Map<String, Any?>, result: Result) {
        try {
            when (method) {
                "initialize" -> {
                    // The native SDK this plugin builds against cannot push authorization requests,
                    // so an app that asks for it is refused rather than signed in without pushing.
                    if (args["pushedAuthorizationRequests"] == true) {
                        return unsupported(result, "pushedAuthorizationRequests")
                    }
                    val config = buildConfig(args)
                    val storage = EncryptedStorageAdapter(context, prefsName = "dev.${config.vendor}.sdk.prefs")
                    result.success(client.initialize(config, storage))
                }
                "reInitialize" -> {
                    result.success(client.reInitialize(
                        baseUrl = args["baseUrl"] as? String,
                        clientId = args["clientId"] as? String
                    ))
                }
                "signIn" -> {
                    @Suppress("UNCHECKED_CAST")
                    val payloadMap = args["payload"] as? Map<String, Any?> ?: emptyMap()
                    @Suppress("UNCHECKED_CAST")
                    val requestMap = args["request"] as? Map<String, Any?> ?: emptyMap()
                    // Refused rather than dropped, so a unit-bounded sign-in never runs unbounded.
                    if (requestMap["ouId"] != null) {
                        return unsupported(result, "A sign-in bounded to an organization unit")
                    }
                    val response = client.signIn(buildPayload(payloadMap), buildFlowRequest(requestMap))
                    result.success(encodeFlowResponse(response))
                }
                "continueFederatedAuth" -> {
                    val redirectUrl = args["redirectUrl"] as? String ?: ""
                    val actionId = args["actionId"] as? String ?: ""
                    val applicationId = args["applicationId"] as? String ?: ""
                    val flowId = args["flowId"] as? String
                    val challengeToken = args["challengeToken"] as? String
                    val callbackUri = FederatedAuthSession.launch(activity ?: context, redirectUrl)
                    val code = callbackUri.getQueryParameter("code")
                        ?: throw IAMException(
                            ThunderIDErrorCode.INVALID_GRANT,
                            "Federated sign-in did not return an authorization code"
                        )
                    // Any app can open the callback scheme, so a callback that does not echo the state
                    // this request was started with is not the provider's answer to it. A request with
                    // no state leaves nothing to check, so it is rejected too.
                    val expectedState = Uri.parse(redirectUrl).getQueryParameter("state")
                    val state = callbackUri.getQueryParameter("state")
                    if (expectedState.isNullOrEmpty() || state != expectedState) {
                        throw IAMException(
                            ThunderIDErrorCode.INVALID_GRANT,
                            "Callback state does not match the federated request"
                        )
                    }
                    val payload = EmbeddedSignInPayload(
                        flowId = flowId,
                        actionId = actionId,
                        // Sent back so the server can verify the state against the one it issued.
                        inputs = mapOf("code" to code, "state" to expectedState),
                        challengeToken = challengeToken
                    )
                    val request = EmbeddedFlowRequestConfig(applicationId = applicationId)
                    val response = client.signIn(payload, request)
                    result.success(encodeFlowResponse(response))
                }
                "performPasskeyAuthentication" -> {
                    val requestOptionsJson = args["requestOptionsJson"] as? String ?: ""
                    result.success(passkeyClient.authenticate(activity ?: context, requestOptionsJson))
                }
                "performPasskeyRegistration" -> {
                    val creationOptionsJson = args["creationOptionsJson"] as? String ?: ""
                    result.success(passkeyClient.register(activity ?: context, creationOptionsJson))
                }
                // ── Sign-in on a backend: the Dart layer runs the backend contract and uses these
                // for the PKCE pair, the system browser session, and the secure store. ──
                "generatePkce" -> {
                    result.success(generatePkce())
                }
                "openAuthSession" -> {
                    val url = args["url"] as? String ?: ""
                    val callbackUri = FederatedAuthSession.launch(activity ?: context, url)
                    result.success(callbackUri.toString())
                }
                "readSecureValue" -> {
                    result.success(secureStore(args).retrieve(args["key"] as? String ?: ""))
                }
                "writeSecureValue" -> {
                    secureStore(args).store(args["key"] as? String ?: "", args["value"] as? String ?: "")
                    result.success(null)
                }
                "deleteSecureValue" -> {
                    secureStore(args).delete(args["key"] as? String ?: "")
                    result.success(null)
                }
                "buildSignInUrl" -> {
                    @Suppress("UNCHECKED_CAST")
                    val options = args["options"] as? Map<String, Any?>
                    // Refused rather than dropped, so a unit-bounded sign-in never runs unbounded.
                    if (options?.get("organizationUnitId") != null) {
                        return unsupported(result, "A sign-in bounded to an organization unit")
                    }
                    // signIn reads the server's metadata first, so the URL uses the advertised
                    // authorization endpoint (and a pushed request when the server requires one).
                    result.success(client.signIn())
                }
                "handleRedirectCallback" -> {
                    val url = args["url"] as? String ?: ""
                    val user = client.handleRedirectCallback(url)
                    result.success(encodeUser(user))
                }
                "switchOrganizationUnit" -> {
                    val ouId = args["ouId"] as? String ?: ""
                    val useBrowser = args["useBrowser"] as? Boolean ?: true
                    val options = SwitchOrganizationUnitOptions(
                        browser = if (useBrowser) customTabBrowser(activity ?: context) else null,
                        applicationId = args["applicationId"] as? String,
                    )
                    result.success(
                        when (val outcome = client.switchOrganizationUnit(ouId, options)) {
                            is OrganizationUnitSwitchResult.Switched ->
                                mapOf("status" to "switched", "user" to encodeUser(outcome.user))
                            is OrganizationUnitSwitchResult.SignInRequired ->
                                mapOf("status" to "signInRequired", "response" to encodeFlowResponse(outcome.response))
                        }
                    )
                }
                "signOut" -> {
                    result.success(client.signOut())
                }
                "isSignedIn" -> {
                    result.success(client.isSignedIn())
                }
                "signUp" -> {
                    @Suppress("UNCHECKED_CAST")
                    val payloadMap = args["payload"] as? Map<String, Any?>
                    @Suppress("UNCHECKED_CAST")
                    val requestMap = args["request"] as? Map<String, Any?>
                    val response = client.signUp(
                        payload = payloadMap?.let { buildPayload(it) },
                        request = requestMap?.let { buildFlowRequest(it) }
                    )
                    result.success(encodeFlowResponse(response))
                }
                "getAccessToken" -> {
                    result.success(client.getAccessToken())
                }
                "exchangeToken" -> {
                    @Suppress("UNCHECKED_CAST")
                    val configMap = args["config"] as? Map<String, Any?> ?: emptyMap()
                    result.success(encodeTokenResponse(client.exchangeToken(buildTokenExchangeConfig(configMap))))
                }
                "decodeJwtToken" -> {
                    val token = args["token"] as? String ?: ""
                    result.success(client.decodeJwtToken(token).mapValues { unwrapJson(it.value) })
                }
                "clearSession" -> {
                    client.clearSession()
                    result.success(null)
                }
                "getUser" -> {
                    result.success(encodeUser(client.getUser()))
                }
                "setCachedUser" -> {
                    @Suppress("UNCHECKED_CAST")
                    val claims = args["user"] as? Map<String, Any?> ?: emptyMap()
                    client.setCachedUser(User(claims.nonNullValues()))
                    result.success(null)
                }
                "getUserProfile" -> {
                    result.success(encodeUserProfile(client.getUserProfile()))
                }
                "getUserSchema" -> {
                    result.success(client.getUserSchema().mapValues { encodeAttributeSchema(it.value) })
                }
                "getUserMeta" -> {
                    val meta = client.getUserMeta()
                    result.success(
                        mapOf(
                            "schema" to meta.schema.mapValues { encodeAttributeSchema(it.value) },
                            "flows" to mapOf(
                                "attributeVerification" to meta.flows.attributeVerification?.let { mapOf("handle" to it.handle) }
                            )
                        )
                    )
                }
                "updateUserProfile" -> {
                    @Suppress("UNCHECKED_CAST")
                    val payload = args["payload"] as? Map<String, Any?> ?: emptyMap()
                    result.success(encodeUserProfile(client.updateUserProfile(payload.nonNullValues())))
                }
                "updateUserCredentials" -> {
                    val attribute = args["attribute"] as? String ?: "password"
                    val newValue = args["newValue"] as? String ?: ""
                    client.updateUserCredentials(attribute, newValue)
                    result.success(null)
                }
                "verifyAttribute" -> {
                    // Mirrors the two native overloads: a payload continues an execution, otherwise
                    // the attribute and handle start one. The native SDK validates both.
                    @Suppress("UNCHECKED_CAST")
                    val payloadMap = args["payload"] as? Map<String, Any?>
                    val response = if (payloadMap != null) {
                        client.verifyAttribute(buildPayload(payloadMap))
                    } else {
                        client.verifyAttribute(
                            attribute = args["attribute"] as? String ?: "",
                            handle = args["handle"] as? String ?: ""
                        )
                    }
                    result.success(encodeFlowResponse(response))
                }
                // The native SDK sends the /users/me/agents calls with the user's token and
                // refuses a blank agent ID before any request.
                "getMeAgents" -> {
                    val page = client.getMeAgents(
                        kind = args["kind"] as? String,
                        limit = (args["limit"] as? Number)?.toInt(),
                        offset = (args["offset"] as? Number)?.toInt(),
                    )
                    result.success(
                        mapOf(
                            "totalResults" to page.totalResults,
                            "startIndex" to page.startIndex,
                            "count" to page.count,
                            "agents" to page.agents.map { encodeBasicAgent(it) },
                        )
                    )
                }
                "getMeAgent" -> {
                    result.success(encodeAgent(client.getMeAgent(args["id"] as? String ?: "")))
                }
                "updateMeAgent" -> {
                    @Suppress("UNCHECKED_CAST")
                    val request = args["request"] as? Map<String, Any?> ?: emptyMap()
                    result.success(encodeAgent(client.updateMeAgent(args["id"] as? String ?: "", buildUpdateMeAgentRequest(request))))
                }
                "deleteMeAgent" -> {
                    client.deleteMeAgent(args["id"] as? String ?: "")
                    result.success(null)
                }
                "suspendMeAgent" -> {
                    client.suspendMeAgent(args["id"] as? String ?: "")
                    result.success(null)
                }
                "unsuspendMeAgent" -> {
                    client.unsuspendMeAgent(args["id"] as? String ?: "")
                    result.success(null)
                }
                "suspendAllMeAgents" -> {
                    result.success(mapOf("suspendedCount" to client.suspendAllMeAgents().suspendedCount))
                }
                // The native SDK sends the /users/me/sessions calls with the user's token, encodes
                // the session ID as a path segment and refuses a blank one before any request.
                "getMeSessions" -> {
                    val page = client.getMeSessions(
                        limit = (args["limit"] as? Number)?.toInt(),
                        offset = (args["offset"] as? Number)?.toInt(),
                    )
                    result.success(
                        mapOf(
                            "totalResults" to page.totalResults,
                            "startIndex" to page.startIndex,
                            "count" to page.count,
                            "sessions" to page.sessions.map { encodeManagedSession(it) },
                            "links" to page.links?.map { mapOf("href" to it.href, "rel" to it.rel) },
                        )
                    )
                }
                "revokeMeSession" -> {
                    result.success(encodeSessionRevocation(client.revokeMeSession(args["sessionId"] as? String ?: "")))
                }
                "revokeMeSessions" -> {
                    result.success(encodeSessionRevocation(client.revokeMeSessions(args["excludeCurrent"] as? Boolean ?: false)))
                }
                // The native SDK sends the /users/me/passkeys calls with the user's token, encodes the
                // passkey ID as a path segment and refuses a blank one before any request. The device
                // creates the passkey in between, through performPasskeyRegistration.
                "getMePasskeys" -> {
                    result.success(mapOf("passkeys" to client.getMePasskeys().passkeys.map { encodePasskey(it) }))
                }
                "startMePasskeyRegistration" -> {
                    val start = client.startMePasskeyRegistration(args["relyingPartyId"] as? String)
                    result.success(
                        mapOf(
                            // A JSON string, the form performPasskeyRegistration takes.
                            "publicKeyCredentialCreationOptions" to start.publicKeyCredentialCreationOptions,
                            "sessionToken" to start.sessionToken,
                        )
                    )
                }
                "finishMePasskeyRegistration" -> {
                    @Suppress("UNCHECKED_CAST")
                    val credential = args["credential"] as? Map<String, Any?> ?: emptyMap()
                    val passkey = client.finishMePasskeyRegistration(
                        credential = buildPasskeyRegistrationCredential(credential),
                        sessionToken = args["sessionToken"] as? String ?: "",
                        name = args["name"] as? String,
                    )
                    result.success(encodePasskey(passkey))
                }
                "deleteMePasskey" -> {
                    client.deleteMePasskey(args["passkeyId"] as? String ?: "")
                    result.success(null)
                }
                "getFlowMeta" -> {
                    val appId = args["applicationId"] as? String ?: ""
                    val language = args["language"] as? String ?: "en-US"
                    result.success(client.getFlowMeta(appId, language))
                }
                else -> result.notImplemented()
            }
        } catch (e: IAMException) {
            // The server's own error code, such as PSK-1016, goes with the refusal so the Dart layer
            // can show a message specific to it.
            result.error(e.code.value, e.message, e.serverError?.let { mapOf("serverErrorCode" to it.code) })
        } catch (e: CancellationException) {
            // User dismissed the Custom Tab without completing federated sign-in — surfaced as a
            // typed cancellation so the Dart layer can reset state silently instead of erroring.
            result.error("FEDERATED_AUTH_CANCELLED", "User cancelled federated sign-in", null)
        } catch (e: Exception) {
            result.error("UNKNOWN_ERROR", e.message, null)
        }
    }

    /**
     * Answers a call the native SDK this plugin builds against cannot carry out with the error the
     * Dart layer reads as `operationNotSupported`.
     */
    private fun unsupported(result: Result, operation: String) {
        result.error("OPERATION_NOT_SUPPORTED", "$operation is not supported by the native ThunderID SDK", null)
    }

    private fun buildConfig(args: Map<String, Any?>): ThunderIDConfig {
        // Optional: with endpoints.wellKnown set and no baseUrl, the native SDK takes every redirect sign-in
        // endpoint from that discovery document. It validates that at least one of the two is set.
        val baseUrl = args["baseUrl"] as? String
        @Suppress("UNCHECKED_CAST")
        val validationMap = args["tokenValidation"] as? Map<String, Any?>
        val validation = TokenValidationConfig(
            validate = validationMap?.get("validate") as? Boolean ?: true,
            validateIssuer = validationMap?.get("validateIssuer") as? Boolean ?: true,
            clockTolerance = validationMap?.get("clockTolerance") as? Int ?: 0
        )
        val attestationEnabled = args["attestationEnabled"] as? Boolean ?: false
        val cloudProjectNumber = (args["cloudProjectNumber"] as? Number)?.toLong()
        if (attestationEnabled && (cloudProjectNumber == null || cloudProjectNumber <= 0L)) {
            throw IAMException(
                ThunderIDErrorCode.INVALID_CONFIGURATION,
                "cloudProjectNumber must be a positive number when attestationEnabled is true"
            )
        }
        @Suppress("UNCHECKED_CAST")
        return ThunderIDConfig(
            baseUrl = baseUrl,
            clientId = args["clientId"] as? String,
            scopes = (args["scopes"] as? List<String>) ?: listOf("openid"),
            afterSignInUrl = args["afterSignInUrl"] as? String,
            afterSignOutUrl = args["afterSignOutUrl"] as? String,
            applicationId = args["applicationId"] as? String,
            // Lets a development build reach a ThunderID server using the self-signed certificate
            // it generates for localhost. iOS achieves the same at the app level through an
            // NSAppTransportSecurity exemption, so the flag is only meaningful here.
            allowInsecureConnections = args["allowInsecureConnections"] as? Boolean ?: false,
            attestationEnabled = attestationEnabled,
            attestationTokenProvider = if (attestationEnabled) {
                PlayIntegrityTokenProvider(context, cloudProjectNumber!!)::requestToken
            } else {
                null
            },
            tokenValidation = validation,
            endpoints = ThunderIDEndpoints(wellKnown = args["wellKnown"] as? String),
            vendor = args["vendor"] as? String ?: ThunderIDConfig.DEFAULT_VENDOR
        )
    }

    /**
     * The same EncryptedSharedPreferences store `initialize` gives the native SDK, namespaced by
     * the configured vendor.
     */
    private fun secureStore(args: Map<String, Any?>): StorageAdapter {
        val vendor = args["vendor"] as? String ?: ThunderIDConfig.DEFAULT_VENDOR
        val prefsName = "dev.$vendor.sdk.prefs"
        return secureStores.getOrPut(prefsName) { EncryptedStorageAdapter(context, prefsName = prefsName) }
    }

    /** An RFC 7636 PKCE pair: a random verifier and its S256 challenge. */
    private fun generatePkce(): Map<String, String> {
        val bytes = ByteArray(64)
        SecureRandom().nextBytes(bytes)
        val encoder = Base64.getUrlEncoder().withoutPadding()
        val verifier = encoder.encodeToString(bytes)
        val digest = MessageDigest.getInstance("SHA-256").digest(verifier.toByteArray(Charsets.US_ASCII))
        return mapOf("verifier" to verifier, "challenge" to encoder.encodeToString(digest))
    }

    @Suppress("UNCHECKED_CAST")
    private fun buildPayload(map: Map<String, Any?>): EmbeddedSignInPayload = EmbeddedSignInPayload(
        flowId = map["flowId"] as? String,
        actionId = map["actionId"] as? String ?: "",
        inputs = (map["inputs"] as? Map<String, String>) ?: emptyMap(),
        challengeToken = map["challengeToken"] as? String
    )

    private fun buildFlowRequest(map: Map<String, Any?>): EmbeddedFlowRequestConfig {
        val flowTypeStr = map["flowType"] as? String ?: "AUTHENTICATION"
        val flowType = FlowType.values().firstOrNull { it.value == flowTypeStr } ?: FlowType.AUTHENTICATION
        return EmbeddedFlowRequestConfig(
            applicationId = map["applicationId"] as? String ?: "",
            flowType = flowType
        )
    }

    private fun buildTokenExchangeConfig(map: Map<String, Any?>): TokenExchangeRequestConfig = TokenExchangeRequestConfig(
        subjectToken = map["subjectToken"] as? String ?: "",
        subjectTokenType = map["subjectTokenType"] as? String ?: "",
        requestedTokenType = map["requestedTokenType"] as? String,
        audience = map["audience"] as? String
    )

    /**
     * The standard codec can carry nulls, but the SDK models claims and attributes as
     * non-null maps, so drop them the same way the SDK's own `getUser` does.
     */
    private fun Map<String, Any?>.nonNullValues(): Map<String, Any> =
        filterValues { it != null }.mapValues { it.value as Any }

    // Claims are dynamic, so the whole set crosses the channel.
    private fun encodeUser(user: User) = user.claims.mapValues { unwrapJson(it.value) }

    /**
     * JWT claims are decoded with org.json, so a nested claim (for example `assurance`)
     * stays an org.json container. The Flutter standard codec cannot encode those, so
     * rebuild them as plain maps and lists. Mirrors `unwrapClaim` in the iOS handler.
     */
    private fun unwrapJson(value: Any?): Any? = when {
        value === org.json.JSONObject.NULL -> null
        value is org.json.JSONObject ->
            value.keys().asSequence().associateWith { unwrapJson(value.opt(it)) }
        value is org.json.JSONArray ->
            (0 until value.length()).map { unwrapJson(value.opt(it)) }
        else -> value
    }

    // Attributes are deserialized by Gson, which already yields plain maps and lists,
    // so unlike JWT claims they need no unwrapping.
    private fun encodeUserProfile(profile: UserProfile) = mapOf(
        "id" to profile.id,
        "ouId" to profile.ouId,
        "type" to profile.type,
        "attributes" to profile.attributes,
        "display" to profile.display,
        "isReadOnly" to profile.isReadOnly,
        // Absent (null) means the server does not report verification, which differs from none verified.
        "verifiedAttributes" to profile.verifiedAttributes?.mapValues { mapOf("verifiedAt" to it.value.verifiedAt) },
    )

    @Suppress("UNCHECKED_CAST")
    private fun buildUpdateMeAgentRequest(map: Map<String, Any?>) = UpdateMeAgentRequest(
        attributes = map["attributes"] as? Map<String, Any?> ?: emptyMap(),
        description = map["description"] as? String,
        grantTypes = (map["grantTypes"] as? List<*>)?.filterIsInstance<String>() ?: emptyList(),
        redirectUris = (map["redirectUris"] as? List<*>)?.filterIsInstance<String>() ?: emptyList(),
    )

    // Agents cross the channel in the server's JSON shape, so the Dart models read them as they
    // read a management response. Attributes come from Gson as plain maps and lists.
    private fun encodeAgent(agent: Agent): Map<String, Any?> = mapOf(
        "id" to agent.id,
        "ouId" to agent.ouId,
        "ouHandle" to agent.ouHandle,
        "type" to agent.type,
        "display" to agent.display,
        "description" to agent.description,
        "logoUrl" to agent.logoUrl,
        "clientId" to agent.clientId,
        "owner" to agent.owner?.let { encodeAgentOwner(it) },
        "kind" to agent.kind,
        "attributes" to agent.attributes,
        "allowedUserTypes" to agent.allowedUserTypes,
        "allowedAgentTypes" to agent.allowedAgentTypes,
        "authFlowId" to agent.authFlowId,
        "registrationFlowId" to agent.registrationFlowId,
        "isRegistrationFlowEnabled" to agent.isRegistrationFlowEnabled,
        "inboundAuthConfig" to agent.inboundAuthConfig?.map { inbound ->
            mapOf("type" to inbound.type, "config" to inbound.config?.let { encodeOAuth2Config(it) })
        },
        "isReadOnly" to agent.isReadOnly,
        "status" to agent.status?.let { encodeAccessStatus(it) },
    )

    private fun encodeBasicAgent(agent: BasicAgent): Map<String, Any?> = mapOf(
        "id" to agent.id,
        "ouId" to agent.ouId,
        "ouHandle" to agent.ouHandle,
        "type" to agent.type,
        "display" to agent.display,
        "description" to agent.description,
        "logoUrl" to agent.logoUrl,
        "clientId" to agent.clientId,
        "kind" to agent.kind,
        "attributes" to agent.attributes,
        "isReadOnly" to agent.isReadOnly,
        "status" to agent.status?.let { encodeAccessStatus(it) },
    )

    // Sessions cross the channel in the server's JSON shape, so the Dart models read them as the
    // other SDKs read the response.
    private fun encodeManagedSession(session: ManagedSession): Map<String, Any?> = mapOf(
        "id" to session.id,
        "subjectId" to session.subjectId,
        "subjectType" to session.subjectType,
        "subjectDisplayName" to session.subjectDisplayName,
        "type" to session.type,
        "createdAt" to session.createdAt,
        "authenticatedAt" to session.authenticatedAt,
        "lastActiveAt" to session.lastActiveAt,
        "absoluteExpiresAt" to session.absoluteExpiresAt,
        "idleExpiresAt" to session.idleExpiresAt,
        "creationIp" to session.creationIp,
        "lastActiveIp" to session.lastActiveIp,
        "isCurrent" to session.isCurrent,
        "userAgent" to session.userAgent,
        "participants" to session.participants.map { participant ->
            mapOf(
                "appId" to participant.appId,
                "appName" to participant.appName,
                "appLogoUrl" to participant.appLogoUrl,
                "firstJoinedAt" to participant.firstJoinedAt,
                "lastActiveAt" to participant.lastActiveAt,
                "ouId" to participant.ouId,
                "type" to participant.type,
                "channel" to participant.channel,
                "credentials" to participant.credentials,
                "notification" to participant.notification,
            )
        },
    )

    private fun encodeSessionRevocation(response: ManagedSessionRevocationResponse) =
        mapOf("sessions" to response.sessions.map { encodeManagedSession(it) })

    private fun encodePasskey(passkey: Passkey): Map<String, Any?> = mapOf("id" to passkey.id, "name" to passkey.name)

    // The credential crosses the channel in the WebAuthn JSON shape the server reads.
    private fun buildPasskeyRegistrationCredential(credential: Map<String, Any?>): PasskeyRegistrationCredential {
        @Suppress("UNCHECKED_CAST")
        val response = credential["response"] as? Map<String, Any?> ?: emptyMap()
        return PasskeyRegistrationCredential(
            id = credential["id"] as? String ?: "",
            response = PasskeyAttestationResponse(
                attestationObject = response["attestationObject"] as? String ?: "",
                clientDataJSON = response["clientDataJSON"] as? String ?: "",
            ),
            type = credential["type"] as? String ?: "public-key",
            rawId = credential["rawId"] as? String,
        )
    }

    private fun encodeAgentOwner(owner: AgentOwner) = mapOf(
        "id" to owner.id,
        "idType" to owner.idType,
        "isLocal" to owner.isLocal,
    )

    private fun encodeOAuth2Config(config: OAuth2Config) = mapOf(
        "clientId" to config.clientId,
        "redirectUris" to config.redirectUris,
        "postLogoutRedirectUris" to config.postLogoutRedirectUris,
        "grantTypes" to config.grantTypes,
        "responseTypes" to config.responseTypes,
        "tokenEndpointAuthMethod" to config.tokenEndpointAuthMethod,
        "pkceRequired" to config.pkceRequired,
        "publicClient" to config.publicClient,
        "scopes" to config.scopes,
    )

    private fun encodeAccessStatus(status: AccessStatus) = mapOf(
        "value" to status.value,
        "details" to status.details?.let { details ->
            mapOf(
                "reason" to details.reason,
                "since" to details.since,
                "operatorNote" to details.operatorNote,
                "lockedMethods" to details.lockedMethods?.map { mapOf("method" to it.method, "expiresAt" to it.expiresAt) },
                "appliedBy" to details.appliedBy,
            )
        },
    )

    private fun encodeAttributeSchema(schema: AttributeSchema): Map<String, Any?> = mapOf(
        "credential" to schema.credential,
        "description" to schema.description,
        "displayName" to schema.displayName,
        "mutability" to schema.mutability,
        "readOnly" to schema.readOnly,
        "regex" to schema.regex,
        "required" to schema.required,
        "subAttributes" to schema.subAttributes?.map { encodeAttributeSchema(it) },
        "type" to schema.type,
        "unique" to schema.unique,
    )

    private fun encodeFlowResponse(r: EmbeddedFlowResponse) = mapOf(
        "flowId" to r.flowId, "flowStatus" to r.flowStatus.name,
        "stepId" to r.stepId, "type" to r.type,
        "data" to r.data?.let { encodeFlowStepData(it) },
        "assertion" to r.assertion, "failureReason" to r.failureReason,
        "challengeToken" to r.challengeToken, "expiresIn" to r.expiresIn,
        // The error code goes through with the message, so the Dart side can report a well-formed
        // code for a failed sign-in without ever reading the message.
        "error" to r.error?.let { error ->
            mapOf(
                "code" to error.code,
                "message" to error.message?.let {
                    mapOf("key" to it.key, "defaultValue" to it.defaultValue, "params" to it.params)
                },
            )
        }
    )

    private fun encodeFlowStepData(data: FlowStepData) = mapOf(
        "actions" to data.actions?.map { action ->
            mapOf(
                "id" to (action.id?.ifEmpty { null } ?: action.ref ?: action.nextNode ?: "submit"),
                "ref" to action.ref,
                "nextNode" to action.nextNode,
                "type" to action.type,
                "label" to action.label,
                "eventType" to action.eventType,
                "variant" to action.variant,
                "icon" to action.icon
            )
        },
        "inputs" to data.inputs?.map { input ->
            mapOf(
                "name" to input.name,
                "type" to input.type,
                "required" to input.required
            )
        },
        "meta" to data.meta?.let { encodeFlowMeta(it) },
        "additionalData" to data.additionalData
    )

    private fun encodeFlowMeta(meta: FlowMeta) = mapOf(
        "components" to meta.components?.map { encodeFlowComponent(it) }
    )

    private fun encodeFlowComponent(comp: FlowComponent): Map<String, Any?> = mapOf(
        "id" to comp.id,
        "ref" to comp.ref,
        "type" to comp.type,
        "category" to comp.category,
        "label" to comp.label,
        "placeholder" to comp.placeholder,
        "variant" to comp.variant,
        "eventType" to comp.eventType,
        "align" to comp.align,
        "icon" to comp.icon,
        "source" to comp.source,
        "components" to comp.components?.map { encodeFlowComponent(it) }
    )

    private fun encodeTokenResponse(r: TokenResponse) = mapOf(
        "accessToken" to r.accessToken, "tokenType" to r.tokenType,
        "expiresIn" to r.expiresIn, "refreshToken" to r.refreshToken,
        "idToken" to r.idToken, "scope" to r.scope
    )
}
