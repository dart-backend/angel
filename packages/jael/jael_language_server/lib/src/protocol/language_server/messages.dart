/// A request to the editor to make an edit.
class ApplyWorkspaceEditParams {
  ApplyWorkspaceEditParams._(this.edit, this.label);

  /// Creates an [ApplyWorkspaceEditParams] with the values that [init] sets.
  factory ApplyWorkspaceEditParams(
    void Function(ApplyWorkspaceEditParams$Builder) init,
  ) {
    final b = ApplyWorkspaceEditParams$Builder._();
    init(b);
    return ApplyWorkspaceEditParams._(b.edit, b.label);
  }

  /// Reads an [ApplyWorkspaceEditParams] from the JSON of a message.
  factory ApplyWorkspaceEditParams.fromJson(Map params) =>
      ApplyWorkspaceEditParams._(
        params.containsKey('edit') && params['edit'] != null
            ? WorkspaceEdit.fromJson((params['edit'] as Map))
            : null,
        params.containsKey('label') && params['label'] != null
            ? (params['label'] as String?)
            : null,
      );

  /// The edit to make.
  final WorkspaceEdit? edit;

  /// The label that the editor shows.
  final String? label;

  /// The JSON of a message.
  Map toJson() => {'edit': edit?.toJson(), 'label': label};
  @override
  int get hashCode {
    var hash = 711903695;
    hash = _hashCombine(hash, _deepHashCode(edit));
    hash = _hashCombine(hash, _deepHashCode(label));
    return _hashComplete(hash);
  }

  @override
  bool operator ==(Object other) =>
      other is ApplyWorkspaceEditParams &&
      edit == other.edit &&
      label == other.label;
}

/// Builds an [ApplyWorkspaceEditParams].
class ApplyWorkspaceEditParams$Builder {
  ApplyWorkspaceEditParams$Builder._();

  /// The value for [ApplyWorkspaceEditParams.edit].
  WorkspaceEdit? edit;

  /// The value for [ApplyWorkspaceEditParams.label].
  String? label;
}

/// What the editor supports.
class ClientCapabilities {
  ClientCapabilities._(this.textDocument, this.workspace);

  /// Creates a [ClientCapabilities] with the values that [init] sets.
  factory ClientCapabilities(void Function(ClientCapabilities$Builder) init) {
    final b = ClientCapabilities$Builder._();
    init(b);
    return ClientCapabilities._(b.textDocument, b.workspace);
  }

  /// Reads a [ClientCapabilities] from the JSON of a message.
  factory ClientCapabilities.fromJson(Map params) => ClientCapabilities._(
    params.containsKey('textDocument') && params['textDocument'] != null
        ? TextDocumentClientCapabilities.fromJson(
            (params['textDocument'] as Map),
          )
        : null,
    params.containsKey('workspace') && params['workspace'] != null
        ? WorkspaceClientCapabilities.fromJson((params['workspace'] as Map))
        : null,
  );

  /// What the editor supports for documents.
  final TextDocumentClientCapabilities? textDocument;

  /// What the editor supports for the workspace.
  final WorkspaceClientCapabilities? workspace;

  /// The JSON of a message.
  Map toJson() => {
    'textDocument': textDocument?.toJson(),
    'workspace': workspace?.toJson(),
  };
  @override
  int get hashCode {
    var hash = 410602613;
    hash = _hashCombine(hash, _deepHashCode(textDocument));
    hash = _hashCombine(hash, _deepHashCode(workspace));
    return _hashComplete(hash);
  }

  @override
  bool operator ==(Object other) =>
      other is ClientCapabilities &&
      textDocument == other.textDocument &&
      workspace == other.workspace;
}

/// Builds a [ClientCapabilities].
class ClientCapabilities$Builder {
  ClientCapabilities$Builder._();

  /// The value for [ClientCapabilities.textDocument].
  TextDocumentClientCapabilities? textDocument;

  /// The value for [ClientCapabilities.workspace].
  WorkspaceClientCapabilities? workspace;
}

/// A change that the editor can offer, such as a quick fix.
class CodeAction {
  CodeAction._(
    this.command,
    this.diagnostics,
    this.edit,
    this.kind,
    this.title,
  );

  /// Creates a [CodeAction] with the values that [init] sets.
  factory CodeAction(void Function(CodeAction$Builder) init) {
    final b = CodeAction$Builder._();
    init(b);
    return CodeAction._(b.command, b.diagnostics, b.edit, b.kind, b.title);
  }

  /// Reads a [CodeAction] from the JSON of a message.
  factory CodeAction.fromJson(Map params) => CodeAction._(
    params.containsKey('command') && params['command'] != null
        ? Command.fromJson((params['command'] as Map))
        : null,
    params.containsKey('diagnostics') && params['diagnostics'] != null
        ? (params['diagnostics'] as List)
              .map((v) => Diagnostic.fromJson((v as Map)))
              .toList()
        : null,
    params.containsKey('edit') && params['edit'] != null
        ? WorkspaceEdit.fromJson((params['edit'] as Map))
        : null,
    params.containsKey('kind') && params['kind'] != null
        ? (params['kind'] as String?)
        : null,
    params.containsKey('title') && params['title'] != null
        ? (params['title'] as String?)
        : null,
  );

  /// The command to run after the [edit].
  final Command? command;

  /// The problems that the action solves.
  final List<Diagnostic>? diagnostics;

  /// The changes to make.
  final WorkspaceEdit? edit;

  /// The kind of action, such as `quickfix`.
  final String? kind;

  /// The text that the editor shows.
  final String? title;

  /// The JSON of a message.
  Map toJson() => {
    'command': command?.toJson(),
    'diagnostics': diagnostics?.map((v) => v.toJson()).toList(),
    'edit': edit?.toJson(),
    'kind': kind,
    'title': title,
  };
  @override
  int get hashCode {
    var hash = 817881006;
    hash = _hashCombine(hash, _deepHashCode(command));
    hash = _hashCombine(hash, _deepHashCode(diagnostics));
    hash = _hashCombine(hash, _deepHashCode(edit));
    hash = _hashCombine(hash, _deepHashCode(kind));
    hash = _hashCombine(hash, _deepHashCode(title));
    return _hashComplete(hash);
  }

  @override
  bool operator ==(Object other) =>
      other is CodeAction &&
      command == other.command &&
      _deepEquals(diagnostics, other.diagnostics) &&
      edit == other.edit &&
      kind == other.kind &&
      title == other.title;
}

/// Builds a [CodeAction].
class CodeAction$Builder {
  CodeAction$Builder._();

  /// The value for [CodeAction.command].
  Command? command;

  /// The value for [CodeAction.diagnostics].
  List<Diagnostic>? diagnostics;

  /// The value for [CodeAction.edit].
  WorkspaceEdit? edit;

  /// The value for [CodeAction.kind].
  String? kind;

  /// The value for [CodeAction.title].
  String? title;
}

/// What the editor supports of code actions.
class CodeActionCapabilities {
  CodeActionCapabilities._(
    this.codeActionLiteralSupport,
    this.dynamicRegistration,
  );

  /// Creates a [CodeActionCapabilities] with the values that [init] sets.
  factory CodeActionCapabilities(
    void Function(CodeActionCapabilities$Builder) init,
  ) {
    final b = CodeActionCapabilities$Builder._();
    init(b);
    return CodeActionCapabilities._(
      b.codeActionLiteralSupport,
      b.dynamicRegistration,
    );
  }

  /// Reads a [CodeActionCapabilities] from the JSON of a message.
  factory CodeActionCapabilities.fromJson(Map params) =>
      CodeActionCapabilities._(
        params.containsKey('codeActionLiteralSupport') &&
                params['codeActionLiteralSupport'] != null
            ? CodeActionLiteralSupport.fromJson(
                (params['codeActionLiteralSupport'] as Map),
              )
            : null,
        params.containsKey('dynamicRegistration') &&
                params['dynamicRegistration'] != null
            ? (params['dynamicRegistration'] as bool?)
            : null,
      );

  /// The support for [CodeAction]s, or `null` for only [Command]s.
  final CodeActionLiteralSupport? codeActionLiteralSupport;

  /// Whether the feature can be registered after the start.
  final bool? dynamicRegistration;

  /// The JSON of a message.
  Map toJson() => {
    'codeActionLiteralSupport': codeActionLiteralSupport?.toJson(),
    'dynamicRegistration': dynamicRegistration,
  };
  @override
  int get hashCode {
    var hash = 857718763;
    hash = _hashCombine(hash, _deepHashCode(codeActionLiteralSupport));
    hash = _hashCombine(hash, _deepHashCode(dynamicRegistration));
    return _hashComplete(hash);
  }

  @override
  bool operator ==(Object other) =>
      other is CodeActionCapabilities &&
      codeActionLiteralSupport == other.codeActionLiteralSupport &&
      dynamicRegistration == other.dynamicRegistration;
}

/// Builds a [CodeActionCapabilities].
class CodeActionCapabilities$Builder {
  CodeActionCapabilities$Builder._();

  /// The value for [CodeActionCapabilities.codeActionLiteralSupport].
  CodeActionLiteralSupport? codeActionLiteralSupport;

  /// The value for [CodeActionCapabilities.dynamicRegistration].
  bool? dynamicRegistration;
}

/// What a request for code actions is about.
class CodeActionContext {
  CodeActionContext._(this.diagnostics);

  /// Creates a [CodeActionContext] with the values that [init] sets.
  factory CodeActionContext(void Function(CodeActionContext$Builder) init) {
    final b = CodeActionContext$Builder._();
    init(b);
    return CodeActionContext._(b.diagnostics);
  }

  /// Reads a [CodeActionContext] from the JSON of a message.
  factory CodeActionContext.fromJson(Map params) => CodeActionContext._(
    params.containsKey('diagnostics') && params['diagnostics'] != null
        ? (params['diagnostics'] as List)
              .map((v) => Diagnostic.fromJson((v as Map)))
              .toList()
        : null,
  );

  /// The problems it is about.
  final List<Diagnostic>? diagnostics;

  /// The JSON of a message.
  Map toJson() => {'diagnostics': diagnostics?.map((v) => v.toJson()).toList()};
  @override
  int get hashCode {
    var hash = 698635161;
    hash = _hashCombine(hash, _deepHashCode(diagnostics));
    return _hashComplete(hash);
  }

  @override
  bool operator ==(Object other) =>
      other is CodeActionContext && _deepEquals(diagnostics, other.diagnostics);
}

/// Builds a [CodeActionContext].
class CodeActionContext$Builder {
  CodeActionContext$Builder._();

  /// The value for [CodeActionContext.diagnostics].
  List<Diagnostic>? diagnostics;
}

/// The kinds of code actions that the editor knows.
class CodeActionKinds {
  CodeActionKinds._(this.valueSet);

  /// Creates a [CodeActionKinds] with the values that [init] sets.
  factory CodeActionKinds(void Function(CodeActionKinds$Builder) init) {
    final b = CodeActionKinds$Builder._();
    init(b);
    return CodeActionKinds._(b.valueSet);
  }

  /// Reads a [CodeActionKinds] from the JSON of a message.
  factory CodeActionKinds.fromJson(Map params) => CodeActionKinds._(
    params.containsKey('valueSet') && params['valueSet'] != null
        ? (params['valueSet'] as List).cast<String>()
        : null,
  );

  /// The kinds, such as `quickfix`.
  final List<String>? valueSet;

  /// The JSON of a message.
  Map toJson() => {'valueSet': valueSet};
  @override
  int get hashCode {
    var hash = 274472753;
    hash = _hashCombine(hash, _deepHashCode(valueSet));
    return _hashComplete(hash);
  }

  @override
  bool operator ==(Object other) =>
      other is CodeActionKinds && _deepEquals(valueSet, other.valueSet);
}

/// Builds a [CodeActionKinds].
class CodeActionKinds$Builder {
  CodeActionKinds$Builder._();

  /// The value for [CodeActionKinds.valueSet].
  List<String>? valueSet;
}

/// The support of the editor for [CodeAction]s as an answer, not only
/// [Command]s.
class CodeActionLiteralSupport {
  CodeActionLiteralSupport._(this.codeActionKind);

  /// Creates a [CodeActionLiteralSupport] with the values that [init] sets.
  factory CodeActionLiteralSupport(
    void Function(CodeActionLiteralSupport$Builder) init,
  ) {
    final b = CodeActionLiteralSupport$Builder._();
    init(b);
    return CodeActionLiteralSupport._(b.codeActionKind);
  }

  /// Reads a [CodeActionLiteralSupport] from the JSON of a message.
  factory CodeActionLiteralSupport.fromJson(Map params) =>
      CodeActionLiteralSupport._(
        params.containsKey('codeActionKind') && params['codeActionKind'] != null
            ? CodeActionKinds.fromJson((params['codeActionKind'] as Map))
            : null,
      );

  /// The kinds of code actions that the editor knows.
  final CodeActionKinds? codeActionKind;

  /// The JSON of a message.
  Map toJson() => {'codeActionKind': codeActionKind?.toJson()};
  @override
  int get hashCode {
    var hash = 9179648;
    hash = _hashCombine(hash, _deepHashCode(codeActionKind));
    return _hashComplete(hash);
  }

  @override
  bool operator ==(Object other) =>
      other is CodeActionLiteralSupport &&
      codeActionKind == other.codeActionKind;
}

/// Builds a [CodeActionLiteralSupport].
class CodeActionLiteralSupport$Builder {
  CodeActionLiteralSupport$Builder._();

  /// The value for [CodeActionLiteralSupport.codeActionKind].
  CodeActionKinds? codeActionKind;
}

/// What the server supports of code lenses.
class CodeLensOptions {
  CodeLensOptions._(this.resolveProvider);

  /// Creates a [CodeLensOptions] with the values that [init] sets.
  factory CodeLensOptions(void Function(CodeLensOptions$Builder) init) {
    final b = CodeLensOptions$Builder._();
    init(b);
    return CodeLensOptions._(b.resolveProvider);
  }

  /// Reads a [CodeLensOptions] from the JSON of a message.
  factory CodeLensOptions.fromJson(Map params) => CodeLensOptions._(
    params.containsKey('resolveProvider') && params['resolveProvider'] != null
        ? (params['resolveProvider'] as bool?)
        : null,
  );

  /// Whether the server can fill in the details of an item later.
  final bool? resolveProvider;

  /// The JSON of a message.
  Map toJson() => {'resolveProvider': resolveProvider};
  @override
  int get hashCode {
    var hash = 875601242;
    hash = _hashCombine(hash, _deepHashCode(resolveProvider));
    return _hashComplete(hash);
  }

  @override
  bool operator ==(Object other) =>
      other is CodeLensOptions && resolveProvider == other.resolveProvider;
}

/// Builds a [CodeLensOptions].
class CodeLensOptions$Builder {
  CodeLensOptions$Builder._();

  /// The value for [CodeLensOptions.resolveProvider].
  bool? resolveProvider;
}

/// A command that the editor can ask the server to run.
class Command {
  Command._(this.arguments, this.command, this.title);

  /// Creates a [Command] with the values that [init] sets.
  factory Command(void Function(Command$Builder) init) {
    final b = Command$Builder._();
    init(b);
    return Command._(b.arguments, b.command, b.title);
  }

  /// Reads a [Command] from the JSON of a message.
  factory Command.fromJson(Map params) => Command._(
    params.containsKey('arguments') && params['arguments'] != null
        ? (params['arguments'] as List).cast<dynamic>()
        : null,
    params.containsKey('command') && params['command'] != null
        ? (params['command'] as String?)
        : null,
    params.containsKey('title') && params['title'] != null
        ? (params['title'] as String?)
        : null,
  );

  /// The arguments of the command.
  final List<dynamic>? arguments;

  /// The name of the command.
  final String? command;

  /// The text that the editor shows.
  final String? title;

  /// The JSON of a message.
  Map toJson() => {'arguments': arguments, 'command': command, 'title': title};
  @override
  int get hashCode {
    var hash = 306969625;
    hash = _hashCombine(hash, _deepHashCode(arguments));
    hash = _hashCombine(hash, _deepHashCode(command));
    hash = _hashCombine(hash, _deepHashCode(title));
    return _hashComplete(hash);
  }

  @override
  bool operator ==(Object other) =>
      other is Command &&
      _deepEquals(arguments, other.arguments) &&
      command == other.command &&
      title == other.title;
}

/// Builds a [Command].
class Command$Builder {
  Command$Builder._();

  /// The value for [Command.arguments].
  List<dynamic>? arguments;

  /// The value for [Command.command].
  String? command;

  /// The value for [Command.title].
  String? title;
}

/// What the editor supports of completion.
class CompletionCapabilities {
  CompletionCapabilities._(this.completionItem, this.dynamicRegistration);

  /// Creates a [CompletionCapabilities] with the values that [init] sets.
  factory CompletionCapabilities(
    void Function(CompletionCapabilities$Builder) init,
  ) {
    final b = CompletionCapabilities$Builder._();
    init(b);
    return CompletionCapabilities._(b.completionItem, b.dynamicRegistration);
  }

  /// Reads a [CompletionCapabilities] from the JSON of a message.
  factory CompletionCapabilities.fromJson(Map params) =>
      CompletionCapabilities._(
        params.containsKey('completionItem') && params['completionItem'] != null
            ? CompletionItemCapabilities.fromJson(
                (params['completionItem'] as Map),
              )
            : null,
        params.containsKey('dynamicRegistration') &&
                params['dynamicRegistration'] != null
            ? (params['dynamicRegistration'] as bool?)
            : null,
      );

  /// What the editor supports of a [CompletionItem].
  final CompletionItemCapabilities? completionItem;

  /// Whether the feature can be registered after the start.
  final bool? dynamicRegistration;

  /// The JSON of a message.
  Map toJson() => {
    'completionItem': completionItem?.toJson(),
    'dynamicRegistration': dynamicRegistration,
  };
  @override
  int get hashCode {
    var hash = 490073846;
    hash = _hashCombine(hash, _deepHashCode(completionItem));
    hash = _hashCombine(hash, _deepHashCode(dynamicRegistration));
    return _hashComplete(hash);
  }

  @override
  bool operator ==(Object other) =>
      other is CompletionCapabilities &&
      completionItem == other.completionItem &&
      dynamicRegistration == other.dynamicRegistration;
}

/// Builds a [CompletionCapabilities].
class CompletionCapabilities$Builder {
  CompletionCapabilities$Builder._();

  /// The value for [CompletionCapabilities.completionItem].
  CompletionItemCapabilities? completionItem;

  /// The value for [CompletionCapabilities.dynamicRegistration].
  bool? dynamicRegistration;
}

/// A suggestion that completes the text.
class CompletionItem {
  CompletionItem._(
    this.additionalTextEdits,
    this.command,
    this.data,
    this.detail,
    this.documentation,
    this.filterText,
    this.insertText,
    this.insertTextFormat,
    this.kind,
    this.label,
    this.sortText,
    this.textEdit,
  );

  /// Creates a [CompletionItem] with the values that [init] sets.
  factory CompletionItem(void Function(CompletionItem$Builder) init) {
    final b = CompletionItem$Builder._();
    init(b);
    return CompletionItem._(
      b.additionalTextEdits,
      b.command,
      b.data,
      b.detail,
      b.documentation,
      b.filterText,
      b.insertText,
      b.insertTextFormat,
      b.kind,
      b.label,
      b.sortText,
      b.textEdit,
    );
  }

  /// Reads a [CompletionItem] from the JSON of a message.
  factory CompletionItem.fromJson(Map params) => CompletionItem._(
    params.containsKey('additionalTextEdits') &&
            params['additionalTextEdits'] != null
        ? (params['additionalTextEdits'] as List)
              .map((v) => TextEdit.fromJson((v as Map)))
              .toList()
        : null,
    params.containsKey('command') && params['command'] != null
        ? Command.fromJson((params['command'] as Map))
        : null,
    params.containsKey('data') && params['data'] != null
        ? (params['data'] as dynamic)
        : null,
    params.containsKey('detail') && params['detail'] != null
        ? (params['detail'] as String?)
        : null,
    params.containsKey('documentation') && params['documentation'] != null
        ? (params['documentation'] as String?)
        : null,
    params.containsKey('filterText') && params['filterText'] != null
        ? (params['filterText'] as String?)
        : null,
    params.containsKey('insertText') && params['insertText'] != null
        ? (params['insertText'] as String?)
        : null,
    params.containsKey('insertTextFormat') && params['insertTextFormat'] != null
        ? InsertTextFormat.fromJson((params['insertTextFormat'] as int?))
        : null,
    params.containsKey('kind') && params['kind'] != null
        ? CompletionItemKind.fromJson((params['kind'] as int?))
        : null,
    params.containsKey('label') && params['label'] != null
        ? (params['label'] as String?)
        : null,
    params.containsKey('sortText') && params['sortText'] != null
        ? (params['sortText'] as String?)
        : null,
    params.containsKey('textEdit') && params['textEdit'] != null
        ? TextEdit.fromJson((params['textEdit'] as Map))
        : null,
  );

  /// Other changes to make, such as to add an import.
  final List<TextEdit>? additionalTextEdits;

  /// The command to run after the text was inserted.
  final Command? command;

  /// Data that the editor keeps and sends back with the item.
  final dynamic data;

  /// More about the item, such as its type.
  final String? detail;

  /// The documentation of the item.
  final String? documentation;

  /// The text that is compared with what was typed, or `null` for the [label].
  final String? filterText;

  /// The text to insert, or `null` for the [label].
  final String? insertText;

  /// How the inserted text is written.
  final InsertTextFormat? insertTextFormat;

  /// The kind of the item.
  final CompletionItemKind? kind;

  /// The label that the editor shows.
  final String? label;

  /// The text that the items are sorted by, or `null` for the [label].
  final String? sortText;

  /// The change to make, in place of [insertText].
  final TextEdit? textEdit;

  /// The JSON of a message.
  Map toJson() => {
    'additionalTextEdits': additionalTextEdits?.map((v) => v.toJson()).toList(),
    'command': command?.toJson(),
    'data': data,
    'detail': detail,
    'documentation': documentation,
    'filterText': filterText,
    'insertText': insertText,
    'insertTextFormat': insertTextFormat?.toJson(),
    'kind': kind?.toJson(),
    'label': label,
    'sortText': sortText,
    'textEdit': textEdit?.toJson(),
  };
  @override
  int get hashCode {
    var hash = 546046223;
    hash = _hashCombine(hash, _deepHashCode(additionalTextEdits));
    hash = _hashCombine(hash, _deepHashCode(command));
    hash = _hashCombine(hash, _deepHashCode(data));
    hash = _hashCombine(hash, _deepHashCode(detail));
    hash = _hashCombine(hash, _deepHashCode(documentation));
    hash = _hashCombine(hash, _deepHashCode(filterText));
    hash = _hashCombine(hash, _deepHashCode(insertText));
    hash = _hashCombine(hash, _deepHashCode(insertTextFormat));
    hash = _hashCombine(hash, _deepHashCode(kind));
    hash = _hashCombine(hash, _deepHashCode(label));
    hash = _hashCombine(hash, _deepHashCode(sortText));
    hash = _hashCombine(hash, _deepHashCode(textEdit));
    return _hashComplete(hash);
  }

  @override
  bool operator ==(Object other) =>
      other is CompletionItem &&
      _deepEquals(additionalTextEdits, other.additionalTextEdits) &&
      command == other.command &&
      data == other.data &&
      detail == other.detail &&
      documentation == other.documentation &&
      filterText == other.filterText &&
      insertText == other.insertText &&
      insertTextFormat == other.insertTextFormat &&
      kind == other.kind &&
      label == other.label &&
      sortText == other.sortText &&
      textEdit == other.textEdit;
}

/// Builds a [CompletionItem].
class CompletionItem$Builder {
  CompletionItem$Builder._();

  /// The value for [CompletionItem.additionalTextEdits].
  List<TextEdit>? additionalTextEdits;

  /// The value for [CompletionItem.command].
  Command? command;

  /// The value for [CompletionItem.data].
  dynamic data;

  /// The value for [CompletionItem.detail].
  String? detail;

  /// The value for [CompletionItem.documentation].
  String? documentation;

  /// The value for [CompletionItem.filterText].
  String? filterText;

  /// The value for [CompletionItem.insertText].
  String? insertText;

  /// The value for [CompletionItem.insertTextFormat].
  InsertTextFormat? insertTextFormat;

  /// The value for [CompletionItem.kind].
  CompletionItemKind? kind;

  /// The value for [CompletionItem.label].
  String? label;

  /// The value for [CompletionItem.sortText].
  String? sortText;

  /// The value for [CompletionItem.textEdit].
  TextEdit? textEdit;
}

/// What the editor supports of a [CompletionItem].
class CompletionItemCapabilities {
  CompletionItemCapabilities._(this.snippetSupport);

  /// Creates a [CompletionItemCapabilities] with the values that [init] sets.
  factory CompletionItemCapabilities(
    void Function(CompletionItemCapabilities$Builder) init,
  ) {
    final b = CompletionItemCapabilities$Builder._();
    init(b);
    return CompletionItemCapabilities._(b.snippetSupport);
  }

  /// Reads a [CompletionItemCapabilities] from the JSON of a message.
  factory CompletionItemCapabilities.fromJson(Map params) =>
      CompletionItemCapabilities._(
        params.containsKey('snippetSupport') && params['snippetSupport'] != null
            ? (params['snippetSupport'] as bool?)
            : null,
      );

  /// Whether inserted text can be a snippet, with places to fill in.
  final bool? snippetSupport;

  /// The JSON of a message.
  Map toJson() => {'snippetSupport': snippetSupport};
  @override
  int get hashCode {
    var hash = 402194464;
    hash = _hashCombine(hash, _deepHashCode(snippetSupport));
    return _hashComplete(hash);
  }

  @override
  bool operator ==(Object other) =>
      other is CompletionItemCapabilities &&
      snippetSupport == other.snippetSupport;
}

/// Builds a [CompletionItemCapabilities].
class CompletionItemCapabilities$Builder {
  CompletionItemCapabilities$Builder._();

  /// The value for [CompletionItemCapabilities.snippetSupport].
  bool? snippetSupport;
}

/// The kind of a [CompletionItem], which the editor shows as an icon.
class CompletionItemKind {
  /// The [CompletionItemKind] of [value], as a message has it.
  factory CompletionItemKind.fromJson(int? value) {
    const values = {
      7: CompletionItemKind.classKind,
      16: CompletionItemKind.color,
      4: CompletionItemKind.constructor,
      13: CompletionItemKind.enumKind,
      5: CompletionItemKind.field,
      17: CompletionItemKind.file,
      3: CompletionItemKind.function,
      8: CompletionItemKind.interface,
      14: CompletionItemKind.keyword,
      2: CompletionItemKind.method,
      9: CompletionItemKind.module,
      10: CompletionItemKind.property,
      18: CompletionItemKind.reference,
      15: CompletionItemKind.snippet,
      1: CompletionItemKind.text,
      11: CompletionItemKind.unit,
      12: CompletionItemKind.value,
      6: CompletionItemKind.variable,
    };
    return values[value!]!;
  }

  const CompletionItemKind._(this._value);

  /// A class.
  static const classKind = CompletionItemKind._(7);

  /// A color.
  static const color = CompletionItemKind._(16);

  /// A constructor.
  static const constructor = CompletionItemKind._(4);

  /// An enum.
  static const enumKind = CompletionItemKind._(13);

  /// A field.
  static const field = CompletionItemKind._(5);

  /// A file.
  static const file = CompletionItemKind._(17);

  /// A function.
  static const function = CompletionItemKind._(3);

  /// An interface.
  static const interface = CompletionItemKind._(8);

  /// A keyword.
  static const keyword = CompletionItemKind._(14);

  /// A method.
  static const method = CompletionItemKind._(2);

  /// A module.
  static const module = CompletionItemKind._(9);

  /// A property.
  static const property = CompletionItemKind._(10);

  /// A reference.
  static const reference = CompletionItemKind._(18);

  /// A snippet.
  static const snippet = CompletionItemKind._(15);

  /// Plain text.
  static const text = CompletionItemKind._(1);

  /// A unit.
  static const unit = CompletionItemKind._(11);

  /// A value.
  static const value = CompletionItemKind._(12);

  /// A variable.
  static const variable = CompletionItemKind._(6);

  final int _value;

  /// The value that a message has.
  int toJson() => _value;
}

/// The suggestions that complete the text.
class CompletionList {
  CompletionList._(this.isIncomplete, this.items);

  /// Creates a [CompletionList] with the values that [init] sets.
  factory CompletionList(void Function(CompletionList$Builder) init) {
    final b = CompletionList$Builder._();
    init(b);
    return CompletionList._(b.isIncomplete, b.items);
  }

  /// Reads a [CompletionList] from the JSON of a message.
  factory CompletionList.fromJson(Map params) => CompletionList._(
    params.containsKey('isIncomplete') && params['isIncomplete'] != null
        ? (params['isIncomplete'] as bool?)
        : null,
    params.containsKey('items') && params['items'] != null
        ? (params['items'] as List)
              .map((v) => CompletionItem.fromJson((v as Map)))
              .toList()
        : null,
  );

  /// Whether the list is to be requested again as more is typed.
  final bool? isIncomplete;

  /// The suggestions.
  final List<CompletionItem?>? items;

  /// The JSON of a message.
  Map toJson() => {
    'isIncomplete': isIncomplete,
    'items': items?.map((v) => v?.toJson()).toList(),
  };
  @override
  int get hashCode {
    var hash = 475661732;
    hash = _hashCombine(hash, _deepHashCode(isIncomplete));
    hash = _hashCombine(hash, _deepHashCode(items));
    return _hashComplete(hash);
  }

  @override
  bool operator ==(Object other) =>
      other is CompletionList &&
      isIncomplete == other.isIncomplete &&
      _deepEquals(items, other.items);
}

/// Builds a [CompletionList].
class CompletionList$Builder {
  CompletionList$Builder._();

  /// The value for [CompletionList.isIncomplete].
  bool? isIncomplete;

  /// The value for [CompletionList.items].
  List<CompletionItem?>? items;
}

/// What the server supports of completion.
class CompletionOptions {
  CompletionOptions._(this.resolveProvider, this.triggerCharacters);

  /// Creates a [CompletionOptions] with the values that [init] sets.
  factory CompletionOptions(void Function(CompletionOptions$Builder) init) {
    final b = CompletionOptions$Builder._();
    init(b);
    return CompletionOptions._(b.resolveProvider, b.triggerCharacters);
  }

  /// Reads a [CompletionOptions] from the JSON of a message.
  factory CompletionOptions.fromJson(Map params) => CompletionOptions._(
    params.containsKey('resolveProvider') && params['resolveProvider'] != null
        ? (params['resolveProvider'] as bool?)
        : null,
    params.containsKey('triggerCharacters') &&
            params['triggerCharacters'] != null
        ? (params['triggerCharacters'] as List).cast<String>()
        : null,
  );

  /// Whether the server can fill in the details of an item later.
  final bool? resolveProvider;

  /// The characters that make the editor send a request when they are typed.
  final List<String>? triggerCharacters;

  /// The JSON of a message.
  Map toJson() => {
    'resolveProvider': resolveProvider,
    'triggerCharacters': triggerCharacters,
  };
  @override
  int get hashCode {
    var hash = 251829316;
    hash = _hashCombine(hash, _deepHashCode(resolveProvider));
    hash = _hashCombine(hash, _deepHashCode(triggerCharacters));
    return _hashComplete(hash);
  }

  @override
  bool operator ==(Object other) =>
      other is CompletionOptions &&
      resolveProvider == other.resolveProvider &&
      _deepEquals(triggerCharacters, other.triggerCharacters);
}

/// Builds a [CompletionOptions].
class CompletionOptions$Builder {
  CompletionOptions$Builder._();

  /// The value for [CompletionOptions.resolveProvider].
  bool? resolveProvider;

  /// The value for [CompletionOptions.triggerCharacters].
  List<String>? triggerCharacters;
}

/// A problem in a document, such as an error or a warning.
class Diagnostic {
  Diagnostic._(this.code, this.message, this.range, this.severity, this.source);

  /// Creates a [Diagnostic] with the values that [init] sets.
  factory Diagnostic(void Function(Diagnostic$Builder) init) {
    final b = Diagnostic$Builder._();
    init(b);
    return Diagnostic._(b.code, b.message, b.range, b.severity, b.source);
  }

  /// Reads a [Diagnostic] from the JSON of a message.
  factory Diagnostic.fromJson(Map params) => Diagnostic._(
    params.containsKey('code') && params['code'] != null
        ? (params['code'] as dynamic)
        : null,
    params.containsKey('message') && params['message'] != null
        ? (params['message'] as String?)
        : null,
    params.containsKey('range') && params['range'] != null
        ? Range.fromJson((params['range'] as Map))
        : null,
    params.containsKey('severity') && params['severity'] != null
        ? (params['severity'] as int?)
        : null,
    params.containsKey('source') && params['source'] != null
        ? (params['source'] as String?)
        : null,
  );

  /// The code of the problem.
  final dynamic code;

  /// What the problem is.
  final String? message;

  /// Where the problem is.
  final Range? range;

  /// How serious the problem is.
  final int? severity;

  /// What found the problem.
  final String? source;

  /// The JSON of a message.
  Map toJson() => {
    'code': code,
    'message': message,
    'range': range?.toJson(),
    'severity': severity,
    'source': source,
  };
  @override
  int get hashCode {
    var hash = 304962763;
    hash = _hashCombine(hash, _deepHashCode(code));
    hash = _hashCombine(hash, _deepHashCode(message));
    hash = _hashCombine(hash, _deepHashCode(range));
    hash = _hashCombine(hash, _deepHashCode(severity));
    hash = _hashCombine(hash, _deepHashCode(source));
    return _hashComplete(hash);
  }

  @override
  bool operator ==(Object other) =>
      other is Diagnostic &&
      code == other.code &&
      message == other.message &&
      range == other.range &&
      severity == other.severity &&
      source == other.source;
}

/// Builds a [Diagnostic].
class Diagnostic$Builder {
  Diagnostic$Builder._();

  /// The value for [Diagnostic.code].
  dynamic code;

  /// The value for [Diagnostic.message].
  String? message;

  /// The value for [Diagnostic.range].
  Range? range;

  /// The value for [Diagnostic.severity].
  int? severity;

  /// The value for [Diagnostic.source].
  String? source;
}

/// The problems of a document, which replace those sent before.
class Diagnostics {
  Diagnostics._(this.diagnostics, this.uri);

  /// Creates a [Diagnostics] with the values that [init] sets.
  factory Diagnostics(void Function(Diagnostics$Builder) init) {
    final b = Diagnostics$Builder._();
    init(b);
    return Diagnostics._(b.diagnostics, b.uri);
  }

  /// Reads a [Diagnostics] from the JSON of a message.
  factory Diagnostics.fromJson(Map params) => Diagnostics._(
    params.containsKey('diagnostics') && params['diagnostics'] != null
        ? (params['diagnostics'] as List)
              .map((v) => Diagnostic.fromJson((v as Map)))
              .toList()
        : null,
    params.containsKey('uri') && params['uri'] != null
        ? (params['uri'] as String?)
        : null,
  );

  /// The problems, or an empty list to clear them.
  final List<Diagnostic>? diagnostics;

  /// The URI of the document.
  final String? uri;

  /// The JSON of a message.
  Map toJson() => {
    'diagnostics': diagnostics?.map((v) => v.toJson()).toList(),
    'uri': uri,
  };
  @override
  int get hashCode {
    var hash = 133599092;
    hash = _hashCombine(hash, _deepHashCode(diagnostics));
    hash = _hashCombine(hash, _deepHashCode(uri));
    return _hashComplete(hash);
  }

  @override
  bool operator ==(Object other) =>
      other is Diagnostics &&
      _deepEquals(diagnostics, other.diagnostics) &&
      uri == other.uri;
}

/// Builds a [Diagnostics].
class Diagnostics$Builder {
  Diagnostics$Builder._();

  /// The value for [Diagnostics.diagnostics].
  List<Diagnostic>? diagnostics;

  /// The value for [Diagnostics.uri].
  String? uri;
}

/// A part of a document to highlight.
class DocumentHighlight {
  DocumentHighlight._(this.kind, this.range);

  /// Creates a [DocumentHighlight] with the values that [init] sets.
  factory DocumentHighlight(void Function(DocumentHighlight$Builder) init) {
    final b = DocumentHighlight$Builder._();
    init(b);
    return DocumentHighlight._(b.kind, b.range);
  }

  /// Reads a [DocumentHighlight] from the JSON of a message.
  factory DocumentHighlight.fromJson(Map params) => DocumentHighlight._(
    params.containsKey('kind') && params['kind'] != null
        ? DocumentHighlightKind.fromJson((params['kind'] as int?))
        : null,
    params.containsKey('range') && params['range'] != null
        ? Range.fromJson((params['range'] as Map))
        : null,
  );

  /// The kind of the highlight.
  final DocumentHighlightKind? kind;

  /// The part to highlight.
  final Range? range;

  /// The JSON of a message.
  Map toJson() => {'kind': kind?.toJson(), 'range': range?.toJson()};
  @override
  int get hashCode {
    var hash = 33231655;
    hash = _hashCombine(hash, _deepHashCode(kind));
    hash = _hashCombine(hash, _deepHashCode(range));
    return _hashComplete(hash);
  }

  @override
  bool operator ==(Object other) =>
      other is DocumentHighlight && kind == other.kind && range == other.range;
}

/// Builds a [DocumentHighlight].
class DocumentHighlight$Builder {
  DocumentHighlight$Builder._();

  /// The value for [DocumentHighlight.kind].
  DocumentHighlightKind? kind;

  /// The value for [DocumentHighlight.range].
  Range? range;
}

/// The kind of a [DocumentHighlight].
class DocumentHighlightKind {
  /// The [DocumentHighlightKind] of [value], as a message has it.
  factory DocumentHighlightKind.fromJson(int? value) {
    const values = {
      2: DocumentHighlightKind.read,
      1: DocumentHighlightKind.text,
      3: DocumentHighlightKind.write,
    };
    return values[value!]!;
  }

  const DocumentHighlightKind._(this._value);

  /// The value of the symbol is read.
  static const read = DocumentHighlightKind._(2);

  /// The symbol appears in the text.
  static const text = DocumentHighlightKind._(1);

  /// The value of the symbol is written.
  static const write = DocumentHighlightKind._(3);

  final int _value;

  /// The value that a message has.
  int toJson() => _value;
}

/// What the server supports of links in documents.
class DocumentLinkOptions {
  DocumentLinkOptions._(this.resolveProvider);

  /// Creates a [DocumentLinkOptions] with the values that [init] sets.
  factory DocumentLinkOptions(void Function(DocumentLinkOptions$Builder) init) {
    final b = DocumentLinkOptions$Builder._();
    init(b);
    return DocumentLinkOptions._(b.resolveProvider);
  }

  /// Reads a [DocumentLinkOptions] from the JSON of a message.
  factory DocumentLinkOptions.fromJson(Map params) => DocumentLinkOptions._(
    params.containsKey('resolveProvider') && params['resolveProvider'] != null
        ? (params['resolveProvider'] as bool?)
        : null,
  );

  /// Whether the server can fill in the details of an item later.
  final bool? resolveProvider;

  /// The JSON of a message.
  Map toJson() => {'resolveProvider': resolveProvider};
  @override
  int get hashCode {
    var hash = 370049515;
    hash = _hashCombine(hash, _deepHashCode(resolveProvider));
    return _hashComplete(hash);
  }

  @override
  bool operator ==(Object other) =>
      other is DocumentLinkOptions && resolveProvider == other.resolveProvider;
}

/// Builds a [DocumentLinkOptions].
class DocumentLinkOptions$Builder {
  DocumentLinkOptions$Builder._();

  /// The value for [DocumentLinkOptions.resolveProvider].
  bool? resolveProvider;
}

/// When the server formats a document while it is typed.
class DocumentOnTypeFormattingOptions {
  DocumentOnTypeFormattingOptions._(
    this.firstTriggerCharacter,
    this.moreTriggerCharacter,
  );

  /// Creates a [DocumentOnTypeFormattingOptions] with the values that [init]
  /// sets.
  factory DocumentOnTypeFormattingOptions(
    void Function(DocumentOnTypeFormattingOptions$Builder) init,
  ) {
    final b = DocumentOnTypeFormattingOptions$Builder._();
    init(b);
    return DocumentOnTypeFormattingOptions._(
      b.firstTriggerCharacter,
      b.moreTriggerCharacter,
    );
  }

  /// Reads a [DocumentOnTypeFormattingOptions] from the JSON of a message.
  factory DocumentOnTypeFormattingOptions.fromJson(Map params) =>
      DocumentOnTypeFormattingOptions._(
        params.containsKey('firstTriggerCharacter') &&
                params['firstTriggerCharacter'] != null
            ? (params['firstTriggerCharacter'] as String?)
            : null,
        params.containsKey('moreTriggerCharacter') &&
                params['moreTriggerCharacter'] != null
            ? (params['moreTriggerCharacter'] as List).cast<String>()
            : null,
      );

  /// The character that formats the document when it is typed.
  final String? firstTriggerCharacter;

  /// Other characters that do so.
  final List<String>? moreTriggerCharacter;

  /// The JSON of a message.
  Map toJson() => {
    'firstTriggerCharacter': firstTriggerCharacter,
    'moreTriggerCharacter': moreTriggerCharacter,
  };
  @override
  int get hashCode {
    var hash = 519038003;
    hash = _hashCombine(hash, _deepHashCode(firstTriggerCharacter));
    hash = _hashCombine(hash, _deepHashCode(moreTriggerCharacter));
    return _hashComplete(hash);
  }

  @override
  bool operator ==(Object other) =>
      other is DocumentOnTypeFormattingOptions &&
      firstTriggerCharacter == other.firstTriggerCharacter &&
      _deepEquals(moreTriggerCharacter, other.moreTriggerCharacter);
}

/// Builds a [DocumentOnTypeFormattingOptions].
class DocumentOnTypeFormattingOptions$Builder {
  DocumentOnTypeFormattingOptions$Builder._();

  /// The value for [DocumentOnTypeFormattingOptions.firstTriggerCharacter].
  String? firstTriggerCharacter;

  /// The value for [DocumentOnTypeFormattingOptions.moreTriggerCharacter].
  List<String>? moreTriggerCharacter;
}

/// Whether the editor supports a feature that is registered after the start.
class DynamicRegistrationCapability {
  DynamicRegistrationCapability._(this.dynamicRegistration);

  /// Creates a [DynamicRegistrationCapability] with the values that [init] sets.
  factory DynamicRegistrationCapability(
    void Function(DynamicRegistrationCapability$Builder) init,
  ) {
    final b = DynamicRegistrationCapability$Builder._();
    init(b);
    return DynamicRegistrationCapability._(b.dynamicRegistration);
  }

  /// Reads a [DynamicRegistrationCapability] from the JSON of a message.
  factory DynamicRegistrationCapability.fromJson(Map params) =>
      DynamicRegistrationCapability._(
        params.containsKey('dynamicRegistration') &&
                params['dynamicRegistration'] != null
            ? (params['dynamicRegistration'] as bool?)
            : null,
      );

  /// Whether the feature can be registered after the start.
  final bool? dynamicRegistration;

  /// The JSON of a message.
  Map toJson() => {'dynamicRegistration': dynamicRegistration};
  @override
  int get hashCode {
    var hash = 400193199;
    hash = _hashCombine(hash, _deepHashCode(dynamicRegistration));
    return _hashComplete(hash);
  }

  @override
  bool operator ==(Object other) =>
      other is DynamicRegistrationCapability &&
      dynamicRegistration == other.dynamicRegistration;
}

/// Builds a [DynamicRegistrationCapability].
class DynamicRegistrationCapability$Builder {
  DynamicRegistrationCapability$Builder._();

  /// The value for [DynamicRegistrationCapability.dynamicRegistration].
  bool? dynamicRegistration;
}

/// The commands that the server can run.
class ExecuteCommandOptions {
  ExecuteCommandOptions._(this.commands);

  /// Creates an [ExecuteCommandOptions] with the values that [init] sets.
  factory ExecuteCommandOptions(
    void Function(ExecuteCommandOptions$Builder) init,
  ) {
    final b = ExecuteCommandOptions$Builder._();
    init(b);
    return ExecuteCommandOptions._(b.commands);
  }

  /// Reads an [ExecuteCommandOptions] from the JSON of a message.
  factory ExecuteCommandOptions.fromJson(Map params) => ExecuteCommandOptions._(
    params.containsKey('commands') && params['commands'] != null
        ? (params['commands'] as List).cast<String>()
        : null,
  );

  /// The names of the commands.
  final List<String>? commands;

  /// The JSON of a message.
  Map toJson() => {'commands': commands};
  @override
  int get hashCode {
    var hash = 136451660;
    hash = _hashCombine(hash, _deepHashCode(commands));
    return _hashComplete(hash);
  }

  @override
  bool operator ==(Object other) =>
      other is ExecuteCommandOptions && _deepEquals(commands, other.commands);
}

/// Builds an [ExecuteCommandOptions].
class ExecuteCommandOptions$Builder {
  ExecuteCommandOptions$Builder._();

  /// The value for [ExecuteCommandOptions.commands].
  List<String>? commands;
}

/// What to show when the pointer is over some text, as plain text or Markdown.
class Hover {
  Hover._(this.contents, this.range);

  /// Creates a [Hover] with the values that [init] sets.
  factory Hover(void Function(Hover$Builder) init) {
    final b = Hover$Builder._();
    init(b);
    return Hover._(b.contents, b.range);
  }

  /// Reads a [Hover] from the JSON of a message.
  factory Hover.fromJson(Map params) => Hover._(
    params.containsKey('contents') && params['contents'] != null
        ? (params['contents'] as String?)
        : null,
    params.containsKey('range') && params['range'] != null
        ? Range.fromJson((params['range'] as Map))
        : null,
  );

  /// What to show.
  final String? contents;

  /// The text it is about, which the editor may highlight.
  final Range? range;

  /// The JSON of a message.
  Map toJson() => {'contents': contents, 'range': range?.toJson()};
  @override
  int get hashCode {
    var hash = 624710494;
    hash = _hashCombine(hash, _deepHashCode(contents));
    hash = _hashCombine(hash, _deepHashCode(range));
    return _hashComplete(hash);
  }

  @override
  bool operator ==(Object other) =>
      other is Hover && contents == other.contents && range == other.range;
}

/// Builds a [Hover].
class Hover$Builder {
  Hover$Builder._();

  /// The value for [Hover.contents].
  String? contents;

  /// The value for [Hover.range].
  Range? range;
}

/// What the editor supports of hovers.
class HoverCapabilities {
  HoverCapabilities._(this.contentFormat, this.dynamicRegistration);

  /// Creates a [HoverCapabilities] with the values that [init] sets.
  factory HoverCapabilities(void Function(HoverCapabilities$Builder) init) {
    final b = HoverCapabilities$Builder._();
    init(b);
    return HoverCapabilities._(b.contentFormat, b.dynamicRegistration);
  }

  /// Reads a [HoverCapabilities] from the JSON of a message.
  factory HoverCapabilities.fromJson(Map params) => HoverCapabilities._(
    params.containsKey('contentFormat') && params['contentFormat'] != null
        ? (params['contentFormat'] as List).cast<String>()
        : null,
    params.containsKey('dynamicRegistration') &&
            params['dynamicRegistration'] != null
        ? (params['dynamicRegistration'] as bool?)
        : null,
  );

  /// The formats that the editor supports, the preferred one first.
  final List<String>? contentFormat;

  /// Whether the feature can be registered after the start.
  final bool? dynamicRegistration;

  /// The JSON of a message.
  Map toJson() => {
    'contentFormat': contentFormat,
    'dynamicRegistration': dynamicRegistration,
  };
  @override
  int get hashCode {
    var hash = 400081440;
    hash = _hashCombine(hash, _deepHashCode(contentFormat));
    hash = _hashCombine(hash, _deepHashCode(dynamicRegistration));
    return _hashComplete(hash);
  }

  @override
  bool operator ==(Object other) =>
      other is HoverCapabilities &&
      _deepEquals(contentFormat, other.contentFormat) &&
      dynamicRegistration == other.dynamicRegistration;
}

/// Builds a [HoverCapabilities].
class HoverCapabilities$Builder {
  HoverCapabilities$Builder._();

  /// The value for [HoverCapabilities.contentFormat].
  List<String>? contentFormat;

  /// The value for [HoverCapabilities.dynamicRegistration].
  bool? dynamicRegistration;
}

/// What to show when the pointer is over some text, as a [MarkupContent].
class HoverMarkup {
  HoverMarkup._(this.contents, this.range);

  /// Creates a [HoverMarkup] with the values that [init] sets.
  factory HoverMarkup(void Function(HoverMarkup$Builder) init) {
    final b = HoverMarkup$Builder._();
    init(b);
    return HoverMarkup._(b.contents, b.range);
  }

  /// Reads a [HoverMarkup] from the JSON of a message.
  factory HoverMarkup.fromJson(Map params) => HoverMarkup._(
    params.containsKey('contents') && params['contents'] != null
        ? MarkupContent.fromJson((params['contents'] as Map))
        : null,
    params.containsKey('range') && params['range'] != null
        ? Range.fromJson((params['range'] as Map))
        : null,
  );

  /// What to show.
  final MarkupContent? contents;

  /// The text it is about, which the editor may highlight.
  final Range? range;

  /// The JSON of a message.
  Map toJson() => {'contents': contents?.toJson(), 'range': range?.toJson()};
  @override
  int get hashCode {
    var hash = 207034670;
    hash = _hashCombine(hash, _deepHashCode(contents));
    hash = _hashCombine(hash, _deepHashCode(range));
    return _hashComplete(hash);
  }

  @override
  bool operator ==(Object other) =>
      other is HoverMarkup &&
      contents == other.contents &&
      range == other.range;
}

/// Builds a [HoverMarkup].
class HoverMarkup$Builder {
  HoverMarkup$Builder._();

  /// The value for [HoverMarkup.contents].
  MarkupContent? contents;

  /// The value for [HoverMarkup.range].
  Range? range;
}

/// How the text of a [CompletionItem] is written.
class InsertTextFormat {
  /// The [InsertTextFormat] of [value], as a message has it.
  factory InsertTextFormat.fromJson(int? value) {
    const values = {1: InsertTextFormat.plainText, 2: InsertTextFormat.snippet};
    return values[value!]!;
  }

  const InsertTextFormat._(this._value);

  /// The text is inserted as it is.
  static const plainText = InsertTextFormat._(1);

  /// The text is a snippet, with places to fill in, such as `$1`.
  static const snippet = InsertTextFormat._(2);

  final int _value;

  /// The value that a message has.
  int toJson() => _value;
}

/// A place in a document.
class Location {
  Location._(this.range, this.uri);

  /// Creates a [Location] with the values that [init] sets.
  factory Location(void Function(Location$Builder) init) {
    final b = Location$Builder._();
    init(b);
    return Location._(b.range, b.uri);
  }

  /// Reads a [Location] from the JSON of a message.
  factory Location.fromJson(Map params) => Location._(
    params.containsKey('range') && params['range'] != null
        ? Range.fromJson((params['range'] as Map))
        : null,
    params.containsKey('uri') && params['uri'] != null
        ? (params['uri'] as String?)
        : null,
  );

  /// The part of the document.
  final Range? range;

  /// The URI of the document.
  final String? uri;

  /// The JSON of a message.
  Map toJson() => {'range': range?.toJson(), 'uri': uri};
  @override
  int get hashCode {
    var hash = 1015387949;
    hash = _hashCombine(hash, _deepHashCode(range));
    hash = _hashCombine(hash, _deepHashCode(uri));
    return _hashComplete(hash);
  }

  @override
  bool operator ==(Object other) =>
      other is Location && range == other.range && uri == other.uri;
}

/// Builds a [Location].
class Location$Builder {
  Location$Builder._();

  /// The value for [Location.range].
  Range? range;

  /// The value for [Location.uri].
  String? uri;
}

/// Text for the editor to show, with its format.
class MarkupContent {
  MarkupContent._(this.kind, this.value);

  /// Creates a [MarkupContent] with the values that [init] sets.
  factory MarkupContent(void Function(MarkupContent$Builder) init) {
    final b = MarkupContent$Builder._();
    init(b);
    return MarkupContent._(b.kind, b.value);
  }

  /// Reads a [MarkupContent] from the JSON of a message.
  factory MarkupContent.fromJson(Map params) => MarkupContent._(
    params.containsKey('kind') && params['kind'] != null
        ? MarkupContentKind.fromJson((params['kind'] as String?))
        : null,
    params.containsKey('value') && params['value'] != null
        ? (params['value'] as String?)
        : null,
  );

  /// The format of the [value].
  final MarkupContentKind? kind;

  /// The text.
  final String? value;

  /// The JSON of a message.
  Map toJson() => {'kind': kind?.toJson(), 'value': value};
  @override
  int get hashCode {
    var hash = 161892004;
    hash = _hashCombine(hash, _deepHashCode(kind));
    hash = _hashCombine(hash, _deepHashCode(value));
    return _hashComplete(hash);
  }

  @override
  bool operator ==(Object other) =>
      other is MarkupContent && kind == other.kind && value == other.value;
}

/// Builds a [MarkupContent].
class MarkupContent$Builder {
  MarkupContent$Builder._();

  /// The value for [MarkupContent.kind].
  MarkupContentKind? kind;

  /// The value for [MarkupContent.value].
  String? value;
}

/// The format of a [MarkupContent].
class MarkupContentKind {
  /// The [MarkupContentKind] of [value], as a message has it.
  factory MarkupContentKind.fromJson(String? value) {
    const values = {
      'markdown': MarkupContentKind.markdown,
      'plaintext': MarkupContentKind.plaintext,
    };
    return values[value!]!;
  }

  const MarkupContentKind._(this._value);

  /// Markdown.
  static const markdown = MarkupContentKind._('markdown');

  /// Plain text.
  static const plaintext = MarkupContentKind._('plaintext');

  final String _value;

  /// The value that a message has.
  String toJson() => _value;
}

/// How important a message is.
class MessageType {
  /// The [MessageType] of [value], as a message has it.
  factory MessageType.fromJson(int? value) {
    const values = {
      1: MessageType.error,
      3: MessageType.info,
      4: MessageType.log,
      2: MessageType.warning,
    };
    return values[value!]!;
  }

  const MessageType._(this._value);

  /// An error.
  static const error = MessageType._(1);

  /// Information.
  static const info = MessageType._(3);

  /// A message for the log.
  static const log = MessageType._(4);

  /// A warning.
  static const warning = MessageType._(2);

  final int _value;

  /// The value that a message has.
  int toJson() => _value;
}

/// A place between two characters of a document.
class Position {
  Position._(this.character, this.line);

  /// Creates a [Position] with the values that [init] sets.
  factory Position(void Function(Position$Builder) init) {
    final b = Position$Builder._();
    init(b);
    return Position._(b.character, b.line);
  }

  /// Reads a [Position] from the JSON of a message.
  factory Position.fromJson(Map params) => Position._(
    params.containsKey('character') && params['character'] != null
        ? (params['character'] as int?)
        : null,
    params.containsKey('line') && params['line'] != null
        ? (params['line'] as int?)
        : null,
  );

  /// The position in the line, from 0.
  final int? character;

  /// The line, from 0.
  final int? line;

  /// The JSON of a message.
  Map toJson() => {'character': character, 'line': line};
  @override
  int get hashCode {
    var hash = 210930065;
    hash = _hashCombine(hash, _deepHashCode(character));
    hash = _hashCombine(hash, _deepHashCode(line));
    return _hashComplete(hash);
  }

  @override
  bool operator ==(Object other) =>
      other is Position && character == other.character && line == other.line;
}

/// Builds a [Position].
class Position$Builder {
  Position$Builder._();

  /// The value for [Position.character].
  int? character;

  /// The value for [Position.line].
  int? line;
}

/// A part of a document, from one [Position] to another.
class Range {
  Range._(this.end, this.start);

  /// Creates a [Range] with the values that [init] sets.
  factory Range(void Function(Range$Builder) init) {
    final b = Range$Builder._();
    init(b);
    return Range._(b.end, b.start);
  }

  /// Reads a [Range] from the JSON of a message.
  factory Range.fromJson(Map params) => Range._(
    params.containsKey('end') && params['end'] != null
        ? Position.fromJson((params['end'] as Map))
        : null,
    params.containsKey('start') && params['start'] != null
        ? Position.fromJson((params['start'] as Map))
        : null,
  );

  /// Where it ends. The character after it is not included.
  final Position? end;

  /// Where it starts.
  final Position? start;

  /// The JSON of a message.
  Map toJson() => {'end': end?.toJson(), 'start': start?.toJson()};
  @override
  int get hashCode {
    var hash = 682876634;
    hash = _hashCombine(hash, _deepHashCode(end));
    hash = _hashCombine(hash, _deepHashCode(start));
    return _hashComplete(hash);
  }

  @override
  bool operator ==(Object other) =>
      other is Range && end == other.end && start == other.start;
}

/// Builds a [Range].
class Range$Builder {
  Range$Builder._();

  /// The value for [Range.end].
  Position? end;

  /// The value for [Range.start].
  Position? start;
}

/// What a request for references is to include.
class ReferenceContext {
  ReferenceContext._(this.includeDeclaration);

  /// Creates a [ReferenceContext] with the values that [init] sets.
  factory ReferenceContext(void Function(ReferenceContext$Builder) init) {
    final b = ReferenceContext$Builder._();
    init(b);
    return ReferenceContext._(b.includeDeclaration);
  }

  /// Reads a [ReferenceContext] from the JSON of a message.
  factory ReferenceContext.fromJson(Map params) => ReferenceContext._(
    params.containsKey('includeDeclaration') &&
            params['includeDeclaration'] != null
        ? (params['includeDeclaration'] as bool?)
        : null,
  );

  /// Whether to include the declaration of the symbol.
  final bool? includeDeclaration;

  /// The JSON of a message.
  Map toJson() => {'includeDeclaration': includeDeclaration};
  @override
  int get hashCode {
    var hash = 82198676;
    hash = _hashCombine(hash, _deepHashCode(includeDeclaration));
    return _hashComplete(hash);
  }

  @override
  bool operator ==(Object other) =>
      other is ReferenceContext &&
      includeDeclaration == other.includeDeclaration;
}

/// Builds a [ReferenceContext].
class ReferenceContext$Builder {
  ReferenceContext$Builder._();

  /// The value for [ReferenceContext.includeDeclaration].
  bool? includeDeclaration;
}

/// What the server wants to know when a document is saved.
class SaveOptions {
  SaveOptions._(this.includeText);

  /// Creates a [SaveOptions] with the values that [init] sets.
  factory SaveOptions(void Function(SaveOptions$Builder) init) {
    final b = SaveOptions$Builder._();
    init(b);
    return SaveOptions._(b.includeText);
  }

  /// Reads a [SaveOptions] from the JSON of a message.
  factory SaveOptions.fromJson(Map params) => SaveOptions._(
    params.containsKey('includeText') && params['includeText'] != null
        ? (params['includeText'] as bool?)
        : null,
  );

  /// Whether to send the text of the document too.
  final bool? includeText;

  /// The JSON of a message.
  Map toJson() => {'includeText': includeText};
  @override
  int get hashCode {
    var hash = 11958891;
    hash = _hashCombine(hash, _deepHashCode(includeText));
    return _hashComplete(hash);
  }

  @override
  bool operator ==(Object other) =>
      other is SaveOptions && includeText == other.includeText;
}

/// Builds a [SaveOptions].
class SaveOptions$Builder {
  SaveOptions$Builder._();

  /// The value for [SaveOptions.includeText].
  bool? includeText;
}

/// What the server supports.
class ServerCapabilities {
  ServerCapabilities._(
    this.codeActionProvider,
    this.codeLensProvider,
    this.completionProvider,
    this.definitionProvider,
    this.documentFormattingProvider,
    this.documentHighlightProvider,
    this.documentLinkProvider,
    this.documentOnTypeFormattingProvider,
    this.documentRangeFormattingProvider,
    this.documentSymbolProvider,
    this.executeCommandProvider,
    this.hoverProvider,
    this.implementationProvider,
    this.referencesProvider,
    this.renameProvider,
    this.signatureHelpProvider,
    this.textDocumentSync,
    this.workspaceSymbolProvider,
  );

  /// Creates a [ServerCapabilities] with the values that [init] sets.
  factory ServerCapabilities(void Function(ServerCapabilities$Builder) init) {
    final b = ServerCapabilities$Builder._();
    init(b);
    return ServerCapabilities._(
      b.codeActionProvider,
      b.codeLensProvider,
      b.completionProvider,
      b.definitionProvider,
      b.documentFormattingProvider,
      b.documentHighlightProvider,
      b.documentLinkProvider,
      b.documentOnTypeFormattingProvider,
      b.documentRangeFormattingProvider,
      b.documentSymbolProvider,
      b.executeCommandProvider,
      b.hoverProvider,
      b.implementationProvider,
      b.referencesProvider,
      b.renameProvider,
      b.signatureHelpProvider,
      b.textDocumentSync,
      b.workspaceSymbolProvider,
    );
  }

  /// Reads a [ServerCapabilities] from the JSON of a message.
  factory ServerCapabilities.fromJson(Map params) => ServerCapabilities._(
    params.containsKey('codeActionProvider') &&
            params['codeActionProvider'] != null
        ? (params['codeActionProvider'] as bool?)
        : null,
    params.containsKey('codeLensProvider') && params['codeLensProvider'] != null
        ? CodeLensOptions.fromJson((params['codeLensProvider'] as Map))
        : null,
    params.containsKey('completionProvider') &&
            params['completionProvider'] != null
        ? CompletionOptions.fromJson((params['completionProvider'] as Map))
        : null,
    params.containsKey('definitionProvider') &&
            params['definitionProvider'] != null
        ? (params['definitionProvider'] as bool?)
        : null,
    params.containsKey('documentFormattingProvider') &&
            params['documentFormattingProvider'] != null
        ? (params['documentFormattingProvider'] as bool?)
        : null,
    params.containsKey('documentHighlightProvider') &&
            params['documentHighlightProvider'] != null
        ? (params['documentHighlightProvider'] as bool?)
        : null,
    params.containsKey('documentLinkProvider') &&
            params['documentLinkProvider'] != null
        ? DocumentLinkOptions.fromJson((params['documentLinkProvider'] as Map))
        : null,
    params.containsKey('documentOnTypeFormattingProvider') &&
            params['documentOnTypeFormattingProvider'] != null
        ? DocumentOnTypeFormattingOptions.fromJson(
            (params['documentOnTypeFormattingProvider'] as Map),
          )
        : null,
    params.containsKey('documentRangeFormattingProvider') &&
            params['documentRangeFormattingProvider'] != null
        ? (params['documentRangeFormattingProvider'] as bool?)
        : null,
    params.containsKey('documentSymbolProvider') &&
            params['documentSymbolProvider'] != null
        ? (params['documentSymbolProvider'] as bool?)
        : null,
    params.containsKey('executeCommandProvider') &&
            params['executeCommandProvider'] != null
        ? ExecuteCommandOptions.fromJson(
            (params['executeCommandProvider'] as Map),
          )
        : null,
    params.containsKey('hoverProvider') && params['hoverProvider'] != null
        ? (params['hoverProvider'] as bool?)
        : null,
    params.containsKey('implementationProvider') &&
            params['implementationProvider'] != null
        ? (params['implementationProvider'] as bool?)
        : null,
    params.containsKey('referencesProvider') &&
            params['referencesProvider'] != null
        ? (params['referencesProvider'] as bool?)
        : null,
    params.containsKey('renameProvider') && params['renameProvider'] != null
        ? (params['renameProvider'] as bool?)
        : null,
    params.containsKey('signatureHelpProvider') &&
            params['signatureHelpProvider'] != null
        ? SignatureHelpOptions.fromJson(
            (params['signatureHelpProvider'] as Map),
          )
        : null,
    params.containsKey('textDocumentSync') && params['textDocumentSync'] != null
        ? TextDocumentSyncOptions.fromJson((params['textDocumentSync'] as Map))
        : null,
    params.containsKey('workspaceSymbolProvider') &&
            params['workspaceSymbolProvider'] != null
        ? (params['workspaceSymbolProvider'] as bool?)
        : null,
  );

  /// Whether it gives code actions.
  final bool? codeActionProvider;

  /// What it supports of code lenses, or `null` if nothing.
  final CodeLensOptions? codeLensProvider;

  /// What it supports of completion, or `null` if nothing.
  final CompletionOptions? completionProvider;

  /// Whether it finds definitions.
  final bool? definitionProvider;

  /// Whether it formats documents.
  final bool? documentFormattingProvider;

  /// Whether it highlights symbols.
  final bool? documentHighlightProvider;

  /// What it supports of links, or `null` if nothing.
  final DocumentLinkOptions? documentLinkProvider;

  /// When it formats a document while it is typed, or `null` if never.
  final DocumentOnTypeFormattingOptions? documentOnTypeFormattingProvider;

  /// Whether it formats a part of a document.
  final bool? documentRangeFormattingProvider;

  /// Whether it lists the symbols of a document.
  final bool? documentSymbolProvider;

  /// The commands it can run, or `null` if none.
  final ExecuteCommandOptions? executeCommandProvider;

  /// Whether it gives hovers.
  final bool? hoverProvider;

  /// Whether it finds implementations.
  final bool? implementationProvider;

  /// Whether it finds references.
  final bool? referencesProvider;

  /// Whether it renames symbols.
  final bool? renameProvider;

  /// What it supports of help with signatures, or `null` if nothing.
  final SignatureHelpOptions? signatureHelpProvider;

  /// What it wants to know about open documents.
  final TextDocumentSyncOptions? textDocumentSync;

  /// Whether it lists the symbols of the workspace.
  final bool? workspaceSymbolProvider;

  /// The JSON of a message.
  Map toJson() => {
    'codeActionProvider': codeActionProvider,
    'codeLensProvider': codeLensProvider?.toJson(),
    'completionProvider': completionProvider?.toJson(),
    'definitionProvider': definitionProvider,
    'documentFormattingProvider': documentFormattingProvider,
    'documentHighlightProvider': documentHighlightProvider,
    'documentLinkProvider': documentLinkProvider?.toJson(),
    'documentOnTypeFormattingProvider': documentOnTypeFormattingProvider
        ?.toJson(),
    'documentRangeFormattingProvider': documentRangeFormattingProvider,
    'documentSymbolProvider': documentSymbolProvider,
    'executeCommandProvider': executeCommandProvider?.toJson(),
    'hoverProvider': hoverProvider,
    'implementationProvider': implementationProvider,
    'referencesProvider': referencesProvider,
    'renameProvider': renameProvider,
    'signatureHelpProvider': signatureHelpProvider?.toJson(),
    'textDocumentSync': textDocumentSync?.toJson(),
    'workspaceSymbolProvider': workspaceSymbolProvider,
  };
  @override
  int get hashCode {
    var hash = 659932873;
    hash = _hashCombine(hash, _deepHashCode(codeActionProvider));
    hash = _hashCombine(hash, _deepHashCode(codeLensProvider));
    hash = _hashCombine(hash, _deepHashCode(completionProvider));
    hash = _hashCombine(hash, _deepHashCode(definitionProvider));
    hash = _hashCombine(hash, _deepHashCode(documentFormattingProvider));
    hash = _hashCombine(hash, _deepHashCode(documentHighlightProvider));
    hash = _hashCombine(hash, _deepHashCode(documentLinkProvider));
    hash = _hashCombine(hash, _deepHashCode(documentOnTypeFormattingProvider));
    hash = _hashCombine(hash, _deepHashCode(documentRangeFormattingProvider));
    hash = _hashCombine(hash, _deepHashCode(documentSymbolProvider));
    hash = _hashCombine(hash, _deepHashCode(executeCommandProvider));
    hash = _hashCombine(hash, _deepHashCode(hoverProvider));
    hash = _hashCombine(hash, _deepHashCode(implementationProvider));
    hash = _hashCombine(hash, _deepHashCode(referencesProvider));
    hash = _hashCombine(hash, _deepHashCode(renameProvider));
    hash = _hashCombine(hash, _deepHashCode(signatureHelpProvider));
    hash = _hashCombine(hash, _deepHashCode(textDocumentSync));
    hash = _hashCombine(hash, _deepHashCode(workspaceSymbolProvider));
    return _hashComplete(hash);
  }

  @override
  bool operator ==(Object other) =>
      other is ServerCapabilities &&
      codeActionProvider == other.codeActionProvider &&
      codeLensProvider == other.codeLensProvider &&
      completionProvider == other.completionProvider &&
      definitionProvider == other.definitionProvider &&
      documentFormattingProvider == other.documentFormattingProvider &&
      documentHighlightProvider == other.documentHighlightProvider &&
      documentLinkProvider == other.documentLinkProvider &&
      documentOnTypeFormattingProvider ==
          other.documentOnTypeFormattingProvider &&
      documentRangeFormattingProvider ==
          other.documentRangeFormattingProvider &&
      documentSymbolProvider == other.documentSymbolProvider &&
      executeCommandProvider == other.executeCommandProvider &&
      hoverProvider == other.hoverProvider &&
      implementationProvider == other.implementationProvider &&
      referencesProvider == other.referencesProvider &&
      renameProvider == other.renameProvider &&
      signatureHelpProvider == other.signatureHelpProvider &&
      textDocumentSync == other.textDocumentSync &&
      workspaceSymbolProvider == other.workspaceSymbolProvider;
}

/// Builds a [ServerCapabilities].
class ServerCapabilities$Builder {
  ServerCapabilities$Builder._();

  /// The value for [ServerCapabilities.codeActionProvider].
  bool? codeActionProvider;

  /// The value for [ServerCapabilities.codeLensProvider].
  CodeLensOptions? codeLensProvider;

  /// The value for [ServerCapabilities.completionProvider].
  CompletionOptions? completionProvider;

  /// The value for [ServerCapabilities.definitionProvider].
  bool? definitionProvider;

  /// The value for [ServerCapabilities.documentFormattingProvider].
  bool? documentFormattingProvider;

  /// The value for [ServerCapabilities.documentHighlightProvider].
  bool? documentHighlightProvider;

  /// The value for [ServerCapabilities.documentLinkProvider].
  DocumentLinkOptions? documentLinkProvider;

  /// The value for [ServerCapabilities.documentOnTypeFormattingProvider].
  DocumentOnTypeFormattingOptions? documentOnTypeFormattingProvider;

  /// The value for [ServerCapabilities.documentRangeFormattingProvider].
  bool? documentRangeFormattingProvider;

  /// The value for [ServerCapabilities.documentSymbolProvider].
  bool? documentSymbolProvider;

  /// The value for [ServerCapabilities.executeCommandProvider].
  ExecuteCommandOptions? executeCommandProvider;

  /// The value for [ServerCapabilities.hoverProvider].
  bool? hoverProvider;

  /// The value for [ServerCapabilities.implementationProvider].
  bool? implementationProvider;

  /// The value for [ServerCapabilities.referencesProvider].
  bool? referencesProvider;

  /// The value for [ServerCapabilities.renameProvider].
  bool? renameProvider;

  /// The value for [ServerCapabilities.signatureHelpProvider].
  SignatureHelpOptions? signatureHelpProvider;

  /// The value for [ServerCapabilities.textDocumentSync].
  TextDocumentSyncOptions? textDocumentSync;

  /// The value for [ServerCapabilities.workspaceSymbolProvider].
  bool? workspaceSymbolProvider;
}

/// A message for the editor to show or log.
class ShowMessageParams {
  ShowMessageParams._(this.message, this.type);

  /// Creates a [ShowMessageParams] with the values that [init] sets.
  factory ShowMessageParams(void Function(ShowMessageParams$Builder) init) {
    final b = ShowMessageParams$Builder._();
    init(b);
    return ShowMessageParams._(b.message, b.type);
  }

  /// Reads a [ShowMessageParams] from the JSON of a message.
  factory ShowMessageParams.fromJson(Map params) => ShowMessageParams._(
    params.containsKey('message') && params['message'] != null
        ? (params['message'] as String?)
        : null,
    params.containsKey('type') && params['type'] != null
        ? MessageType.fromJson((params['type'] as int?))
        : null,
  );

  /// The text of the message.
  final String? message;

  /// How important the message is.
  final MessageType? type;

  /// The JSON of a message.
  Map toJson() => {'message': message, 'type': type?.toJson()};
  @override
  int get hashCode {
    var hash = 684261254;
    hash = _hashCombine(hash, _deepHashCode(message));
    hash = _hashCombine(hash, _deepHashCode(type));
    return _hashComplete(hash);
  }

  @override
  bool operator ==(Object other) =>
      other is ShowMessageParams &&
      message == other.message &&
      type == other.type;
}

/// Builds a [ShowMessageParams].
class ShowMessageParams$Builder {
  ShowMessageParams$Builder._();

  /// The value for [ShowMessageParams.message].
  String? message;

  /// The value for [ShowMessageParams.type].
  MessageType? type;
}

/// What the server supports of help with signatures.
class SignatureHelpOptions {
  SignatureHelpOptions._(this.triggerCharacters);

  /// Creates a [SignatureHelpOptions] with the values that [init] sets.
  factory SignatureHelpOptions(
    void Function(SignatureHelpOptions$Builder) init,
  ) {
    final b = SignatureHelpOptions$Builder._();
    init(b);
    return SignatureHelpOptions._(b.triggerCharacters);
  }

  /// Reads a [SignatureHelpOptions] from the JSON of a message.
  factory SignatureHelpOptions.fromJson(Map params) => SignatureHelpOptions._(
    params.containsKey('triggerCharacters') &&
            params['triggerCharacters'] != null
        ? (params['triggerCharacters'] as List).cast<String>()
        : null,
  );

  /// The characters that make the editor send a request when they are typed.
  final List<String>? triggerCharacters;

  /// The JSON of a message.
  Map toJson() => {'triggerCharacters': triggerCharacters};
  @override
  int get hashCode {
    var hash = 979113728;
    hash = _hashCombine(hash, _deepHashCode(triggerCharacters));
    return _hashComplete(hash);
  }

  @override
  bool operator ==(Object other) =>
      other is SignatureHelpOptions &&
      _deepEquals(triggerCharacters, other.triggerCharacters);
}

/// Builds a [SignatureHelpOptions].
class SignatureHelpOptions$Builder {
  SignatureHelpOptions$Builder._();

  /// The value for [SignatureHelpOptions.triggerCharacters].
  List<String>? triggerCharacters;
}

/// A symbol of a document, such as a class or a variable.
class SymbolInformation {
  SymbolInformation._(this.containerName, this.kind, this.location, this.name);

  /// Creates a [SymbolInformation] with the values that [init] sets.
  factory SymbolInformation(void Function(SymbolInformation$Builder) init) {
    final b = SymbolInformation$Builder._();
    init(b);
    return SymbolInformation._(b.containerName, b.kind, b.location, b.name);
  }

  /// Reads a [SymbolInformation] from the JSON of a message.
  factory SymbolInformation.fromJson(Map params) => SymbolInformation._(
    params.containsKey('containerName') && params['containerName'] != null
        ? (params['containerName'] as String?)
        : null,
    params.containsKey('kind') && params['kind'] != null
        ? SymbolKind.fromJson((params['kind'] as int?))
        : null,
    params.containsKey('location') && params['location'] != null
        ? Location.fromJson((params['location'] as Map))
        : null,
    params.containsKey('name') && params['name'] != null
        ? (params['name'] as String?)
        : null,
  );

  /// The name of what the symbol is in, such as its class.
  final String? containerName;

  /// The kind of the symbol.
  final SymbolKind? kind;

  /// Where the symbol is.
  final Location? location;

  /// The name of the symbol.
  final String? name;

  /// The JSON of a message.
  Map toJson() => {
    'containerName': containerName,
    'kind': kind?.toJson(),
    'location': location?.toJson(),
    'name': name,
  };
  @override
  int get hashCode {
    var hash = 260018179;
    hash = _hashCombine(hash, _deepHashCode(containerName));
    hash = _hashCombine(hash, _deepHashCode(kind));
    hash = _hashCombine(hash, _deepHashCode(location));
    hash = _hashCombine(hash, _deepHashCode(name));
    return _hashComplete(hash);
  }

  @override
  bool operator ==(Object other) =>
      other is SymbolInformation &&
      containerName == other.containerName &&
      kind == other.kind &&
      location == other.location &&
      name == other.name;
}

/// Builds a [SymbolInformation].
class SymbolInformation$Builder {
  SymbolInformation$Builder._();

  /// The value for [SymbolInformation.containerName].
  String? containerName;

  /// The value for [SymbolInformation.kind].
  SymbolKind? kind;

  /// The value for [SymbolInformation.location].
  Location? location;

  /// The value for [SymbolInformation.name].
  String? name;
}

/// The kind of a [SymbolInformation].
class SymbolKind {
  /// The [SymbolKind] of [value], as a message has it.
  factory SymbolKind.fromJson(int? value) {
    const values = {
      18: SymbolKind.array,
      17: SymbolKind.boolean,
      5: SymbolKind.classSymbol,
      14: SymbolKind.constant,
      9: SymbolKind.constructor,
      22: SymbolKind.enumMember,
      10: SymbolKind.enumSymbol,
      24: SymbolKind.event,
      8: SymbolKind.field,
      1: SymbolKind.file,
      12: SymbolKind.function,
      11: SymbolKind.interface,
      20: SymbolKind.key,
      6: SymbolKind.method,
      2: SymbolKind.module,
      3: SymbolKind.namespace,
      21: SymbolKind.nullSymbol,
      16: SymbolKind.number,
      19: SymbolKind.object,
      25: SymbolKind.operator,
      4: SymbolKind.package,
      7: SymbolKind.property,
      15: SymbolKind.string,
      23: SymbolKind.struct,
      26: SymbolKind.typeParameter,
      13: SymbolKind.variable,
    };
    return values[value!]!;
  }

  const SymbolKind._(this._value);

  /// An array.
  static const array = SymbolKind._(18);

  /// A boolean.
  static const boolean = SymbolKind._(17);

  /// A class.
  static const classSymbol = SymbolKind._(5);

  /// A constant.
  static const constant = SymbolKind._(14);

  /// A constructor.
  static const constructor = SymbolKind._(9);

  /// A value of an enum.
  static const enumMember = SymbolKind._(22);

  /// An enum.
  static const enumSymbol = SymbolKind._(10);

  /// An event.
  static const event = SymbolKind._(24);

  /// A field.
  static const field = SymbolKind._(8);

  /// A file.
  static const file = SymbolKind._(1);

  /// A function.
  static const function = SymbolKind._(12);

  /// An interface.
  static const interface = SymbolKind._(11);

  /// A key.
  static const key = SymbolKind._(20);

  /// A method.
  static const method = SymbolKind._(6);

  /// A module.
  static const module = SymbolKind._(2);

  /// A namespace.
  static const namespace = SymbolKind._(3);

  /// A `null`.
  static const nullSymbol = SymbolKind._(21);

  /// A number.
  static const number = SymbolKind._(16);

  /// An object.
  static const object = SymbolKind._(19);

  /// An operator.
  static const operator = SymbolKind._(25);

  /// A package.
  static const package = SymbolKind._(4);

  /// A property.
  static const property = SymbolKind._(7);

  /// A string.
  static const string = SymbolKind._(15);

  /// A struct.
  static const struct = SymbolKind._(23);

  /// A type parameter.
  static const typeParameter = SymbolKind._(26);

  /// A variable.
  static const variable = SymbolKind._(13);

  final int _value;

  /// The value that a message has.
  int toJson() => _value;
}

/// What the editor tells the server about open documents.
class SynchronizationCapabilities {
  SynchronizationCapabilities._(
    this.didSave,
    this.dynamicRegistration,
    this.willSave,
    this.willSaveWaitUntil,
  );

  /// Creates a [SynchronizationCapabilities] with the values that [init] sets.
  factory SynchronizationCapabilities(
    void Function(SynchronizationCapabilities$Builder) init,
  ) {
    final b = SynchronizationCapabilities$Builder._();
    init(b);
    return SynchronizationCapabilities._(
      b.didSave,
      b.dynamicRegistration,
      b.willSave,
      b.willSaveWaitUntil,
    );
  }

  /// Reads a [SynchronizationCapabilities] from the JSON of a message.
  factory SynchronizationCapabilities.fromJson(Map params) =>
      SynchronizationCapabilities._(
        params.containsKey('didSave') && params['didSave'] != null
            ? (params['didSave'] as bool?)
            : null,
        params.containsKey('dynamicRegistration') &&
                params['dynamicRegistration'] != null
            ? (params['dynamicRegistration'] as bool?)
            : null,
        params.containsKey('willSave') && params['willSave'] != null
            ? (params['willSave'] as bool?)
            : null,
        params.containsKey('willSaveWaitUntil') &&
                params['willSaveWaitUntil'] != null
            ? (params['willSaveWaitUntil'] as bool?)
            : null,
      );

  /// Whether it tells when a document was saved.
  final bool? didSave;

  /// Whether the feature can be registered after the start.
  final bool? dynamicRegistration;

  /// Whether it tells before a document is saved.
  final bool? willSave;

  /// Whether it waits for edits of the server before a document is saved.
  final bool? willSaveWaitUntil;

  /// The JSON of a message.
  Map toJson() => {
    'didSave': didSave,
    'dynamicRegistration': dynamicRegistration,
    'willSave': willSave,
    'willSaveWaitUntil': willSaveWaitUntil,
  };
  @override
  int get hashCode {
    var hash = 1050620504;
    hash = _hashCombine(hash, _deepHashCode(didSave));
    hash = _hashCombine(hash, _deepHashCode(dynamicRegistration));
    hash = _hashCombine(hash, _deepHashCode(willSave));
    hash = _hashCombine(hash, _deepHashCode(willSaveWaitUntil));
    return _hashComplete(hash);
  }

  @override
  bool operator ==(Object other) =>
      other is SynchronizationCapabilities &&
      didSave == other.didSave &&
      dynamicRegistration == other.dynamicRegistration &&
      willSave == other.willSave &&
      willSaveWaitUntil == other.willSaveWaitUntil;
}

/// Builds a [SynchronizationCapabilities].
class SynchronizationCapabilities$Builder {
  SynchronizationCapabilities$Builder._();

  /// The value for [SynchronizationCapabilities.didSave].
  bool? didSave;

  /// The value for [SynchronizationCapabilities.dynamicRegistration].
  bool? dynamicRegistration;

  /// The value for [SynchronizationCapabilities.willSave].
  bool? willSave;

  /// The value for [SynchronizationCapabilities.willSaveWaitUntil].
  bool? willSaveWaitUntil;
}

/// What the editor supports for documents.
class TextDocumentClientCapabilities {
  TextDocumentClientCapabilities._(
    this.codeAction,
    this.codeLens,
    this.completion,
    this.definition,
    this.documentHighlight,
    this.documentLink,
    this.documentSymbol,
    this.formatting,
    this.hover,
    this.onTypeFormatting,
    this.references,
    this.rename,
    this.synchronization,
  );

  /// Creates a [TextDocumentClientCapabilities] with the values that [init]
  /// sets.
  factory TextDocumentClientCapabilities(
    void Function(TextDocumentClientCapabilities$Builder) init,
  ) {
    final b = TextDocumentClientCapabilities$Builder._();
    init(b);
    return TextDocumentClientCapabilities._(
      b.codeAction,
      b.codeLens,
      b.completion,
      b.definition,
      b.documentHighlight,
      b.documentLink,
      b.documentSymbol,
      b.formatting,
      b.hover,
      b.onTypeFormatting,
      b.references,
      b.rename,
      b.synchronization,
    );
  }

  /// Reads a [TextDocumentClientCapabilities] from the JSON of a message.
  factory TextDocumentClientCapabilities.fromJson(
    Map params,
  ) => TextDocumentClientCapabilities._(
    params.containsKey('codeAction') && params['codeAction'] != null
        ? CodeActionCapabilities.fromJson((params['codeAction'] as Map))
        : null,
    params.containsKey('codeLens') && params['codeLens'] != null
        ? DynamicRegistrationCapability.fromJson((params['codeLens'] as Map))
        : null,
    params.containsKey('completion') && params['completion'] != null
        ? CompletionCapabilities.fromJson((params['completion'] as Map))
        : null,
    params.containsKey('definition') && params['definition'] != null
        ? DynamicRegistrationCapability.fromJson((params['definition'] as Map))
        : null,
    params.containsKey('documentHighlight') &&
            params['documentHighlight'] != null
        ? DynamicRegistrationCapability.fromJson(
            (params['documentHighlight'] as Map),
          )
        : null,
    params.containsKey('documentLink') && params['documentLink'] != null
        ? DynamicRegistrationCapability.fromJson(
            (params['documentLink'] as Map),
          )
        : null,
    params.containsKey('documentSymbol') && params['documentSymbol'] != null
        ? DynamicRegistrationCapability.fromJson(
            (params['documentSymbol'] as Map),
          )
        : null,
    params.containsKey('formatting') && params['formatting'] != null
        ? DynamicRegistrationCapability.fromJson((params['formatting'] as Map))
        : null,
    params.containsKey('hover') && params['hover'] != null
        ? HoverCapabilities.fromJson((params['hover'] as Map))
        : null,
    params.containsKey('onTypeFormatting') && params['onTypeFormatting'] != null
        ? DynamicRegistrationCapability.fromJson(
            (params['onTypeFormatting'] as Map),
          )
        : null,
    params.containsKey('references') && params['references'] != null
        ? DynamicRegistrationCapability.fromJson((params['references'] as Map))
        : null,
    params.containsKey('rename') && params['rename'] != null
        ? DynamicRegistrationCapability.fromJson((params['rename'] as Map))
        : null,
    params.containsKey('synchronization') && params['synchronization'] != null
        ? SynchronizationCapabilities.fromJson(
            (params['synchronization'] as Map),
          )
        : null,
  );

  /// What it supports of code actions.
  final CodeActionCapabilities? codeAction;

  /// What it supports of code lenses.
  final DynamicRegistrationCapability? codeLens;

  /// What it supports of completion.
  final CompletionCapabilities? completion;

  /// What it supports of definitions.
  final DynamicRegistrationCapability? definition;

  /// What it supports of highlights.
  final DynamicRegistrationCapability? documentHighlight;

  /// What it supports of links in documents.
  final DynamicRegistrationCapability? documentLink;

  /// What it supports of the symbols of a document.
  final DynamicRegistrationCapability? documentSymbol;

  /// What it supports of formatting.
  final DynamicRegistrationCapability? formatting;

  /// What it supports of hovers.
  final HoverCapabilities? hover;

  /// What it supports of formatting while typing.
  final DynamicRegistrationCapability? onTypeFormatting;

  /// What it supports of references.
  final DynamicRegistrationCapability? references;

  /// What it supports of renaming.
  final DynamicRegistrationCapability? rename;

  /// What it tells about open documents.
  final SynchronizationCapabilities? synchronization;

  /// The JSON of a message.
  Map toJson() => {
    'codeAction': codeAction?.toJson(),
    'codeLens': codeLens?.toJson(),
    'completion': completion?.toJson(),
    'definition': definition?.toJson(),
    'documentHighlight': documentHighlight?.toJson(),
    'documentLink': documentLink?.toJson(),
    'documentSymbol': documentSymbol?.toJson(),
    'formatting': formatting?.toJson(),
    'hover': hover?.toJson(),
    'onTypeFormatting': onTypeFormatting?.toJson(),
    'references': references?.toJson(),
    'rename': rename?.toJson(),
    'synchronization': synchronization?.toJson(),
  };
  @override
  int get hashCode {
    var hash = 242077660;
    hash = _hashCombine(hash, _deepHashCode(codeAction));
    hash = _hashCombine(hash, _deepHashCode(codeLens));
    hash = _hashCombine(hash, _deepHashCode(completion));
    hash = _hashCombine(hash, _deepHashCode(definition));
    hash = _hashCombine(hash, _deepHashCode(documentHighlight));
    hash = _hashCombine(hash, _deepHashCode(documentLink));
    hash = _hashCombine(hash, _deepHashCode(documentSymbol));
    hash = _hashCombine(hash, _deepHashCode(formatting));
    hash = _hashCombine(hash, _deepHashCode(hover));
    hash = _hashCombine(hash, _deepHashCode(onTypeFormatting));
    hash = _hashCombine(hash, _deepHashCode(references));
    hash = _hashCombine(hash, _deepHashCode(rename));
    hash = _hashCombine(hash, _deepHashCode(synchronization));
    return _hashComplete(hash);
  }

  @override
  bool operator ==(Object other) =>
      other is TextDocumentClientCapabilities &&
      codeAction == other.codeAction &&
      codeLens == other.codeLens &&
      completion == other.completion &&
      definition == other.definition &&
      documentHighlight == other.documentHighlight &&
      documentLink == other.documentLink &&
      documentSymbol == other.documentSymbol &&
      formatting == other.formatting &&
      hover == other.hover &&
      onTypeFormatting == other.onTypeFormatting &&
      references == other.references &&
      rename == other.rename &&
      synchronization == other.synchronization;
}

/// Builds a [TextDocumentClientCapabilities].
class TextDocumentClientCapabilities$Builder {
  TextDocumentClientCapabilities$Builder._();

  /// The value for [TextDocumentClientCapabilities.codeAction].
  CodeActionCapabilities? codeAction;

  /// The value for [TextDocumentClientCapabilities.codeLens].
  DynamicRegistrationCapability? codeLens;

  /// The value for [TextDocumentClientCapabilities.completion].
  CompletionCapabilities? completion;

  /// The value for [TextDocumentClientCapabilities.definition].
  DynamicRegistrationCapability? definition;

  /// The value for [TextDocumentClientCapabilities.documentHighlight].
  DynamicRegistrationCapability? documentHighlight;

  /// The value for [TextDocumentClientCapabilities.documentLink].
  DynamicRegistrationCapability? documentLink;

  /// The value for [TextDocumentClientCapabilities.documentSymbol].
  DynamicRegistrationCapability? documentSymbol;

  /// The value for [TextDocumentClientCapabilities.formatting].
  DynamicRegistrationCapability? formatting;

  /// The value for [TextDocumentClientCapabilities.hover].
  HoverCapabilities? hover;

  /// The value for [TextDocumentClientCapabilities.onTypeFormatting].
  DynamicRegistrationCapability? onTypeFormatting;

  /// The value for [TextDocumentClientCapabilities.references].
  DynamicRegistrationCapability? references;

  /// The value for [TextDocumentClientCapabilities.rename].
  DynamicRegistrationCapability? rename;

  /// The value for [TextDocumentClientCapabilities.synchronization].
  SynchronizationCapabilities? synchronization;
}

/// A change of the text of a document.
class TextDocumentContentChangeEvent {
  TextDocumentContentChangeEvent._(this.range, this.rangeLength, this.text);

  /// Creates a [TextDocumentContentChangeEvent] with the values that [init]
  /// sets.
  factory TextDocumentContentChangeEvent(
    void Function(TextDocumentContentChangeEvent$Builder) init,
  ) {
    final b = TextDocumentContentChangeEvent$Builder._();
    init(b);
    return TextDocumentContentChangeEvent._(b.range, b.rangeLength, b.text);
  }

  /// Reads a [TextDocumentContentChangeEvent] from the JSON of a message.
  factory TextDocumentContentChangeEvent.fromJson(Map params) =>
      TextDocumentContentChangeEvent._(
        params.containsKey('range') && params['range'] != null
            ? Range.fromJson((params['range'] as Map))
            : null,
        params.containsKey('rangeLength') && params['rangeLength'] != null
            ? (params['rangeLength'] as int?)
            : null,
        params.containsKey('text') && params['text'] != null
            ? (params['text'] as String?)
            : null,
      );

  /// The part that was replaced, or `null` if [text] is the whole document.
  final Range? range;

  /// The length of the part that was replaced.
  final int? rangeLength;

  /// The new text.
  final String? text;

  /// The JSON of a message.
  Map toJson() => {
    'range': range?.toJson(),
    'rangeLength': rangeLength,
    'text': text,
  };
  @override
  int get hashCode {
    var hash = 180616113;
    hash = _hashCombine(hash, _deepHashCode(range));
    hash = _hashCombine(hash, _deepHashCode(rangeLength));
    hash = _hashCombine(hash, _deepHashCode(text));
    return _hashComplete(hash);
  }

  @override
  bool operator ==(Object other) =>
      other is TextDocumentContentChangeEvent &&
      range == other.range &&
      rangeLength == other.rangeLength &&
      text == other.text;
}

/// Builds a [TextDocumentContentChangeEvent].
class TextDocumentContentChangeEvent$Builder {
  TextDocumentContentChangeEvent$Builder._();

  /// The value for [TextDocumentContentChangeEvent.range].
  Range? range;

  /// The value for [TextDocumentContentChangeEvent.rangeLength].
  int? rangeLength;

  /// The value for [TextDocumentContentChangeEvent.text].
  String? text;
}

/// Names a document.
class TextDocumentIdentifier {
  TextDocumentIdentifier._(this.uri);

  /// Creates a [TextDocumentIdentifier] with the values that [init] sets.
  factory TextDocumentIdentifier(
    void Function(TextDocumentIdentifier$Builder) init,
  ) {
    final b = TextDocumentIdentifier$Builder._();
    init(b);
    return TextDocumentIdentifier._(b.uri);
  }

  /// Reads a [TextDocumentIdentifier] from the JSON of a message.
  factory TextDocumentIdentifier.fromJson(Map params) =>
      TextDocumentIdentifier._(
        params.containsKey('uri') && params['uri'] != null
            ? (params['uri'] as String?)
            : null,
      );

  /// The URI of the document.
  final String? uri;

  /// The JSON of a message.
  Map toJson() => {'uri': uri};
  @override
  int get hashCode {
    var hash = 553241737;
    hash = _hashCombine(hash, _deepHashCode(uri));
    return _hashComplete(hash);
  }

  @override
  bool operator ==(Object other) =>
      other is TextDocumentIdentifier && uri == other.uri;
}

/// Builds a [TextDocumentIdentifier].
class TextDocumentIdentifier$Builder {
  TextDocumentIdentifier$Builder._();

  /// The value for [TextDocumentIdentifier.uri].
  String? uri;
}

/// A document that the editor opened, with its text.
class TextDocumentItem {
  TextDocumentItem._(this.languageId, this.text, this.uri, this.version);

  /// Creates a [TextDocumentItem] with the values that [init] sets.
  factory TextDocumentItem(void Function(TextDocumentItem$Builder) init) {
    final b = TextDocumentItem$Builder._();
    init(b);
    return TextDocumentItem._(b.languageId, b.text, b.uri, b.version);
  }

  /// Reads a [TextDocumentItem] from the JSON of a message.
  factory TextDocumentItem.fromJson(Map params) => TextDocumentItem._(
    params.containsKey('languageId') && params['languageId'] != null
        ? (params['languageId'] as String?)
        : null,
    params.containsKey('text') && params['text'] != null
        ? (params['text'] as String?)
        : null,
    params.containsKey('uri') && params['uri'] != null
        ? (params['uri'] as String?)
        : null,
    params.containsKey('version') && params['version'] != null
        ? (params['version'] as int?)
        : null,
  );

  /// The language of the document, as the editor names it.
  final String? languageId;

  /// The text of the document.
  final String? text;

  /// The URI of the document.
  final String? uri;

  /// The version of the document, which grows with each change.
  final int? version;

  /// The JSON of a message.
  Map toJson() => {
    'languageId': languageId,
    'text': text,
    'uri': uri,
    'version': version,
  };
  @override
  int get hashCode {
    var hash = 448755309;
    hash = _hashCombine(hash, _deepHashCode(languageId));
    hash = _hashCombine(hash, _deepHashCode(text));
    hash = _hashCombine(hash, _deepHashCode(uri));
    hash = _hashCombine(hash, _deepHashCode(version));
    return _hashComplete(hash);
  }

  @override
  bool operator ==(Object other) =>
      other is TextDocumentItem &&
      languageId == other.languageId &&
      text == other.text &&
      uri == other.uri &&
      version == other.version;
}

/// Builds a [TextDocumentItem].
class TextDocumentItem$Builder {
  TextDocumentItem$Builder._();

  /// The value for [TextDocumentItem.languageId].
  String? languageId;

  /// The value for [TextDocumentItem.text].
  String? text;

  /// The value for [TextDocumentItem.uri].
  String? uri;

  /// The value for [TextDocumentItem.version].
  int? version;
}

/// How the editor sends the changes of a document.
class TextDocumentSyncKind {
  /// The [TextDocumentSyncKind] of [value], as a message has it.
  factory TextDocumentSyncKind.fromJson(int? value) {
    const values = {
      1: TextDocumentSyncKind.full,
      2: TextDocumentSyncKind.incremental,
      0: TextDocumentSyncKind.none,
    };
    return values[value!]!;
  }

  const TextDocumentSyncKind._(this._value);

  /// The whole document is sent after each change.
  static const full = TextDocumentSyncKind._(1);

  /// Only the parts that changed are sent.
  static const incremental = TextDocumentSyncKind._(2);

  /// Changes are not sent.
  static const none = TextDocumentSyncKind._(0);

  final int _value;

  /// The value that a message has.
  int toJson() => _value;
}

/// What the server wants to know about open documents.
class TextDocumentSyncOptions {
  TextDocumentSyncOptions._(
    this.change,
    this.openClose,
    this.save,
    this.willSave,
    this.willSaveWaitUntil,
  );

  /// Creates a [TextDocumentSyncOptions] with the values that [init] sets.
  factory TextDocumentSyncOptions(
    void Function(TextDocumentSyncOptions$Builder) init,
  ) {
    final b = TextDocumentSyncOptions$Builder._();
    init(b);
    return TextDocumentSyncOptions._(
      b.change,
      b.openClose,
      b.save,
      b.willSave,
      b.willSaveWaitUntil,
    );
  }

  /// Reads a [TextDocumentSyncOptions] from the JSON of a message.
  factory TextDocumentSyncOptions.fromJson(Map params) =>
      TextDocumentSyncOptions._(
        params.containsKey('change') && params['change'] != null
            ? TextDocumentSyncKind.fromJson((params['change'] as int?))
            : null,
        params.containsKey('openClose') && params['openClose'] != null
            ? (params['openClose'] as bool?)
            : null,
        params.containsKey('save') && params['save'] != null
            ? SaveOptions.fromJson((params['save'] as Map))
            : null,
        params.containsKey('willSave') && params['willSave'] != null
            ? (params['willSave'] as bool?)
            : null,
        params.containsKey('willSaveWaitUntil') &&
                params['willSaveWaitUntil'] != null
            ? (params['willSaveWaitUntil'] as bool?)
            : null,
      );

  /// How changes are to be sent.
  final TextDocumentSyncKind? change;

  /// Whether to tell when a document is opened or closed.
  final bool? openClose;

  /// What to send when a document is saved.
  final SaveOptions? save;

  /// Whether to tell before a document is saved.
  final bool? willSave;

  /// Whether to wait for edits of the server before a document is saved.
  final bool? willSaveWaitUntil;

  /// The JSON of a message.
  Map toJson() => {
    'change': change?.toJson(),
    'openClose': openClose,
    'save': save?.toJson(),
    'willSave': willSave,
    'willSaveWaitUntil': willSaveWaitUntil,
  };
  @override
  int get hashCode {
    var hash = 541969480;
    hash = _hashCombine(hash, _deepHashCode(change));
    hash = _hashCombine(hash, _deepHashCode(openClose));
    hash = _hashCombine(hash, _deepHashCode(save));
    hash = _hashCombine(hash, _deepHashCode(willSave));
    hash = _hashCombine(hash, _deepHashCode(willSaveWaitUntil));
    return _hashComplete(hash);
  }

  @override
  bool operator ==(Object other) =>
      other is TextDocumentSyncOptions &&
      change == other.change &&
      openClose == other.openClose &&
      save == other.save &&
      willSave == other.willSave &&
      willSaveWaitUntil == other.willSaveWaitUntil;
}

/// Builds a [TextDocumentSyncOptions].
class TextDocumentSyncOptions$Builder {
  TextDocumentSyncOptions$Builder._();

  /// The value for [TextDocumentSyncOptions.change].
  TextDocumentSyncKind? change;

  /// The value for [TextDocumentSyncOptions.openClose].
  bool? openClose;

  /// The value for [TextDocumentSyncOptions.save].
  SaveOptions? save;

  /// The value for [TextDocumentSyncOptions.willSave].
  bool? willSave;

  /// The value for [TextDocumentSyncOptions.willSaveWaitUntil].
  bool? willSaveWaitUntil;
}

/// A change of a part of a document.
class TextEdit {
  TextEdit._(this.newText, this.range);

  /// Creates a [TextEdit] with the values that [init] sets.
  factory TextEdit(void Function(TextEdit$Builder) init) {
    final b = TextEdit$Builder._();
    init(b);
    return TextEdit._(b.newText, b.range);
  }

  /// Reads a [TextEdit] from the JSON of a message.
  factory TextEdit.fromJson(Map params) => TextEdit._(
    params.containsKey('newText') && params['newText'] != null
        ? (params['newText'] as String?)
        : null,
    params.containsKey('range') && params['range'] != null
        ? Range.fromJson((params['range'] as Map))
        : null,
  );

  /// The text to put there.
  final String? newText;

  /// The part to replace, which is empty to insert text.
  final Range? range;

  /// The JSON of a message.
  Map toJson() => {'newText': newText, 'range': range?.toJson()};
  @override
  int get hashCode {
    var hash = 1034224162;
    hash = _hashCombine(hash, _deepHashCode(newText));
    hash = _hashCombine(hash, _deepHashCode(range));
    return _hashComplete(hash);
  }

  @override
  bool operator ==(Object other) =>
      other is TextEdit && newText == other.newText && range == other.range;
}

/// Builds a [TextEdit].
class TextEdit$Builder {
  TextEdit$Builder._();

  /// The value for [TextEdit.newText].
  String? newText;

  /// The value for [TextEdit.range].
  Range? range;
}

/// Names a version of a document.
class VersionedTextDocumentIdentifier {
  VersionedTextDocumentIdentifier._(this.uri, this.version);

  /// Creates a [VersionedTextDocumentIdentifier] with the values that [init]
  /// sets.
  factory VersionedTextDocumentIdentifier(
    void Function(VersionedTextDocumentIdentifier$Builder) init,
  ) {
    final b = VersionedTextDocumentIdentifier$Builder._();
    init(b);
    return VersionedTextDocumentIdentifier._(b.uri, b.version);
  }

  /// Reads a [VersionedTextDocumentIdentifier] from the JSON of a message.
  factory VersionedTextDocumentIdentifier.fromJson(Map params) =>
      VersionedTextDocumentIdentifier._(
        params.containsKey('uri') && params['uri'] != null
            ? (params['uri'] as String?)
            : null,
        params.containsKey('version') && params['version'] != null
            ? (params['version'] as int?)
            : null,
      );

  /// The URI of the document.
  final String? uri;

  /// The version of the document, which grows with each change.
  final int? version;

  /// The JSON of a message.
  Map toJson() => {'uri': uri, 'version': version};
  @override
  int get hashCode {
    var hash = 6046273;
    hash = _hashCombine(hash, _deepHashCode(uri));
    hash = _hashCombine(hash, _deepHashCode(version));
    return _hashComplete(hash);
  }

  @override
  bool operator ==(Object other) =>
      other is VersionedTextDocumentIdentifier &&
      uri == other.uri &&
      version == other.version;
}

/// Builds a [VersionedTextDocumentIdentifier].
class VersionedTextDocumentIdentifier$Builder {
  VersionedTextDocumentIdentifier$Builder._();

  /// The value for [VersionedTextDocumentIdentifier.uri].
  String? uri;

  /// The value for [VersionedTextDocumentIdentifier.version].
  int? version;
}

/// What the editor supports for the workspace.
class WorkspaceClientCapabilities {
  WorkspaceClientCapabilities._(
    this.applyEdit,
    this.didChangeConfiguration,
    this.didChangeWatchedFiles,
    this.executeCommand,
    this.symbol,
  );

  /// Creates a [WorkspaceClientCapabilities] with the values that [init] sets.
  factory WorkspaceClientCapabilities(
    void Function(WorkspaceClientCapabilities$Builder) init,
  ) {
    final b = WorkspaceClientCapabilities$Builder._();
    init(b);
    return WorkspaceClientCapabilities._(
      b.applyEdit,
      b.didChangeConfiguration,
      b.didChangeWatchedFiles,
      b.executeCommand,
      b.symbol,
    );
  }

  /// Reads a [WorkspaceClientCapabilities] from the JSON of a message.
  factory WorkspaceClientCapabilities.fromJson(Map params) =>
      WorkspaceClientCapabilities._(
        params.containsKey('applyEdit') && params['applyEdit'] != null
            ? (params['applyEdit'] as bool?)
            : null,
        params.containsKey('didChangeConfiguration') &&
                params['didChangeConfiguration'] != null
            ? DynamicRegistrationCapability.fromJson(
                (params['didChangeConfiguration'] as Map),
              )
            : null,
        params.containsKey('didChangeWatchedFiles') &&
                params['didChangeWatchedFiles'] != null
            ? DynamicRegistrationCapability.fromJson(
                (params['didChangeWatchedFiles'] as Map),
              )
            : null,
        params.containsKey('executeCommand') && params['executeCommand'] != null
            ? DynamicRegistrationCapability.fromJson(
                (params['executeCommand'] as Map),
              )
            : null,
        params.containsKey('symbol') && params['symbol'] != null
            ? DynamicRegistrationCapability.fromJson((params['symbol'] as Map))
            : null,
      );

  /// Whether it makes edits that the server asks for.
  final bool? applyEdit;

  /// What it supports of changes of the configuration.
  final DynamicRegistrationCapability? didChangeConfiguration;

  /// What it supports of changes of files.
  final DynamicRegistrationCapability? didChangeWatchedFiles;

  /// What it supports of commands of the server.
  final DynamicRegistrationCapability? executeCommand;

  /// What it supports of the symbols of the workspace.
  final DynamicRegistrationCapability? symbol;

  /// The JSON of a message.
  Map toJson() => {
    'applyEdit': applyEdit,
    'didChangeConfiguration': didChangeConfiguration?.toJson(),
    'didChangeWatchedFiles': didChangeWatchedFiles?.toJson(),
    'executeCommand': executeCommand?.toJson(),
    'symbol': symbol?.toJson(),
  };
  @override
  int get hashCode {
    var hash = 1031534926;
    hash = _hashCombine(hash, _deepHashCode(applyEdit));
    hash = _hashCombine(hash, _deepHashCode(didChangeConfiguration));
    hash = _hashCombine(hash, _deepHashCode(didChangeWatchedFiles));
    hash = _hashCombine(hash, _deepHashCode(executeCommand));
    hash = _hashCombine(hash, _deepHashCode(symbol));
    return _hashComplete(hash);
  }

  @override
  bool operator ==(Object other) =>
      other is WorkspaceClientCapabilities &&
      applyEdit == other.applyEdit &&
      didChangeConfiguration == other.didChangeConfiguration &&
      didChangeWatchedFiles == other.didChangeWatchedFiles &&
      executeCommand == other.executeCommand &&
      symbol == other.symbol;
}

/// Builds a [WorkspaceClientCapabilities].
class WorkspaceClientCapabilities$Builder {
  WorkspaceClientCapabilities$Builder._();

  /// The value for [WorkspaceClientCapabilities.applyEdit].
  bool? applyEdit;

  /// The value for [WorkspaceClientCapabilities.didChangeConfiguration].
  DynamicRegistrationCapability? didChangeConfiguration;

  /// The value for [WorkspaceClientCapabilities.didChangeWatchedFiles].
  DynamicRegistrationCapability? didChangeWatchedFiles;

  /// The value for [WorkspaceClientCapabilities.executeCommand].
  DynamicRegistrationCapability? executeCommand;

  /// The value for [WorkspaceClientCapabilities.symbol].
  DynamicRegistrationCapability? symbol;
}

/// Changes of documents.
class WorkspaceEdit {
  WorkspaceEdit._(this.changes);

  /// Creates a [WorkspaceEdit] with the values that [init] sets.
  factory WorkspaceEdit(void Function(WorkspaceEdit$Builder) init) {
    final b = WorkspaceEdit$Builder._();
    init(b);
    return WorkspaceEdit._(b.changes);
  }

  /// Reads a [WorkspaceEdit] from the JSON of a message.
  factory WorkspaceEdit.fromJson(Map params) => WorkspaceEdit._(
    params.containsKey('changes') && params['changes'] != null
        ? (params['changes'] as Map).map(
            (k, v) => MapEntry<String, List<TextEdit>>(
              (k as String),
              (v as List).map((v) => TextEdit.fromJson((v as Map))).toList(),
            ),
          )
        : null,
  );

  /// The changes of each document, by its URI.
  final Map<String, List<TextEdit>>? changes;

  /// The JSON of a message.
  Map toJson() => {
    'changes': changes?.map(
      (k, v) => MapEntry<String, dynamic>(k, v.map((v) => v.toJson()).toList()),
    ),
  };
  @override
  int get hashCode {
    var hash = 920194645;
    hash = _hashCombine(hash, _deepHashCode(changes));
    return _hashComplete(hash);
  }

  @override
  bool operator ==(Object other) =>
      other is WorkspaceEdit && _deepEquals(changes, other.changes);
}

/// Builds a [WorkspaceEdit].
class WorkspaceEdit$Builder {
  WorkspaceEdit$Builder._();

  /// The value for [WorkspaceEdit.changes].
  Map<String, List<TextEdit>>? changes;
}

int _hashCombine(int hash, int value) {
  hash = 0x1fffffff & (hash + value);
  hash = 0x1fffffff & (hash + ((0x0007ffff & hash) << 10));
  return hash ^ (hash >> 6);
}

int _hashComplete(int hash) {
  hash = 0x1fffffff & (hash + ((0x03ffffff & hash) << 3));
  hash = hash ^ (hash >> 11);
  return 0x1fffffff & (hash + ((0x00003fff & hash) << 15));
}

int _deepHashCode(dynamic value) {
  if (value is List) {
    return value.map(_deepHashCode).reduce(_hashCombine);
  }
  if (value is Map) {
    return (value.keys
            .map((key) => _hashCombine(key.hashCode, _deepHashCode(value[key])))
            .toList(growable: false)
          ..sort())
        .reduce(_hashCombine);
  }
  return value.hashCode;
}

bool _deepEquals(dynamic left, dynamic right) {
  if (left is List && right is List) {
    final leftLength = left.length;
    final rightLength = right.length;
    if (leftLength != rightLength) return false;
    for (var i = 0; i < leftLength; i++) {
      if (!_deepEquals(left[i], right[i])) return false;
    }
    return true;
  }
  if (left is Map && right is Map) {
    final leftLength = left.length;
    final rightLength = right.length;
    if (leftLength != rightLength) return false;
    for (final key in left.keys) {
      if (!_deepEquals(left[key], right[key])) return false;
    }
    return true;
  }
  return left == right;
}
