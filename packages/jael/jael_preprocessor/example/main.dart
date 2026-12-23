import 'package:belatuk_code_buffer/belatuk_code_buffer.dart';
import 'package:belatuk_symbol_table/belatuk_symbol_table.dart';
import 'package:file/memory.dart';
import 'package:jael3/jael3.dart' as jael;
import 'package:jael3_preprocessor/jael3_preprocessor.dart' as jael;

/// Resolves a template that extends a layout, then renders the result.
void main() async {
  // `package:file` can also read real files, with `LocalFileSystem`.
  var views = MemoryFileSystem().directory('views')..createSync();

  views.childFile('layout.jael').writeAsStringSync('''
<html>
  <body>
    <block name="content">Nothing here.</block>
  </body>
</html>
''');

  var page = views.childFile('page.jael')
    ..writeAsStringSync('''
<extend src="layout.jael">
  <block name="content">
    <h1>Hello, {{ name }}!</h1>
  </block>
</extend>
''');

  var document = jael.parseDocument(
    await page.readAsString(),
    sourceUrl: page.path,
  );

  var resolved = await jael.resolve(
    document!,
    views,
    patch: [
      // A patcher may change the document, or return another.
      (document, directory, onError) {
        print('Root element: <${document?.root.tagName.name}>');
        return document;
      },
    ],
  );

  var output = CodeBuffer();
  const jael.Renderer().render(
    resolved!,
    output,
    SymbolTable(values: {'name': 'world'}),
  );
  print(output);
}
