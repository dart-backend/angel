import 'dart:async';
import 'dart:io' show Cookie, SameSite;

import 'package:angel3_auth/angel3_auth.dart';
import 'package:angel3_framework/angel3_framework.dart';
import 'package:http_parser/http_parser.dart';
import 'package:logging/logging.dart';

import 'assertion.dart';
import 'authn_request.dart';
import 'exception.dart';
import 'logout.dart';
import 'options.dart';
import 'response_validator.dart';
import 'store.dart';

/// Finds or creates the user of a checked [Saml2Assertion], or returns `null`
/// to refuse them.
typedef Saml2Verifier<User> = FutureOr<User?> Function(
  Saml2Assertion assertion,
  RequestContext req,
  ResponseContext res,
);

/// Ends the user's sessions here that the IdP's [request] names, as it logs
/// them out of every application: by its `subject`, and its
/// `sessionIndexes`, if any. Throw to tell the IdP it failed.
typedef Saml2LogoutRequestHandler = FutureOr<void> Function(
  Saml2LogoutRequest request,
  RequestContext req,
  ResponseContext res,
);

/// Answers the user's browser once the IdP has logged them out, as with a
/// redirect to [relayState], the path given to `logoutUrl`.
typedef Saml2LoggedOutHandler = FutureOr<void> Function(
  String? relayState,
  RequestContext req,
  ResponseContext res,
);

/// Signs users in with SAML 2.0 single sign-on, as a service provider: an
/// [AuthStrategy] for [AngelAuth].
///
/// Use it on two routes:
///
/// * a `GET` route, which sends the user to the IdP to sign in. A
///   `RelayState` query parameter, a path on this site, is where they were
///   going: it comes back in [Saml2Assertion.relayState];
/// * the ACS route, [Saml2Options.acsUrl], a `POST` route that receives the
///   IdP's response and passes its user to [verifier].
///
/// [metadataHandler] serves this application's metadata for the IdP.
///
/// For single logout, set [Saml2Options.sloUrl], and route it, as a `GET`
/// and a `POST`, to [logoutHandler]:
///
/// * to log a user out of the IdP, and of its other applications, end their
///   session here, then send them to [logoutUrl], with the
///   [Saml2Assertion.subject] they signed in with. The IdP's answer comes
///   back to [logoutHandler], which calls [onLoggedOut], or redirects to the
///   `relayState`;
/// * when the user logs out at the IdP, or at another of its applications,
///   the IdP sends a logout request to [logoutHandler], which calls
///   [onLogoutRequest] to end their sessions here, and answers the IdP.
///
/// A refused response is logged, with the reason, and passed to [onError] if
/// it is set; [AngelAuth] then answers as for any failed login, with
/// `failureRedirect` or a 401.
class Saml2Strategy<User> extends AuthStrategy<User> {
  /// This application, and the identity provider it trusts.
  final Saml2Options options;

  /// Finds the user of an assertion, or returns `null` to refuse it.
  final Saml2Verifier<User> verifier;

  /// Remembers the assertions that were used, so that each is accepted once.
  final Saml2Store store;

  /// Called with a refused response, as to show an error page.
  final FutureOr<void> Function(
    Saml2Exception error,
    RequestContext req,
    ResponseContext res,
  )?
  onError;

  /// Ends the sessions that the IdP's logout request names. Without it, the
  /// IdP is told that logout failed here.
  final Saml2LogoutRequestHandler? onLogoutRequest;

  /// Answers the browser once the IdP has logged the user out. Without it,
  /// [logoutHandler] redirects to the `relayState` of [logoutUrl], or `/`.
  final Saml2LoggedOutHandler? onLoggedOut;

  final DateTime Function() _now;
  final ResponseValidator _validator;
  final LogoutValidator _logoutValidator;
  final _log = Logger('angel3_auth_saml2');

  /// [store] defaults to a [MemorySaml2Store], and [clock], the time of
  /// day, to [DateTime.now].
  factory Saml2Strategy(
    Saml2Options options,
    Saml2Verifier<User> verifier, {
    Saml2Store? store,
    FutureOr<void> Function(Saml2Exception, RequestContext, ResponseContext)?
    onError,
    Saml2LogoutRequestHandler? onLogoutRequest,
    Saml2LoggedOutHandler? onLoggedOut,
    DateTime Function()? clock,
  }) {
    final now = clock ?? DateTime.now;
    return Saml2Strategy._(
      options,
      verifier,
      store ?? MemorySaml2Store(clock: now),
      onError,
      onLogoutRequest,
      onLoggedOut,
      now,
    );
  }

  Saml2Strategy._(
    this.options,
    this.verifier,
    this.store,
    this.onError,
    this.onLogoutRequest,
    this.onLoggedOut,
    this._now,
  ) : _validator = ResponseValidator(options, store, clock: _now),
      _logoutValidator = LogoutValidator(options, store, clock: _now) {
    if (options.idp.wantAuthnRequestsSigned && !options.signRequests) {
      _log.warning(
        'The IdP wants signed requests: set Saml2Options.signRequests.',
      );
    }
  }

  @override
  Future<User?> authenticate(
    RequestContext req,
    ResponseContext res, [
    AngelAuthOptions<User>? authOptions,
  ]) async {
    if (req.method == 'POST') {
      await req.parseBody();
      final samlResponse = req.bodyAsMap['SAMLResponse'];
      if (samlResponse is String) {
        return _consume(samlResponse, req, res);
      }
    }

    final relayState = safeRelayState(req.queryParameters['RelayState']);
    await res.redirect(loginUrl(res, relayState: relayState));
    return null;
  }

  /// The IdP's sign-in URL with a new request.
  ///
  /// The request is kept in a cookie of the browser, set on [res], for
  /// [Saml2Options.requestLifetime]: the IdP's response is accepted only from
  /// the browser that started the login, and nothing is stored on the server.
  Uri loginUrl(ResponseContext res, {String? relayState}) {
    final request = AuthnRequest(options, issueInstant: _now());
    res.cookies.add(
      _requestCookie(request.id, '1')
        ..maxAge = options.requestLifetime.inSeconds,
    );
    return request.redirectUrl(relayState: safeRelayState(relayState));
  }

  Future<User?> _consume(
    String samlResponse,
    RequestContext req,
    ResponseContext res,
  ) async {
    try {
      final assertion = await _validator.validate(
        samlResponse,
        requestIds: _requestIds(req),
      );
      final inResponseTo = assertion.inResponseTo;
      if (inResponseTo != null) {
        // Answered: the browser no longer waits for it.
        res.cookies.add(_requestCookie(inResponseTo, '')..maxAge = 0);
      }
      final relayState = safeRelayState(req.bodyAsMap['RelayState']);
      return await verifier(assertion.withRelayState(relayState), req, res);
    } on Saml2Exception catch (e) {
      _log.warning('Refused a SAML response: ${e.message}');
      await onError?.call(e, req, res);
      return null;
    }
  }

  /// The IdP's logout URL with a new `<LogoutRequest>` for [subject], the
  /// [Saml2Assertion.subject] the user signed in with: send the user there
  /// once their session here has ended. The IdP ends theirs, and those at
  /// its other applications, and sends them back to [logoutHandler].
  ///
  /// As with [loginUrl], the request is kept in a cookie of the browser, set
  /// on [res], so that the IdP's response is accepted only from it.
  Uri logoutUrl(
    ResponseContext res,
    Saml2Subject subject, {
    String? relayState,
  }) {
    if (options.sloUrl == null || options.idp.sloUrl == null) {
      throw StateError(
        'Single logout needs Saml2Options.sloUrl and the IdP\'s sloUrl.',
      );
    }
    final request = LogoutRequest(options, subject, issueInstant: _now());
    res.cookies.add(
      _requestCookie(request.id, '1')
        ..maxAge = options.requestLifetime.inSeconds,
    );
    return request.redirectUrl(relayState: safeRelayState(relayState));
  }

  /// Serves [Saml2Options.sloUrl], as a `GET` (HTTP-Redirect binding) and a
  /// `POST` (HTTP-POST binding): the IdP's response to [logoutUrl], and its
  /// requests to log a user out, as when they log out at the IdP.
  ///
  /// A message that is refused is logged, passed to [onError], and answered
  /// with a 400, unless [onError] answered.
  Future<bool> logoutHandler(RequestContext req, ResponseContext res) async {
    LogoutMessage? message(String parameter) {
      if (req.method == 'POST') {
        final value = req.bodyAsMap[parameter];
        final relayState = req.bodyAsMap['RelayState'];
        return value is String
            ? LogoutMessage.post(
                value,
                relayState: relayState is String ? relayState : null,
              )
            : null;
      }
      final query = req.uri?.query ?? '';
      return RegExp('(^|&)$parameter=').hasMatch(query)
          ? LogoutMessage.redirect(query)
          : null;
    }

    if (req.method == 'POST') await req.parseBody();
    try {
      final response = message('SAMLResponse');
      if (response != null) {
        final answered = _logoutValidator.validateResponse(
          response,
          requestIds: _requestIds(req),
        );
        res.cookies.add(_requestCookie(answered, '')..maxAge = 0);
        final relayState = safeRelayState(
          response.postedRelayState ?? req.queryParameters['RelayState'],
        );
        final done = onLoggedOut;
        if (done != null) {
          await done(relayState, req, res);
        } else {
          await res.redirect(relayState ?? '/');
        }
        return false;
      }

      final request = message('SAMLRequest');
      if (request == null) {
        throw Saml2Exception('The request has no SAMLRequest or SAMLResponse.');
      }
      final logout = await _logoutValidator.validateRequest(request);
      var status = LogoutStatus.success;
      final handler = onLogoutRequest;
      if (handler == null) {
        _log.warning(
          'The IdP asked to log ${logout.subject.nameId} out, and no '
          'onLogoutRequest ends their sessions.',
        );
        status = LogoutStatus.responder;
      } else {
        try {
          await handler(logout, req, res);
        } catch (e, st) {
          _log.warning('onLogoutRequest failed', e, st);
          status = LogoutStatus.responder;
        }
      }
      if (options.idp.sloUrl == null && options.idp.sloResponseUrl == null) {
        res.write(status == LogoutStatus.success ? 'Logged out.' : 'Failed.');
        return false;
      }
      final relayState = logout.relayState;
      await res.redirect(
        LogoutResponse(
          options,
          inResponseTo: logout.id,
          status: status,
          issueInstant: _now(),
        ).redirectUrl(
          relayState:
              relayState != null &&
                  relayState.length <= 80 &&
                  !relayState.contains(RegExp(r'[\x00-\x1f]'))
              ? relayState
              : null,
        ),
      );
      return false;
    } on Saml2Exception catch (e) {
      _log.warning('Refused a SAML logout message: ${e.message}');
      await onError?.call(e, req, res);
      if (res.isOpen) {
        throw AngelHttpException.badRequest(message: 'Logout failed.');
      }
      return false;
    }
  }

  /// The prefix of the names of the cookies that keep the requests. Over
  /// HTTPS, `__Host-` stops another site of the domain, as a subdomain, from
  /// setting one, which would let it post its own response again.
  String get _cookiePrefix => _secure ? '__Host-saml2-' : 'saml2-';

  bool get _secure => options.acsUrl.scheme == 'https';

  /// The cookie of the request [id]. It is sent with the IdP's `POST`, which
  /// comes from another site: over HTTPS it is `SameSite=None`, which
  /// browsers allow only on secure cookies. Over HTTP, as in development, it
  /// has no `SameSite`, which browsers treat as `Lax`.
  Cookie _requestCookie(String id, String value) {
    final cookie = Cookie('$_cookiePrefix$id', value)
      ..httpOnly = true
      ..path = '/';
    if (_secure) {
      cookie
        ..secure = true
        ..sameSite = SameSite.none;
    }
    return cookie;
  }

  /// The requests that the browser of [req] waits for, from its cookies.
  Set<String> _requestIds(RequestContext req) => {
    for (final cookie in req.cookies)
      if (cookie.name.startsWith(_cookiePrefix))
        cookie.name.substring(_cookiePrefix.length),
  };

  /// Serves [Saml2Options.spMetadata].
  FutureOr<bool> metadataHandler(RequestContext req, ResponseContext res) {
    res
      ..contentType = MediaType('application', 'samlmetadata+xml')
      ..write(options.spMetadata());
    return false;
  }

  /// [value], if it is a path on this site; otherwise `null`. A `RelayState`
  /// is at most 80 bytes.
  static String? safeRelayState(Object? value) {
    if (value is! String ||
        value.isEmpty ||
        value.length > 80 ||
        !value.startsWith('/') ||
        value.startsWith('//') ||
        value.contains('\\') ||
        value.contains(RegExp(r'[\x00-\x1f]'))) {
      return null;
    }
    return value;
  }
}
