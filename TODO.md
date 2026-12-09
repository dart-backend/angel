# TODO

* [ORM] Improve HTTP and ORM performance
* [ORM] Add cache support in ORM (using Redis)
* [ORM] Custom column name is not working, i.e. `@Column(name: "randomNumber")`: the generator ignores `name`, and the column keeps the field's name, as `publisher` for `@Column(name: "pub")` in `orm_postgres/test/models/book.dart`
* [Auth SAML2] Test with Okta, Microsoft Entra ID and ADFS, as with Keycloak and SimpleSAMLphp
* [Auth SAML2] Remove the `_standalone` copy in `signature.dart` once `xml_crypto` takes a signature's ancestor namespaces from its own `<SignedInfo>`, not the document's first (to report to rikulo/xml-crypto)
