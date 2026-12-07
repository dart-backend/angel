Keys and certificates for the tests only, made with:

```bash
openssl req -x509 -newkey rsa:2048 -nodes -keyout idp.key -out idp.crt -days 36500 -subj "/CN=idp.test"
openssl req -x509 -newkey rsa:2048 -nodes -keyout attacker.key -out attacker.crt -days 36500 -subj "/CN=attacker.test"
openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -keyout idp_ec.key -out idp_ec.crt -days 36500 -subj "/CN=idp-ec.test"
```

They sign the test responses: never use them anywhere else.
