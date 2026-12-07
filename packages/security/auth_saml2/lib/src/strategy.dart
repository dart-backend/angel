import 'dart:async';

import 'package:angel3_auth/angel3_auth.dart';
import 'package:angel3_framework/angel3_framework.dart';
import 'package:http_parser/http_parser.dart';
import 'package:logging/logging.dart';

import 'assertion.dart';
import 'authn_request.dart';
import 'exception.dart';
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
/// A refused response is logged, with the reason, and passed to [onError] if
/// it is set; [AngelAuth] then answers as for any failed login, with
/// `failureRedirect` or a 401.
class Saml2Strategy<User> extends AuthStrategy<User> {
  final Saml2Options options;
  final Saml2Verifier<User> verifier;
  final Saml2Store store;

  /// Called with a refused response, as to show an error page.
  final FutureOr<void> Function(
    Saml2Exception error,
    RequestContext req,
    ResponseContext res,
  )?
  onError;

  final DateTime Function() _now;
  final ResponseValidator _validator;
  final _log = Logger('angel3_auth_saml2');

  /// [store] defaults to a [MemorySaml2Store], and [clock], the time of
  /// day, to [DateTime.now].
  factory Saml2Strategy(
    Saml2Options options,
    Saml2Verifier<User> verifier, {
    Saml2Store? store,
    FutureOr<void> Function(Saml2Exception, RequestContext, ResponseContext)?
    onError,
    DateTime Function()? clock,
  }) {
    final now = clock ?? DateTime.now;
    return Saml2Strategy._(
      options,
      verifier,
      store ?? MemorySaml2Store(clock: now),
      onError,
      now,
    );
  }

  Saml2Strategy._(
    this.options,
    this.verifier,
    this.store,
    this.onError,
    this._now,
  ) : _validator = ResponseValidator(options, store, clock: _now);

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
    await res.redirect(await loginUrl(relayState: relayState));
    return null;
  }

  /// The IdP's sign-in URL with a new request, which is remembered for
  /// [Saml2Options.requestLifetime].
  Future<Uri> loginUrl({String? relayState}) async {
    final request = AuthnRequest(options, issueInstant: _now());
    await store.saveRequest(request.id, _now().add(options.requestLifetime));
    return request.redirectUrl(relayState: safeRelayState(relayState));
  }

  Future<User?> _consume(
    String samlResponse,
    RequestContext req,
    ResponseContext res,
  ) async {
    try {
      final assertion = await _validator.validate(samlResponse);
      final relayState = safeRelayState(req.bodyAsMap['RelayState']);
      return await verifier(assertion.withRelayState(relayState), req, res);
    } on Saml2Exception catch (e) {
      _log.warning('Refused a SAML response: ${e.message}');
      await onError?.call(e, req, res);
      return null;
    }
  }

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
