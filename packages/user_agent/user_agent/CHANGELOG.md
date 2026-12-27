# Change Log

## 10.1.0

### Changes in 10.1.0

* **SDK:** Requires Dart 3.14 or later

## 10.0.1

### Breaking changes in 10.0.1

* **Breaking:** Uses `user_agent_analyzer` 6.0.0, so some checks give other results, as listed below. See [its changelog](https://pub.dev/packages/user_agent_analyzer/changelog) for all of them
* **Breaking:** `isChrome` is `false` for Edge, Opera and Samsung Internet, and `true` for Chrome on iOS. For a Chrome-only check, also accept `isEdge` and `isOpera`
* **Breaking:** `isSafari` is `false` for other browsers that also send `Safari`, such as Chrome and Edge
* **Breaking:** `isOpera` is `true` for Opera 15 and later. `cssPrefix` and `propertyPrefix` give the Opera prefix only up to Opera 12
* **Breaking:** `isIE` is `true` for Internet Explorer 7 and earlier, and `isFirefox` for Firefox on iOS
* **Breaking:** iPhones, iPads and iPods are not macOS or desktops, and Android and BlackBerry tablets are tablets
* **Breaking:** `isMobile` also checks `knownMobileUserAgentPrefixes`, and matches `mmp`, `palm`, `psp` and `wap` only at the start of a word
* **Breaking:** `isBlackberry` matches `RIM Tablet`, and no longer `rim` inside other words

### New in 10.0.1

* **API:** `UserAgent` has `isIOS` and `isEdge`

## 10.0.0

### New in 10.0.0

* **Exports:** `package:user_agent_analyzer`, so `UserAgent` needs no other import

### Fixes in 10.0.0

* **`parseUserAgent`:** Can be used twice on a request, and one without headers is a `400`
* **Dependencies:** `lints` is only a dev dependency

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

## 7.0.0-beta.1

* Require Dart >= 2.17

## 6.0.0-beta.1

* Require Dart >= 2.16

## 5.0.0

* Skipped release

## 4.0.0

* Skipped release

## 3.0.0-beta.1

* Migrated to support Dart >= 2.12 NNBD
* Upgraded from `pendantic` to `lints` linter

## 2.0.0

* Angel 2 + Dart 2 updates
