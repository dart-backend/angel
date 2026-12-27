# JAEL3 Language Server

[![Null Safety](https://img.shields.io/badge/null-safety-brightgreen)](https://dart.dev/null-safety)
[![Discord](https://img.shields.io/discord/1060322353214660698)](https://discord.gg/3X6bxTUdCM)
[![License](https://img.shields.io/github/license/dart-backend/angel)](https://github.com/dart-backend/angel/tree/master/packages/jael/jael_language_server/LICENSE)

A [Language Server Protocol](https://microsoft.github.io/language-server-protocol/) implementation for [Jael](https://pub.dev/packages/jael3) templates. It gives editors completion, hover text, go to definition, references, renaming, document symbols and formatting.

## Installation

This package is not published on pub.dev. Run it from a clone of the repository:

```bash
git clone https://github.com/dart-backend/angel.git
cd angel
dart pub get
```

## Usage

Set up your editor's LSP client to start the server, which it talks to over standard input and output:

```bash
dart run packages/jael/jael_language_server/bin/jael3_language_server.dart
```

The server logs to standard error. To log to a file instead, pass `--log-file <path>`.
