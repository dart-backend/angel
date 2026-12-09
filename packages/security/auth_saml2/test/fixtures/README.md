Keys and certificates for the tests only, made with:

```bash
openssl req -x509 -newkey rsa:2048 -nodes -keyout idp.key -out idp.crt -days 36500 -subj "/CN=idp.test"
openssl req -x509 -newkey rsa:2048 -nodes -keyout attacker.key -out attacker.crt -days 36500 -subj "/CN=attacker.test"
openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -keyout idp_ec.key -out idp_ec.crt -days 36500 -subj "/CN=idp-ec.test"
openssl req -x509 -newkey rsa:2048 -nodes -keyout sp.key -out sp.crt -days 36500 -subj "/CN=sp.test"
openssl pkey -in sp.key -traditional -out sp_pkcs1.key
```

They sign the test responses, and `sp.key` (`sp_pkcs1.key` is the same key
in PKCS#1) is the SP's, which signs requests and decrypts the encrypted
assertions: never use them anywhere else.

The `.key` files are left out of the published package, by `.pubignore`, as
pub refuses to publish private keys: the tests run from the repository.

`keycloak_metadata.xml` and `keycloak_response.xml` come from Keycloak 26.4,
run locally in Podman for the test (realm `saml-test`, user `alice`, a SAML
client for `https://sp.example.com/saml` that signs the response and the
assertion with RSA-SHA256). The response answers an `AuthnRequest` of this
package. Its realm and key no longer exist.

`simplesamlphp_metadata.xml` and `simplesamlphp_response.xml` come from
SimpleSAMLphp 1.19.9, the `kenchan0130/simplesamlphp` image run locally in
Podman for the test, as it comes (user `user1`, an SP of
`https://localhost:8443/saml`). Its signing key is the image's, public, and its
certificate expired in 2020. The response answers an `AuthnRequest` of this
package.

`keycloak_encrypted_response.xml` and `keycloak_slo_metadata.xml` come from
the same Keycloak 26.4, with a realm made again for the test (a client for
`https://localhost:8443/saml` that requires signed requests, encrypts the
assertion for `sp.crt` and has single logout URLs). The response answers a
signed `AuthnRequest` of this package. Its realm and key no longer exist.

`simplesamlphp_encrypted_response.xml` comes from the same SimpleSAMLphp, with
the SP's metadata asking for encrypted assertions, for `sp.crt`, and signed
requests and logout messages. The response answers a signed `AuthnRequest` of
this package.
