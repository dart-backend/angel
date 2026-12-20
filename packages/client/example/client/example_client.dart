import 'package:angel3_client/io.dart' as c;

/// Signs in to the server of `example/example1.dart`, which must be running.
void main() async {
  c.Angel client = c.Rest('http://127.0.0.1:3000');

  const Map<String, String> user = {'username': 'foo', 'password': 'bar'};

  var localAuth = await client.authenticate(type: 'local', credentials: user);
  print('JWT: ${localAuth.token}');
  print('Data: ${localAuth.data}');

  await client.close();
}
