import 'dart:async';

import 'package:json_rpc_2/json_rpc_2.dart';

import 'messages.dart';

/// A server of the Language Server Protocol, whose methods answer the requests
/// of an editor.
///
/// Each method does nothing by default, or gives an empty answer.
abstract class LanguageServer {
  final _onDone = Completer<void>();

  /// Completes when [exit] is called.
  Future<void> get onDone => _onDone.future;

  /// Prepares to stop. The editor then asks for the [exit].
  Future<void> shutdown() async {}

  /// Stops the server, which completes [onDone].
  void exit() {
    _onDone.complete();
  }

  /// Starts the server for the workspace [rootUri], and returns what it can do.
  Future<ServerCapabilities> initialize(
    int? clientPid,
    String? rootUri,
    ClientCapabilities clientCapabilities,
    String? trace,
  ) async => ServerCapabilities((b) => b);

  /// Called when the editor has the answer of [initialize].
  void initialized() {}

  /// Called when the editor opened [document].
  void textDocumentDidOpen(TextDocumentItem document) {}

  /// Called when the document [documentId] was edited, with its [changes].
  void textDocumentDidChange(
    VersionedTextDocumentIdentifier documentId,
    List<TextDocumentContentChangeEvent> changes,
  ) {}

  /// Called when the editor closed the document [documentId].
  void textDocumentDidClose(TextDocumentIdentifier documentId) {}

  /// What could complete the text at [position].
  Future<CompletionList> textDocumentCompletion(
    TextDocumentIdentifier documentId,
    Position position,
  ) async => CompletionList((b) => b);

  /// Where the symbol at [position] is defined, or `null` if not known.
  Future<Location?> textDocumentDefinition(
    TextDocumentIdentifier documentId,
    Position position,
  ) async => null;

  /// Where the symbol at [position] is used.
  Future<List<Location>> textDocumentReferences(
    TextDocumentIdentifier documentId,
    Position position,
    ReferenceContext context,
  ) async => [];

  /// Where the symbol at [position] is implemented.
  Future<List<Location>> textDocumentImplementation(
    TextDocumentIdentifier documentId,
    Position position,
  ) async => [];

  /// The parts of the document to highlight for the symbol at [position].
  Future<List<DocumentHighlight>> textDocumentHighlight(
    TextDocumentIdentifier documentId,
    Position position,
  ) async => [];

  /// The symbols of a document.
  Future<List<SymbolInformation>> textDocumentSymbols(
    TextDocumentIdentifier documentId,
  ) async => [];

  /// The symbols of the workspace that match [query].
  Future<List<SymbolInformation>> workspaceSymbol(String? query) async => [];

  /// What to show for the text at [position]: a [Hover] or a [HoverMarkup], or
  /// `null` for nothing.
  Future<dynamic> textDocumentHover(
    TextDocumentIdentifier documentId,
    Position position,
  ) async => null;

  /// The commands or code actions for [range].
  Future<List<dynamic /*Command|CodeAction*/>> textDocumentCodeAction(
    TextDocumentIdentifier documentId,
    Range range,
    CodeActionContext context,
  ) async => [];

  /// Runs [command] with [arguments].
  Future<void> workspaceExecuteCommand(
    String? command,
    List<dynamic>? arguments,
  ) async {}

  /// The edits that rename the symbol at [position] to [newName], or `null` for
  /// none.
  Future<WorkspaceEdit?> textDocumentRename(
    TextDocumentIdentifier documentId,
    Position position,
    String? newName,
  ) async => null;

  /// The problems of documents, for the editor to show.
  Stream<Diagnostics> get diagnostics => Stream.empty();

  /// The edits that the editor is asked to make.
  Stream<ApplyWorkspaceEditParams> get workspaceEdits => Stream.empty();

  /// The messages for the editor to show.
  Stream<ShowMessageParams>? get showMessages => Stream.empty();

  /// The messages for the editor to log.
  Stream<ShowMessageParams> get logMessages => Stream.empty();

  /// Adds methods that are not part of this class to [peer], before it listens.
  void setupExtraMethods(Peer peer) {}
}
