import 'dart:io';

import 'package:angel3_auth/angel3_auth.dart';
import 'package:angel3_auth_saml2/angel3_auth_saml2.dart';
import 'package:angel3_framework/angel3_framework.dart';
import 'package:angel3_framework/http.dart';
import 'package:logging/logging.dart';

/// Signs users in with a SAML 2.0 IdP.
///
/// Register this application at the IdP with the metadata it serves at
/// `/auth/saml/metadata`, download the IdP's metadata to `idp-metadata.xml`,
/// and run it behind HTTPS at `https://sp.example.com`.
void main() async {
  Logger.root.onRecord.listen(print);

  final app = Angel();
  final auth = AngelAuth<String>(
    // So that JWTs stay valid across restarts; by default, a random key of
    // each run.
    jwtKey: Platform.environment['JWT_KEY'],
    serializer: (user) => user,
    deserializer: (id) => id.toString(),
  );
  await app.configure(auth.configureServer);

  final saml = Saml2Strategy<String>(
    Saml2Options(
      spEntityId: 'https://sp.example.com/saml',
      acsUrl: Uri.parse('https://sp.example.com/auth/saml/acs'),
      idp: IdentityProvider.fromMetadata(
        await File('idp-metadata.xml').readAsString(),
      ),
      nameIdFormat: NameIdFormats.emailAddress,
    ),
    // Find or create the user. Here, the user is their email address.
    (assertion, req, res) => assertion.attribute('email') ?? assertion.nameId,
  );
  auth.strategies['saml'] = saml;

  app.get('/auth/saml/metadata', saml.metadataHandler);
  app.get('/auth/saml', auth.authenticate('saml'));
  app.post(
    '/auth/saml/acs',
    auth.authenticate(
      'saml',
      AngelAuthOptions(successRedirect: '/', failureRedirect: '/login-failed'),
    ),
  );
  app.get('/', (req, res) => 'Hello, ${req.container?.make<String>()}');
  app.get('/login-failed', (req, res) => 'Could not sign you in.');

  final http = AngelHttp(app);
  await http.startServer('127.0.0.1', 3000);
  print('Listening at ${http.uri}');
}
