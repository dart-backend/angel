# Change Log

## 10.1.2

### Changes in 10.1.2

* **Dependencies:** Requires `angel3_framework` 10.6.0

### Fixes in 10.1.2

* **Security:** An index file that is a symbolic link out of `source` is not served, unless `followLinksOutsideSource` is `true`
* **Security:** A path with an encoded NUL (`%00`) is not found. `/upload.txt%00.html` served `upload.txt` as HTML, so a script in an uploaded text file could run
* **Security:** A `304` runs the `callback` first, and has the headers that it sets, such as `Cache-Control: no-store`. A client that it refuses gets no `304`
* **Security:** A path that starts with `//` is not found. `//x/a.txt` served `/a.txt`, past a proxy that blocks that path
* **Security:** On Linux and macOS, an encoded backslash (`%5C`) is not read as a `/`. `/private%5Cx.txt` got past rules for `/private/`, and with `followLinksOutsideSource`, `/..%5Cx.txt` served a file outside `source`
* **Security:** A `Range` header with more than 200 ranges is ignored, and the whole file sent. One with thousands kept the server busy for seconds, in which it answered no one else
* **Security:** What a `callback` sends instead of the file, such as a redirect to a login page, does not have the caching headers of the file. A cache could keep it, and send it to other clients
* **`callback`:** A `Content-Type` that it sets is kept. It was replaced by that of the file's extension
* **`callback`:** If it returns `null` or `true`, the file is sent, as the README says. No file was ever sent
* **Caching:** A `406` or `416` does not have the caching headers of the file, so a cache does not keep the error for other clients. Nor does an error have those that a `callback` set, except that `no-store`, `no-cache` and `private` are kept. A `406` has `Vary: Accept`
* **Caching:** The ETag of a file sent with gzip, or another encoding, is weak (`W/"..."`). It was that of the plain file, so a client that resumed a download could mix the two
* **Caching:** A `304` has the `Content-Type` of the file. It was `text/plain`, which a cache could then serve the file with
* **Symbolic links:** If `source` is a link, it can be pointed at another directory while the server runs, as by a deployment. Every file was then a `404` until the server restarted
* **Unreadable files:** A file or directory that the server has no permission to read is a `403`, and one that it cannot open for another reason, such as too many open files, is a `500`. The connection was dropped
* **Ranges:** A file sent with a status other than `200`, such as the page of a `404`, ignores `Range`. The status became `206`
* **`pushState`:** With `accepts`, responses have `Vary: Accept`. A cache could send the page to clients that asked for something else, such as JSON
* **`pushState`:** Only `GET` and `HEAD` requests are answered. A `POST` to a path that does not exist got the page with a `200`
* **Listings:** Links include the `publicPath`, and work for names with spaces, `#`, `?` or `%`
* **`publicPath`:** One with spaces or other characters that URLs encode works, as does one with characters such as `+`
* **Paths:** A path that is not valid UTF-8, such as `/%FF`, is not found. It was a `500`
* **Paths:** A file at the root with a colon in its name, such as `a:b.txt`, is served
* **Requests:** Several `Cache-Control`, `Pragma` or `Accept` headers, which HTTP allows, are read as one with all their values. They could be a `500`
* **Ranges:** Several `Range` or `If-Range` headers, which are invalid, get the whole file. They were a `500`

## 10.1.1

### Fixes in 10.1.1

* **Ranges:** A `Range` with a number that is too large is a `416`

## 10.1.0

### Changes in 10.1.0

* **SDK:** Requires Dart 3.14 or later

## 10.0.0

### Breaking changes in 10.0.0

* **Breaking:** ETags are quoted, and made of the file's modification time and size
* **Breaking:** A symbolic link out of `source` is not served, unless `followLinksOutsideSource` is `true`

### New in 10.0.0

* **`sendFile`:** A protected method that writes a file, for subclasses

### Fixes in 10.0.0

* **Security:** File names in a listing are HTML-escaped
* **Caching:** A changed file is no longer answered with `304`, and `Cache-Control: no-cache` gets the file
* **Ranges:** Suffix ranges (`bytes=-500`), overlapping ranges and `If-Range` work
* **Index files:** Use their own modification time
* **`Accept`:** `text/*` and `q=0` work
* **Paths:** `publicPath` matches whole segments
* **Deprecated:** The unused `debug` parameter of `CachingVirtualDirectory`

## 9.1.0

* Require Dart >= 3.13

## 9.0.0

* Require Dart >= 3.12

## 8.4.0

* Require Dart >= 3.8
* Updated `lints` to 6.0.0
* Updated dependencies to the latest release

## 8.3.0

* Require Dart >= 3.6
* Updated `lints` to 5.0.0
* Updated dependencies to the latest release

## 8.2.0

* Require Dart >= 3.3
* Updated `lints` to 4.0.0

## 8.1.1

* Updated repository link

## 8.1.0

* Updated `lints` to 3.0.0
* Fixed linter warnings

## 8.0.0

* Require Dart >= 3.0

## 7.0.0

* Require Dart >= 2.17
* [Breaking] Updated `CacheAccessLevel` to enhanced Enum. Changed `PUBLIC` to `public` and `PRIVATE` to `private`.
* [Breaking] Removed `accessLevelToString` as the functionality is provided by enhanced Enum

## 6.0.0

* Require Dart >= 2.16

## 5.0.0

* Skipped release

## 4.1.0

* Updated to use `belatuk_range_header` package
* Upgraded from `pendantic` to `lints` linter

## 4.0.2

* Updated README

## 4.0.1

* Fixed NNBD related issues
* Added logging to `VirtualDirectory` and `CachingVirtualDirectory` to capture exception
* Auto detect and change file separator when POSIX file system is used on Windows and vice versa
* Fixed `push_state_test` unit test failure on Windows
* 12/12 unit tests passed

## 4.0.0

* Migrated to support Dart >= 2.12 NNBD

## 3.0.0

* Migrated to work with Dart >= 2.12 Non NNBD

## 2.1.3+2

* Prepare for upcoming change to File.openRead()

## 2.1.3+1

* Apply control flow lints.

## 2.1.3

* Apply lints.
* Pin to Dart `>=2.0.0 <3.0.0`.
* Use at least version `2.0.0-rc.0` of `angel_framework`.

## 2.1.2+1

* Fix a typo that prevented `Range` requests from working.

## 2.1.2

* Patch support for range+streaming in Caching server.

## 2.1.1

* URI-encode paths in directory listing. This produces correct URL's, always.

## 2.1.0

* Include support for the `Range` header.
* Use MD5 for etags, instead of a weak ETag.

## 2.0.2

* Fixed invalid HTML for directory listings.

## 2.0.1

* Remove use of `sendFile`.
* Add a `p.isWithin` check to ensure that paths do not escape the `source` directory.
* Handle `HEAD` requests.

## 2.0.0

* Upgrade dependencies to Angel 2 + file@5.
* Replace `useStream` with `useBuffer`.
* Remove `package:intl`, just use `HttpDate` instead.

## 1.3.0+1

* Dart 2 fixes.
* Enable optionally writing responses to the buffer instead of streaming.

## 1.3.0

* `pushState` uses `strict` mode when `accepts` is passed.

## 1.3.0-alpha+2

* Added an `accepts` option to `pushState`.
* Added optional directory listings.

## 1.3.0-alpha+1

* ETags once again only encode the first 50 bytes of files. Resolves [#27](https://github.com/angel-dart/static/issues/27).

## 1.3.0-alpha

* Removed file transformers.
* `VirtualDirectory` is no longer an `AngelPlugin`, and instead exposes a `handleRequest` middleware.
* Added `pushState` to `VirtualDirectory`.

## 1.2.5

* Fixed a bug where `onlyInProduction` was not properly adhered to.
* Fixed another bug where `Accept-Encoding` was not properly adhered to.
* Setting `maxAge` to `null` will now prevent a `CachingVirtualDirectory` from sending an `Expires` header.
* Pre-built assets can now be mass-deleted with `VirtualDirectory.cleanFromDisk()`.
Resolves [#22](https://github.com/angel-dart/static/issues/22).

## 1.2.4+1

Fixed a bug where `Accept-Encoding` was not properly adhered to.

## 1.2.4

Fixes <https://github.com/angel-dart/angel/issues/44>.

* MIME types will now default to `application/octet-stream`.
* When `streamToIO` is `true`, the body will only be sent gzipped if the request explicitly allows it.

## 1.2.3

Fixed #40 and #41, which dealt with paths being improperly served when using a
`publicPath`.
