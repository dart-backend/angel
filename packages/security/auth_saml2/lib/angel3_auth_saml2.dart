/// SAML 2.0 single sign-on for Angel3, as a service provider (SP).
library;

export 'src/assertion.dart';
export 'src/authn_request.dart' show AuthnRequest;
export 'src/constants.dart'
    show
        Saml2Namespaces,
        Saml2Bindings,
        NameIdFormats,
        SignatureAlgorithms,
        DigestAlgorithms,
        EncryptionAlgorithms;
export 'src/credentials.dart';
export 'src/exception.dart';
export 'src/identity_provider.dart';
export 'src/logout.dart';
export 'src/options.dart';
export 'src/response_validator.dart';
export 'src/store.dart';
export 'src/strategy.dart';
