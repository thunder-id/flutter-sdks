import CryptoKit
import Flutter
import Foundation
import Security
import ThunderID

/// Routes Flutter method channel calls to the native ThunderIDClient (spec §7.1).
/// All OAuth2/OIDC and token management logic lives in the ThunderID iOS SDK, not here.
@MainActor
final class ThunderIDMethodHandler {
    private let client = ThunderIDClient()
    private let federatedAuthSession = FederatedAuthSession()
    private let passkeyAuthSession = PasskeyAuthSession()

    func handle(method: String, args: [String: Any], result: @escaping FlutterResult) async {
        do {
            switch method {
            case "initialize":
                // The native SDK this plugin builds against cannot push authorization requests,
                // so an app that asks for it is refused rather than signed in without pushing.
                if args["pushedAuthorizationRequests"] as? Bool == true {
                    result(unsupported("pushedAuthorizationRequests"))
                    return
                }
                let config = try buildConfig(from: args)
                let ok = try await client.initialize(config: config)
                result(ok)

            case "reInitialize":
                let ok = try await client.reInitialize(
                    baseUrl: args["baseUrl"] as? String,
                    clientId: args["clientId"] as? String
                )
                result(ok)

            case "signIn":
                let payloadMap = args["payload"] as? [String: Any] ?? [:]
                let requestMap = args["request"] as? [String: Any] ?? [:]
                // Refused rather than dropped, so a unit-bounded sign-in never runs unbounded.
                if requestMap["ouId"] != nil {
                    result(unsupported("A sign-in bounded to an organization unit"))
                    return
                }
                let payload = buildEmbeddedPayload(from: payloadMap)
                let request = buildFlowRequestConfig(from: requestMap)
                let response = try await client.signIn(payload: payload, request: request)
                result(encodeFlowResponse(response))

            case "continueFederatedAuth":
                await handleContinueFederatedAuth(args, result: result)

            case "performPasskeyAuthentication":
                let requestOptionsJson = args["requestOptionsJson"] as? String ?? ""
                let inputs = try await passkeyAuthSession.authenticate(requestOptionsJson: requestOptionsJson)
                result(inputs)

            case "performPasskeyRegistration":
                let creationOptionsJson = args["creationOptionsJson"] as? String ?? ""
                let inputs = try await passkeyAuthSession.register(creationOptionsJson: creationOptionsJson)
                result(inputs)

            // Sign-in on a backend: the Dart layer runs the backend contract and uses these for the
            // PKCE pair, the system browser session, and the secure store.
            case "generatePkce":
                result(try generatePkce())

            case "openAuthSession":
                await handleOpenAuthSession(args, result: result)

            case "readSecureValue":
                result(secureStore(args).retrieve(key: args["key"] as? String ?? ""))

            case "writeSecureValue":
                try secureStore(args).store(key: args["key"] as? String ?? "", value: args["value"] as? String ?? "")
                result(nil)

            case "deleteSecureValue":
                secureStore(args).delete(key: args["key"] as? String ?? "")
                result(nil)

            case "buildSignInUrl":
                // Refused rather than dropped, so a unit-bounded sign-in never runs unbounded.
                if (args["options"] as? [String: Any])?["organizationUnitId"] != nil {
                    result(unsupported("A sign-in bounded to an organization unit"))
                    return
                }
                // signInURL reads the server's metadata first, so the URL uses the advertised
                // authorization endpoint (and a pushed request when the server requires one).
                let url = try await client.signInURL()
                result(url.absoluteString)

            case "handleRedirectCallback":
                let urlStr = args["url"] as? String ?? ""
                guard let url = URL(string: urlStr) else {
                    throw ThunderIDError(code: .invalidRedirectUri, message: "Invalid callback URL")
                }
                let user = try await client.handleRedirectCallback(url: url)
                result(encodeUser(user))

            case "switchOrganizationUnit":
                await handleSwitchOrganizationUnit(args, result: result)

            case "signOut":
                let afterUrl = try await client.signOut()
                result(afterUrl)

            case "isSignedIn":
                let signedIn = try await client.isSignedIn()
                result(signedIn)

            case "signUp":
                let payloadMap = args["payload"] as? [String: Any]
                let requestMap = args["request"] as? [String: Any]
                let payload = payloadMap.map { buildEmbeddedPayload(from: $0) }
                let request = requestMap.map { buildFlowRequestConfig(from: $0) }
                let response = try await client.signUp(payload: payload, request: request)
                result(encodeFlowResponse(response))

            case "getAccessToken":
                let token = try await client.getAccessToken()
                result(token)

            case "exchangeToken":
                let configMap = args["config"] as? [String: Any] ?? [:]
                let config = buildTokenExchangeConfig(from: configMap)
                let tokenResponse = try await client.exchangeToken(config: config)
                result(encodeTokenResponse(tokenResponse))

            case "decodeJwtToken":
                let token = args["token"] as? String ?? ""
                let claims = try client.decodeJwtToken(token) as [String: AnyCodable]
                result(claims.mapValues { "\($0.value)" })

            case "clearSession":
                client.clearSession()
                result(nil)

            case "getUser":
                let user = try await client.getUser()
                result(encodeUser(user))

            case "setCachedUser":
                let claims = args["user"] as? [String: Any] ?? [:]
                client.setCachedUser(User(claims: claims.mapValues { AnyCodable($0) }))
                result(nil)

            case "getUserProfile":
                let profile = try await client.getUserProfile()
                result(encodeUserProfile(profile))

            case "getUserSchema":
                let schema = try await client.getUserSchema()
                result(schema.mapValues { encodeAttributeSchema($0) })

            case "getUserMeta":
                let meta = try await client.getUserMeta()
                let flows: [String: Any?] = [
                    "attributeVerification": meta.flows.attributeVerification.map { ["handle": $0.handle] }
                ]
                result(["schema": meta.schema.mapValues { encodeAttributeSchema($0) }, "flows": flows])

            case "updateUserProfile":
                let payload = args["payload"] as? [String: Any] ?? [:]
                let profile = try await client.updateUserProfile(payload: payload)
                result(encodeUserProfile(profile))

            case "updateUserCredentials":
                let attribute = args["attribute"] as? String ?? "password"
                let newValue = args["newValue"] as? String ?? ""
                try await client.updateUserCredentials(attribute: attribute, newValue: newValue)
                result(nil)

            case "verifyAttribute":
                // Mirrors the two native calls: a payload continues an execution, otherwise the
                // attribute and handle start one. The native SDK validates both.
                let response: EmbeddedFlowResponse
                if let payloadMap = args["payload"] as? [String: Any] {
                    response = try await client.verifyAttribute(payload: buildEmbeddedPayload(from: payloadMap))
                } else {
                    response = try await client.verifyAttribute(
                        args["attribute"] as? String ?? "",
                        handle: args["handle"] as? String ?? ""
                    )
                }
                result(encodeFlowResponse(response))

            // The native SDK sends the /users/me/agents calls with the user's token and refuses a
            // blank agent ID before any request. Agents cross the channel in the server's JSON
            // shape, so the Dart models read them as they read a management response.
            case "getMeAgents":
                let page = try await client.getMeAgents(
                    kind: (args["kind"] as? String).map { AgentKind(rawValue: $0) },
                    limit: args["limit"] as? Int,
                    offset: args["offset"] as? Int
                )
                result(try encodeJSON(page))

            case "getMeAgent":
                result(try encodeJSON(try await client.getMeAgent(id: args["id"] as? String ?? "")))

            case "updateMeAgent":
                let request = buildUpdateMeAgentRequest(from: args["request"] as? [String: Any] ?? [:])
                result(try encodeJSON(try await client.updateMeAgent(id: args["id"] as? String ?? "", request)))

            case "deleteMeAgent":
                try await client.deleteMeAgent(id: args["id"] as? String ?? "")
                result(nil)

            case "suspendMeAgent":
                try await client.suspendMeAgent(id: args["id"] as? String ?? "")
                result(nil)

            case "unsuspendMeAgent":
                try await client.unsuspendMeAgent(id: args["id"] as? String ?? "")
                result(nil)

            case "suspendAllMeAgents":
                result(try encodeJSON(try await client.suspendAllMeAgents()))

            // The native SDK sends the /users/me/sessions calls with the user's token, encodes the
            // session ID as a path segment and refuses a blank one before any request. Sessions
            // cross the channel in the server's JSON shape; a revocation with no body has none.
            case "getMeSessions":
                result(try encodeJSON(try await client.getMeSessions(
                    limit: args["limit"] as? Int,
                    offset: args["offset"] as? Int
                )))

            case "revokeMeSession":
                result(try encodeJSON(try await client.revokeMeSession(sessionId: args["sessionId"] as? String ?? "")))

            case "revokeMeSessions":
                result(try encodeJSON(try await client.revokeMeSessions(
                    excludeCurrent: args["excludeCurrent"] as? Bool ?? false
                )))

            // The native SDK sends the /users/me/passkeys calls with the user's token, encodes the
            // passkey ID as a path segment and refuses a blank one before any request. The device
            // creates the passkey in between, through performPasskeyRegistration.
            case "getMePasskeys":
                result(try encodeJSON(try await client.getMePasskeys()))

            case "startMePasskeyRegistration":
                let start = try await client.startMePasskeyRegistration(
                    relyingPartyId: args["relyingPartyId"] as? String
                )
                result([
                    // A JSON string, the form performPasskeyRegistration takes.
                    "publicKeyCredentialCreationOptions": try start.creationOptionsJson(),
                    "sessionToken": start.sessionToken
                ])

            case "finishMePasskeyRegistration":
                let passkey = try await client.finishMePasskeyRegistration(
                    credential: buildPasskeyRegistrationCredential(from: args["credential"] as? [String: Any] ?? [:]),
                    sessionToken: args["sessionToken"] as? String ?? "",
                    name: args["name"] as? String
                )
                result(try encodeJSON(passkey))

            case "deleteMePasskey":
                try await client.deleteMePasskey(passkeyId: args["passkeyId"] as? String ?? "")
                result(nil)

            case "getFlowMeta":
                let appId = args["applicationId"] as? String ?? ""
                let language = args["language"] as? String ?? "en-US"
                let meta = try await client.getFlowMeta(applicationId: appId, language: language)
                result(meta)

            default:
                result(FlutterMethodNotImplemented)
            }
        } catch let error as ThunderIDError {
            // The server's own error code, such as PSK-1016, goes with the refusal so the Dart layer can
            // show a message specific to it.
            result(FlutterError(
                code: error.code.rawValue,
                message: error.message,
                details: error.serverError.map { ["serverErrorCode": $0.code] }
            ))
        } catch {
            result(FlutterError(code: "UNKNOWN_ERROR", message: error.localizedDescription, details: nil))
        }
    }

    /// The error the Dart layer reads as `operationNotSupported`, for a call the native SDK this
    /// plugin builds against cannot carry out.
    private func unsupported(_ operation: String) -> FlutterError {
        FlutterError(
            code: "OPERATION_NOT_SUPPORTED",
            message: "\(operation) is not supported by the native ThunderID SDK",
            details: nil
        )
    }

    // The credential crosses the channel in the WebAuthn JSON shape the server reads.
    private func buildPasskeyRegistrationCredential(from map: [String: Any]) -> PasskeyRegistrationCredential {
        let response = map["response"] as? [String: Any] ?? [:]
        return PasskeyRegistrationCredential(
            id: map["id"] as? String ?? "",
            rawId: map["rawId"] as? String,
            response: PasskeyRegistrationCredential.Response(
                attestationObject: response["attestationObject"] as? String ?? "",
                clientDataJSON: response["clientDataJSON"] as? String ?? ""
            ),
            type: map["type"] as? String ?? "public-key"
        )
    }

    // MARK: - Federated auth (TRIGGER actions)

    /// Resumes a TRIGGER action after the server responded `type: "REDIRECTION"`: opens
    /// `redirectUrl` in an `ASWebAuthenticationSession`, extracts the `code` query parameter
    /// from the provider's callback, rejects it with `INVALID_GRANT` unless it echoes the non-empty
    /// `state` from `redirectUrl`, and resubmits the flow with `inputs: {"code": code, "state": state}` —
    /// mirroring `BaseSignIn.handleRedirection` in `ThunderIDSwiftUI` (spec §6.1 federated
    /// sign-in extension). Handles its own errors and always calls `result` itself so a
    /// cancelled browser session can be reported with a dedicated `FEDERATED_AUTH_CANCELLED`
    /// code instead of falling into the generic `UNKNOWN_ERROR` path.
    private func handleContinueFederatedAuth(_ args: [String: Any], result: @escaping FlutterResult) async {
        let redirectUrlStr = args["redirectUrl"] as? String ?? ""
        guard let url = URL(string: redirectUrlStr) else {
            result(FlutterError(code: "INVALID_REDIRECT_URI", message: "Invalid redirect URL", details: nil))
            return
        }
        guard let scheme = callbackURLScheme(from: url) else {
            result(FlutterError(
                code: "INVALID_CONFIGURATION",
                message: "Unable to determine callback URL scheme from the authorization URL's " +
                    "redirect_uri or afterSignInUrl",
                details: nil
            ))
            return
        }
        do {
            let callbackURL = try await federatedAuthSession.authenticate(url: url, callbackURLScheme: scheme)
            guard let code = URLComponents(url: callbackURL, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "code" })?.value else {
                result(FlutterError(
                    code: "INVALID_GRANT",
                    message: "Authorization code missing from callback URL",
                    details: nil
                ))
                return
            }
            // Any app can open the callback scheme, so a callback that does not echo the state
            // this request was started with is not the provider's answer to it. A request with no
            // state leaves nothing to check, so it is rejected too.
            guard let expectedState = queryValue("state", in: url), !expectedState.isEmpty,
                  queryValue("state", in: callbackURL) == expectedState else {
                result(FlutterError(
                    code: "INVALID_GRANT",
                    message: "Callback state does not match the federated request",
                    details: nil
                ))
                return
            }
            // The state is sent back so the server can verify it against the one it issued.
            let inputs = ["code": code, "state": expectedState]
            let payload = EmbeddedSignInPayload(
                flowId: args["flowId"] as? String,
                actionId: args["actionId"] as? String ?? "",
                inputs: inputs,
                challengeToken: args["challengeToken"] as? String
            )
            let request = buildFlowRequestConfig(from: ["applicationId": args["applicationId"] as? String ?? ""])
            let response = try await client.signIn(payload: payload, request: request)
            result(encodeFlowResponse(response))
        } catch is FederatedAuthSession.CancelledError {
            result(FlutterError(code: "FEDERATED_AUTH_CANCELLED", message: "User cancelled federated sign-in", details: nil))
        } catch let error as ThunderIDError {
            result(FlutterError(code: error.code.rawValue, message: error.message, details: nil))
        } catch {
            result(FlutterError(code: "UNKNOWN_ERROR", message: error.localizedDescription, details: nil))
        }
    }

    // MARK: - Sign-in on a backend

    /// Opens the backend's sign-in URL in an `ASWebAuthenticationSession` and returns the callback
    /// URL as is. The Dart layer checks it and exchanges its one-time `session_code`.
    private func handleOpenAuthSession(_ args: [String: Any], result: @escaping FlutterResult) async {
        guard let url = URL(string: args["url"] as? String ?? "") else {
            result(FlutterError(code: "INVALID_REDIRECT_URI", message: "Invalid sign-in URL", details: nil))
            return
        }
        guard let scheme = callbackURLScheme(from: url) else {
            result(FlutterError(
                code: "INVALID_CONFIGURATION",
                message: "Unable to determine callback URL scheme from the sign-in URL's redirect_uri",
                details: nil
            ))
            return
        }
        do {
            let callbackURL = try await federatedAuthSession.authenticate(url: url, callbackURLScheme: scheme)
            result(callbackURL.absoluteString)
        } catch is FederatedAuthSession.CancelledError {
            result(FlutterError(code: "FEDERATED_AUTH_CANCELLED", message: "User cancelled sign-in", details: nil))
        } catch {
            result(FlutterError(code: "UNKNOWN_ERROR", message: error.localizedDescription, details: nil))
        }
    }

    // MARK: - Organization units

    /// Switches the session to the organization unit `ouId` through the native SDK. With `useBrowser`,
    /// a redirect sign-in bounded to the unit opens in an `ASWebAuthenticationSession` when no device
    /// secret can switch silently; otherwise app-native mode runs the `AUTHENTICATION` flow. Handles its
    /// own errors so a dismissed browser is reported as `FEDERATED_AUTH_CANCELLED`.
    private func handleSwitchOrganizationUnit(_ args: [String: Any], result: @escaping FlutterResult) async {
        let ouId = args["ouId"] as? String ?? ""
        let useBrowser = args["useBrowser"] as? Bool ?? true
        let session = federatedAuthSession
        var options = SwitchOrganizationUnitOptions(applicationId: args["applicationId"] as? String)
        if useBrowser {
            options.authorize = { [weak self] url in
                guard let scheme = await self?.callbackURLScheme(from: url) else {
                    throw ThunderIDError(
                        code: .invalidConfiguration,
                        message: "Unable to determine callback URL scheme from the authorization URL's " +
                            "redirect_uri or afterSignInUrl"
                    )
                }
                return try await session.authenticate(url: url, callbackURLScheme: scheme)
            }
        }
        do {
            switch try await client.switchOrganizationUnit(ouId, options: options) {
            case .switched(let user):
                result(["status": "switched", "user": encodeUser(user)] as [String: Any?])
            case .signInRequired(let response):
                result(["status": "signInRequired", "response": encodeFlowResponse(response)] as [String: Any?])
            }
        } catch is FederatedAuthSession.CancelledError {
            result(FlutterError(code: "FEDERATED_AUTH_CANCELLED", message: "User cancelled sign-in", details: nil))
        } catch let error as ThunderIDError {
            result(FlutterError(code: error.code.rawValue, message: error.message, details: nil))
        } catch {
            result(FlutterError(code: "UNKNOWN_ERROR", message: error.localizedDescription, details: nil))
        }
    }

    /// The same Keychain service `initialize` gives the native SDK, namespaced by the configured vendor.
    private func secureStore(_ args: [String: Any]) -> KeychainStorageAdapter {
        let vendor = args["vendor"] as? String ?? VendorConstants.vendorPrefix
        return KeychainStorageAdapter(service: "dev.\(vendor).sdk")
    }

    /// An RFC 7636 PKCE pair: a random verifier and its S256 challenge.
    private func generatePkce() throws -> [String: String] {
        var bytes = [UInt8](repeating: 0, count: 64)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else {
            throw ThunderIDError(code: .unknownError, message: "Could not generate a PKCE verifier")
        }
        let verifier = base64URLEncoded(Data(bytes))
        let challenge = base64URLEncoded(Data(SHA256.hash(data: Data(verifier.utf8))))
        return ["verifier": verifier, "challenge": challenge]
    }

    private func base64URLEncoded(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private func queryValue(_ name: String, in url: URL) -> String? {
        URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == name }?.value
    }

    /// Resolves the scheme `ASWebAuthenticationSession` should watch for. `afterSignInUrl` is
    /// optional on `ThunderIDConfig` (Android and the Dart API impose no equivalent requirement),
    /// so prefer the `redirect_uri` query parameter already present on every standard OAuth2
    /// authorization URL, falling back to `afterSignInUrl` only if that's absent.
    private func callbackURLScheme(from redirectUrl: URL) -> String? {
        if let redirectUri = URLComponents(url: redirectUrl, resolvingAgainstBaseURL: false)?
            .queryItems?.first(where: { $0.name == "redirect_uri" })?.value,
           let scheme = URLComponents(string: redirectUri)?.scheme {
            return scheme
        }
        guard let afterSignInUrl = try? client.getConfiguration().afterSignInUrl,
              let scheme = URLComponents(string: afterSignInUrl)?.scheme else {
            return nil
        }
        return scheme
    }

    // MARK: - Builders

    private func buildConfig(from args: [String: Any]) throws -> ThunderIDConfig {
        // Optional: with endpoints.wellKnown set and no baseUrl, the native SDK takes every redirect sign-in
        // endpoint from that discovery document. It validates that at least one of the two is set.
        let baseUrl = args["baseUrl"] as? String
        let validation = (args["tokenValidation"] as? [String: Any]).map { v in
            TokenValidationConfig(
                validate: v["validate"] as? Bool ?? true,
                validateIssuer: v["validateIssuer"] as? Bool ?? true,
                clockTolerance: v["clockTolerance"] as? Int ?? 0
            )
        } ?? TokenValidationConfig()
        let attestationEnabled = args["attestationEnabled"] as? Bool ?? false
        return ThunderIDConfig(
            baseUrl: baseUrl,
            clientId: args["clientId"] as? String,
            scopes: (args["scopes"] as? [String]) ?? ["openid"],
            afterSignInUrl: args["afterSignInUrl"] as? String,
            afterSignOutUrl: args["afterSignOutUrl"] as? String,
            applicationId: args["applicationId"] as? String,
            attestationEnabled: attestationEnabled,
            attestationTokenProvider: attestationEnabled
                ? { try await AppAttestTokenProvider().requestToken() } : nil,
            tokenValidation: validation,
            endpoints: ThunderIDEndpoints(wellKnown: args["wellKnown"] as? String),
            vendor: args["vendor"] as? String ?? VendorConstants.vendorPrefix
        )
    }

    private func buildEmbeddedPayload(from map: [String: Any]) -> EmbeddedSignInPayload {
        EmbeddedSignInPayload(
            flowId: map["flowId"] as? String,
            actionId: map["actionId"] as? String ?? "",
            inputs: (map["inputs"] as? [String: String]) ?? [:],
            challengeToken: map["challengeToken"] as? String
        )
    }

    private func buildFlowRequestConfig(from map: [String: Any]) -> EmbeddedFlowRequestConfig {
        let flowTypeStr = map["flowType"] as? String ?? "AUTHENTICATION"
        let flowType = FlowType(rawValue: flowTypeStr) ?? .authentication
        return EmbeddedFlowRequestConfig(
            applicationId: map["applicationId"] as? String ?? "",
            flowType: flowType
        )
    }

    private func buildTokenExchangeConfig(from map: [String: Any]) -> TokenExchangeRequestConfig {
        TokenExchangeRequestConfig(
            subjectToken: map["subjectToken"] as? String ?? "",
            subjectTokenType: map["subjectTokenType"] as? String ?? "",
            requestedTokenType: map["requestedTokenType"] as? String,
            audience: map["audience"] as? String
        )
    }

    // MARK: - Encoders

    private func buildUpdateMeAgentRequest(from map: [String: Any]) -> UpdateMeAgentRequest {
        UpdateMeAgentRequest(
            attributes: (map["attributes"] as? [String: Any] ?? [:]).mapValues { AnyCodable($0) },
            description: map["description"] as? String,
            grantTypes: map["grantTypes"] as? [String] ?? [],
            redirectUris: map["redirectUris"] as? [String] ?? []
        )
    }

    private func encodeJSON<Value: Encodable>(_ value: Value) throws -> Any {
        try JSONSerialization.jsonObject(with: JSONEncoder().encode(value))
    }

    // Claims are dynamic, so the whole set crosses the channel untouched, with decoded
    // values unwrapped into the types the platform channel codec can encode.
    private func encodeUser(_ user: User) -> [String: Any?] {
        user.claims.mapValues { unwrapClaim($0.value) }
    }

    private func encodeUserProfile(_ profile: UserProfile) -> [String: Any?] {
        [
            "id": profile.id,
            "ouId": profile.ouId,
            "type": profile.type,
            "attributes": profile.attributes.mapValues { unwrapClaim($0.value) },
            "display": profile.display,
            "isReadOnly": profile.isReadOnly,
            // nil means the server does not report verification, which differs from none verified.
            "verifiedAttributes": profile.verifiedAttributes?.mapValues { ["verifiedAt": $0.verifiedAt as Any] }
        ]
    }

    private func encodeAttributeSchema(_ schema: AttributeSchema) -> [String: Any?] {
        [
            "credential": schema.credential,
            "description": schema.description,
            "displayName": schema.displayName,
            "mutability": schema.mutability,
            "readOnly": schema.readOnly,
            "regex": schema.regex,
            "required": schema.required,
            "subAttributes": schema.subAttributes?.map { encodeAttributeSchema($0) },
            "type": schema.type,
            "unique": schema.unique
        ]
    }

    private func unwrapClaim(_ value: Any) -> Any {
        switch value {
        case let codable as AnyCodable:
            return unwrapClaim(codable.value)
        case let dictionary as [String: AnyCodable]:
            return dictionary.mapValues { unwrapClaim($0.value) }
        case let array as [AnyCodable]:
            return array.map { unwrapClaim($0.value) }
        default:
            return value
        }
    }

    private func encodeFlowResponse(_ r: EmbeddedFlowResponse) -> [String: Any?] {
        ["flowId": r.flowId, "flowStatus": flowStatusString(r.flowStatus),
         "stepId": r.stepId, "type": r.type,
         "data": r.data.map { encodeFlowStepData($0) },
         "assertion": r.assertion, "failureReason": r.failureReason,
         "challengeToken": r.challengeToken, "expiresIn": r.expiresIn,
         // The error code goes through with the message, so the Dart side can report a well-formed
         // code for a failed sign-in without ever reading the message.
         "error": r.error.map { error in
             ["code": error.code as Any,
              "message": error.message.map {
                  ["key": $0.key as Any, "defaultValue": $0.defaultValue as Any, "params": $0.params as Any]
              } as Any]
         }]
    }

    private func encodeFlowStepData(_ d: FlowStepData) -> [String: Any] {
        var result: [String: Any] = [:]
        if let inputs = d.inputs {
            result["inputs"] = inputs.map { ["name": $0.name, "type": $0.type as Any, "required": $0.required as Any] }
        }
        if let actions = d.actions {
            result["actions"] = actions.map {
                [
                    "id": $0.id,
                    "ref": $0.ref as Any,
                    "nextNode": $0.nextNode as Any,
                    "label": $0.label as Any,
                    "eventType": $0.eventType as Any,
                    "type": $0.type as Any,
                    "variant": $0.variant as Any,
                    "icon": $0.icon as Any,
                ]
            }
        }
        if let meta = d.meta {
            result["meta"] = encodeFlowMeta(meta)
        }
        result["redirectURL"] = d.redirectURL as Any
        if let additionalData = d.additionalData {
            result["additionalData"] = additionalData.mapValues { $0.value }
        }
        return result
    }

    private func encodeFlowMeta(_ meta: FlowMeta) -> [String: Any] {
        var result: [String: Any] = [:]
        if let components = meta.components {
            result["components"] = components.map { encodeFlowComponent($0) }
        }
        return result
    }

    private func encodeFlowComponent(_ c: FlowComponent) -> [String: Any] {
        var result: [String: Any] = [
            "id": c.id as Any,
            "ref": c.ref as Any,
            "type": c.type as Any,
            "category": c.category as Any,
            "label": c.label as Any,
            "placeholder": c.placeholder as Any,
            "variant": c.variant as Any,
            "eventType": c.eventType as Any,
            "align": c.align as Any,
            "icon": c.icon as Any,
            "source": c.source as Any,
        ]
        if let components = c.components {
            result["components"] = components.map { encodeFlowComponent($0) }
        }
        return result
    }

    private func flowStatusString(_ status: FlowStatus) -> String {
        switch status {
        case .promptOnly:
            return "PROMPT_ONLY"
        case .complete:
            return "COMPLETE"
        case .error:
            return "ERROR"
        }
    }

    private func encodeTokenResponse(_ r: TokenResponse) -> [String: Any?] {
        ["accessToken": r.accessToken, "tokenType": r.tokenType,
         "expiresIn": r.expiresIn, "refreshToken": r.refreshToken,
         "idToken": r.idToken, "scope": r.scope]
    }
}
