import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:splyzo_ui/splyzo_ui.dart';

typedef Data = Map<String, dynamic>;
Data object(Object? value) =>
    value is Map ? Map<String, dynamic>.from(value) : <String, dynamic>{};
List<Data> rows(Object? value) => value is List
    ? value.map(object).toList()
    : value is Map && value['items'] is List
        ? rows(value['items'])
        : <Data>[];
String field(Data value, String key, [String fallback = '']) =>
    value[key]?.toString() ?? fallback;

/// One cursor page: `{items, nextCursor, hasMore, truncated}` (Batch 8).
/// Fails loudly when the server omits `nextCursor` — silently treating
/// that as "no more" would hide records (Batch 7 pagination contract).
/// `truncated` is true when more rows exist, including capped lists that
/// report truncated with a null cursor and cannot page further.
class CustomerPage {
  const CustomerPage(this.items, this.nextCursor, {this.truncated = false});
  final List<Data> items;
  final String? nextCursor;
  final bool truncated;

  /// More rows exist but there is no cursor to reach them: surfaces must
  /// disclose this instead of presenting the partial list as complete.
  bool get capped => truncated && nextCursor == null;
}

/// Server cap for legacy bare-array list responses. A bare array at or
/// above the cap may hide more rows, so it is truncated, never complete.
const customerBareArrayCap = 100;

CustomerPage page(Object? value) {
  if (value is! Map ||
      value['items'] is! List ||
      !value.containsKey('nextCursor')) {
    throw const CustomerProblem.of(
      CustomerProblemKind.unexpectedServiceResponsePleaseRetry,
    );
  }
  final next = value['nextCursor'];
  if (next != null && (next is! String || next.isEmpty)) {
    throw const CustomerProblem.of(
      CustomerProblemKind.unexpectedServiceResponsePleaseRetry,
    );
  }
  for (final key in ['hasMore', 'truncated']) {
    if (value.containsKey(key) && value[key] is! bool) {
      throw const CustomerProblem.of(
        CustomerProblemKind.unexpectedServiceResponsePleaseRetry,
      );
    }
  }
  if ((value['items'] as List).any((item) => item is! Map)) {
    throw const CustomerProblem.of(
      CustomerProblemKind.unexpectedServiceResponsePleaseRetry,
    );
  }
  final truncated =
      value['truncated'] == true || value['hasMore'] == true || next != null;
  return CustomerPage(
    rows(value['items']),
    next as String?,
    truncated: truncated,
  );
}

String requestKey() =>
    'customer_${DateTime.now().microsecondsSinceEpoch}_${List.generate(12, (_) => Random.secure().nextInt(16).toRadixString(16)).join()}';

/// Money and quantities stay exact; doubles never enter order mutations.
BigInt scaled(String value, int places) {
  if (!RegExp(r'^\d+(?:\.\d+)?$').hasMatch(value)) {
    throw const FormatException('Enter a positive number.');
  }
  final parts = value.split('.');
  final fraction = parts.length == 2 ? parts[1] : '';
  if (fraction.length > places) {
    throw FormatException('Use up to $places decimal places.');
  }
  return BigInt.parse(parts[0]) * BigInt.from(10).pow(places) +
      BigInt.parse(
        fraction.padRight(places, '0').isEmpty
            ? '0'
            : fraction.padRight(places, '0'),
      );
}

String decimal(BigInt value, int places) {
  final base = BigInt.from(10).pow(places);
  final tail = (value % base)
      .toString()
      .padLeft(places, '0')
      .replaceFirst(RegExp(r'0+$'), '');
  return '${value ~/ base}${tail.isEmpty ? '' : '.$tail'}';
}

String money(Object? paise) {
  final n = BigInt.tryParse('${paise ?? 0}') ?? BigInt.zero;
  final digits = (n.abs() ~/ BigInt.from(100)).toString();
  final chunks = <String>[];
  var rest = digits;
  if (rest.length > 3) {
    chunks.insert(0, rest.substring(rest.length - 3));
    rest = rest.substring(0, rest.length - 3);
    while (rest.length > 2) {
      chunks.insert(0, rest.substring(rest.length - 2));
      rest = rest.substring(0, rest.length - 2);
    }
  }
  chunks.insert(0, rest);
  final cents = (n.abs() % BigInt.from(100)).toString().padLeft(2, '0');
  return '${n.isNegative ? '-' : ''}₹${chunks.join(',')}${cents == '00' ? '' : '.$cents'}';
}

/// Unit price for display. A zero, missing or unreadable price is never
/// shown as a bare ₹0 (that reads as free); it shows the localized
/// price-unavailable words instead.
bool hasUsablePrice(Object? rupees) {
  try {
    return scaled('$rupees', 4) > BigInt.zero;
  } catch (_) {
    return false;
  }
}

String price(Object? rupees, SplyzoStrings strings) {
  try {
    final unitPrice = scaled('$rupees', 4);
    if (unitPrice <= BigInt.zero) return strings.priceUnavailable;
    if (unitPrice % BigInt.from(100) != BigInt.zero) {
      return '₹${decimal(unitPrice, 4)}';
    }
    return money(unitPrice ~/ BigInt.from(100));
  } catch (_) {
    return strings.priceUnavailable;
  }
}

String quantityStep(
  String current,
  String minimum,
  String step,
  String? maximum,
  int direction,
) {
  final min = scaled(minimum, 3), delta = scaled(step, 3);
  var next = scaled(current, 3) + delta * BigInt.from(direction);
  if (next < min) next = min;
  if (maximum != null && next > scaled(maximum, 3)) return current;
  return decimal(next, 3);
}

/// Known customer error kinds. The English text stays available via
/// [CustomerProblem.message] for tests/logs; user surfaces render
/// [CustomerProblem.localizedMessage] in the chosen language. Unknown
/// server messages keep the server text (no kind).
enum CustomerProblemKind {
  cartCouldReadPullRefreshPlace,
  cartPriceCouldNotBeReadRefresh,
  selectedDealCouldNotBeVerifiedOpen,
  addMaterialsSelectAddressAndInviteSuppliers,
  checkAndAcceptCurrentDeliveryWindows,
  checkYourPreviousOrderBeforePlacingAnother,
  checkoutCouldNotBeVerifiedCheckLatest,
  checkoutIsTemporarilyUnavailableYourCartIs,
  chooseJpegPngOrPdf,
  chooseFileSmallerThan10Mib,
  chooseUnreviewedDeliveredSupplierOrder,
  chooseMaterialsAndExplainIssueInAt,
  chooseYourDeliveryAddressFirstThenReorder,
  configureTrustedHttpsApiOrigin,
  couldNotConfirmSavedAddress,
  couldNotFindIndianDeliveryAddressSearch,
  couldNotLoadAllRecordsPleaseRetry,
  couldNotLoadAllSitesTryAgain,
  couldNotSaveOrderRecoveryDetailsCheck,
  couldNotVerifySuggestionRetrySameRequest,
  couldNotVerifyConversation,
  couldNotVerifyThisCheckoutPleaseCheck,
  deliveryAddressChangedPleaseCheckAgain,
  deliveryAddressOrAccountChangedOpenDeals,
  deliveryConfirmationCouldNotBeVerifiedCheck,
  documentUploadIsTemporarilyUnavailable,
  enterMessage,
  enterProjectName,
  enterSiteNameChooseAvailableAddressAnd,
  invalidRequest,
  locationPermissionIsUnavailableYouCanSearch,
  materialDetailsCouldNotBeVerified,
  noActivePaymentWindowWasFoundRefresh,
  noSupplierOffersAreAvailableToInvite,
  openAndroidAppToUseSecureCheckout,
  orderNotConfirmedCheckAgain,
  orderNotConfirmedCheckYourOrdersBefore,
  orderRecordsCouldNotBeReadTry,
  orderRecoveryDetailsCouldNotBeVerified,
  paymentNotConfirmedYetCheckStatusBefore,
  paymentNotConfirmedYetCheckYourOrder,
  paymentStatusIsUnclearContactSupportBefore,
  pleaseAddSubjectAndMessageOfAt,
  pleaseCheckDetailsAndTryAgain,
  productSuggestionsAreNotAvailableOnThis,
  quantityMustBePositive,
  returnQuantityMustBePositive,
  secureSignInIsNotConfiguredFor,
  signInToContinue,
  signInCouldNotConnectPleaseRetry,
  signOutCouldNotCompletePleaseRetry,
  signedOutOnThisDeviceButRemote,
  connectionIsTakingTooLongPleaseRetry,
  publishedPolicyCouldNotBeReadPlease,
  serviceIsTemporarilyUnavailablePleaseRetry,
  serviceReturnedUnreadableResponsePleaseRetry,
  thisActionIsNotAvailableForYour,
  thisBuildIsNotConfiguredForProduction,
  thisDealCouldNotBeVerifiedRefresh,
  thisDealIsNoLongerAvailableFor,
  thisItemOrServiceIsUnavailable,
  thisListIsTooLongToLoad,
  thisOrderHasNoItemsToReorder,
  thisPriceQuoteCouldNotBeVerified,
  thisPriceQuoteExpiredReviewLatestPrices,
  tooManyRequestsPleaseWaitAndRetry,
  turnOnLocationServicesOrSearchManually,
  unableToConnectCheckYourInternetAnd,
  unableToOpenSecurePaymentRefreshYour,
  unexpectedServiceResponsePleaseRetry,
  useAtLeast8CharactersForYour,
  useLettersNumbersSpacesOrHyphenTo,
  yourAccountChangedOpenNewSuggestion,
  yourAccountChangedPleaseTryAgain,
  yourAccountCouldNotBeVerifiedPlease,
  yourAccountIsBeingPreparedPleaseRetry,
  yourAccountIsNotReadyPleaseRetry,
  yourCartChangedOnAnotherDeviceRefresh,
  yourPriceQuoteExpiredCheckLatestPrice,
  yourSessionChangedRefreshToContinue,
  yourSessionExpiredSignInAgain,
}

extension CustomerProblemKindText on CustomerProblemKind {
  String localized(SplyzoStrings strings) => switch (this) {
        CustomerProblemKind.cartCouldReadPullRefreshPlace =>
          strings.cartCouldReadPullRefreshPlace,
        CustomerProblemKind.cartPriceCouldNotBeReadRefresh =>
          strings.cartPriceCouldNotBeReadRefresh,
        CustomerProblemKind.selectedDealCouldNotBeVerifiedOpen =>
          strings.selectedDealCouldNotBeVerifiedOpen,
        CustomerProblemKind.addMaterialsSelectAddressAndInviteSuppliers =>
          strings.addMaterialsSelectAddressAndInviteSuppliers,
        CustomerProblemKind.checkAndAcceptCurrentDeliveryWindows =>
          strings.checkAndAcceptCurrentDeliveryWindows,
        CustomerProblemKind.checkYourPreviousOrderBeforePlacingAnother =>
          strings.checkYourPreviousOrderBeforePlacingAnother,
        CustomerProblemKind.checkoutCouldNotBeVerifiedCheckLatest =>
          strings.checkoutCouldNotBeVerifiedCheckLatest,
        CustomerProblemKind.checkoutIsTemporarilyUnavailableYourCartIs =>
          strings.checkoutIsTemporarilyUnavailableYourCartIs,
        CustomerProblemKind.chooseJpegPngOrPdf => strings.chooseJpegPngOrPdf,
        CustomerProblemKind.chooseFileSmallerThan10Mib =>
          strings.chooseFileSmallerThan10Mib,
        CustomerProblemKind.chooseUnreviewedDeliveredSupplierOrder =>
          strings.chooseUnreviewedDeliveredSupplierOrder,
        CustomerProblemKind.chooseMaterialsAndExplainIssueInAt =>
          strings.chooseMaterialsAndExplainIssueInAt,
        CustomerProblemKind.chooseYourDeliveryAddressFirstThenReorder =>
          strings.chooseYourDeliveryAddressFirstThenReorder,
        CustomerProblemKind.configureTrustedHttpsApiOrigin =>
          strings.configureTrustedHttpsApiOrigin,
        CustomerProblemKind.couldNotConfirmSavedAddress =>
          strings.couldNotConfirmSavedAddress,
        CustomerProblemKind.couldNotFindIndianDeliveryAddressSearch =>
          strings.couldNotFindIndianDeliveryAddressSearch,
        CustomerProblemKind.couldNotLoadAllRecordsPleaseRetry =>
          strings.couldNotLoadAllRecordsPleaseRetry,
        CustomerProblemKind.couldNotLoadAllSitesTryAgain =>
          strings.couldNotLoadAllSitesTryAgain,
        CustomerProblemKind.couldNotSaveOrderRecoveryDetailsCheck =>
          strings.couldNotSaveOrderRecoveryDetailsCheck,
        CustomerProblemKind.couldNotVerifySuggestionRetrySameRequest =>
          strings.couldNotVerifySuggestionRetrySameRequest,
        CustomerProblemKind.couldNotVerifyConversation =>
          strings.couldNotVerifyConversation,
        CustomerProblemKind.couldNotVerifyThisCheckoutPleaseCheck =>
          strings.couldNotVerifyThisCheckoutPleaseCheck,
        CustomerProblemKind.deliveryAddressChangedPleaseCheckAgain =>
          strings.deliveryAddressChangedPleaseCheckAgain,
        CustomerProblemKind.deliveryAddressOrAccountChangedOpenDeals =>
          strings.deliveryAddressOrAccountChangedOpenDeals,
        CustomerProblemKind.deliveryConfirmationCouldNotBeVerifiedCheck =>
          strings.deliveryConfirmationCouldNotBeVerifiedCheck,
        CustomerProblemKind.documentUploadIsTemporarilyUnavailable =>
          strings.documentUploadIsTemporarilyUnavailable,
        CustomerProblemKind.enterMessage => strings.enterMessage,
        CustomerProblemKind.enterProjectName => strings.enterProjectName,
        CustomerProblemKind.enterSiteNameChooseAvailableAddressAnd =>
          strings.enterSiteNameChooseAvailableAddressAnd,
        CustomerProblemKind.invalidRequest => strings.invalidRequest,
        CustomerProblemKind.locationPermissionIsUnavailableYouCanSearch =>
          strings.locationPermissionIsUnavailableYouCanSearch,
        CustomerProblemKind.materialDetailsCouldNotBeVerified =>
          strings.materialDetailsCouldNotBeVerified,
        CustomerProblemKind.noActivePaymentWindowWasFoundRefresh =>
          strings.noActivePaymentWindowWasFoundRefresh,
        CustomerProblemKind.noSupplierOffersAreAvailableToInvite =>
          strings.noSupplierOffersAreAvailableToInvite,
        CustomerProblemKind.openAndroidAppToUseSecureCheckout =>
          strings.openAndroidAppToUseSecureCheckout,
        CustomerProblemKind.orderNotConfirmedCheckAgain =>
          strings.orderNotConfirmedCheckAgain,
        CustomerProblemKind.orderNotConfirmedCheckYourOrdersBefore =>
          strings.orderNotConfirmedCheckYourOrdersBefore,
        CustomerProblemKind.orderRecordsCouldNotBeReadTry =>
          strings.orderRecordsCouldNotBeReadTry,
        CustomerProblemKind.orderRecoveryDetailsCouldNotBeVerified =>
          strings.orderRecoveryDetailsCouldNotBeVerified,
        CustomerProblemKind.paymentNotConfirmedYetCheckStatusBefore =>
          strings.paymentNotConfirmedYetCheckStatusBefore,
        CustomerProblemKind.paymentNotConfirmedYetCheckYourOrder =>
          strings.paymentNotConfirmedYetCheckYourOrder,
        CustomerProblemKind.paymentStatusIsUnclearContactSupportBefore =>
          strings.paymentStatusIsUnclearContactSupportBefore,
        CustomerProblemKind.pleaseAddSubjectAndMessageOfAt =>
          strings.pleaseAddSubjectAndMessageOfAt,
        CustomerProblemKind.pleaseCheckDetailsAndTryAgain =>
          strings.pleaseCheckDetailsAndTryAgain,
        CustomerProblemKind.productSuggestionsAreNotAvailableOnThis =>
          strings.productSuggestionsAreNotAvailableOnThis,
        CustomerProblemKind.quantityMustBePositive =>
          strings.quantityMustBePositive,
        CustomerProblemKind.returnQuantityMustBePositive =>
          strings.returnQuantityMustBePositive,
        CustomerProblemKind.secureSignInIsNotConfiguredFor =>
          strings.secureSignInIsNotConfiguredFor,
        CustomerProblemKind.signInToContinue => strings.signInToContinue,
        CustomerProblemKind.signInCouldNotConnectPleaseRetry =>
          strings.signInCouldNotConnectPleaseRetry,
        CustomerProblemKind.signOutCouldNotCompletePleaseRetry =>
          strings.signOutCouldNotCompletePleaseRetry,
        CustomerProblemKind.signedOutOnThisDeviceButRemote =>
          strings.signedOutOnThisDeviceButRemote,
        CustomerProblemKind.connectionIsTakingTooLongPleaseRetry =>
          strings.connectionIsTakingTooLongPleaseRetry,
        CustomerProblemKind.publishedPolicyCouldNotBeReadPlease =>
          strings.publishedPolicyCouldNotBeReadPlease,
        CustomerProblemKind.serviceIsTemporarilyUnavailablePleaseRetry =>
          strings.serviceIsTemporarilyUnavailablePleaseRetry,
        CustomerProblemKind.serviceReturnedUnreadableResponsePleaseRetry =>
          strings.serviceReturnedUnreadableResponsePleaseRetry,
        CustomerProblemKind.thisActionIsNotAvailableForYour =>
          strings.thisActionIsNotAvailableForYour,
        CustomerProblemKind.thisBuildIsNotConfiguredForProduction =>
          strings.thisBuildIsNotConfiguredForProduction,
        CustomerProblemKind.thisDealCouldNotBeVerifiedRefresh =>
          strings.thisDealCouldNotBeVerifiedRefresh,
        CustomerProblemKind.thisDealIsNoLongerAvailableFor =>
          strings.thisDealIsNoLongerAvailableFor,
        CustomerProblemKind.thisItemOrServiceIsUnavailable =>
          strings.thisItemOrServiceIsUnavailable,
        CustomerProblemKind.thisListIsTooLongToLoad =>
          strings.thisListIsTooLongToLoad,
        CustomerProblemKind.thisOrderHasNoItemsToReorder =>
          strings.thisOrderHasNoItemsToReorder,
        CustomerProblemKind.thisPriceQuoteCouldNotBeVerified =>
          strings.thisPriceQuoteCouldNotBeVerified,
        CustomerProblemKind.thisPriceQuoteExpiredReviewLatestPrices =>
          strings.thisPriceQuoteExpiredReviewLatestPrices,
        CustomerProblemKind.tooManyRequestsPleaseWaitAndRetry =>
          strings.tooManyRequestsPleaseWaitAndRetry,
        CustomerProblemKind.turnOnLocationServicesOrSearchManually =>
          strings.turnOnLocationServicesOrSearchManually,
        CustomerProblemKind.unableToConnectCheckYourInternetAnd =>
          strings.unableToConnectCheckYourInternetAnd,
        CustomerProblemKind.unableToOpenSecurePaymentRefreshYour =>
          strings.unableToOpenSecurePaymentRefreshYour,
        CustomerProblemKind.unexpectedServiceResponsePleaseRetry =>
          strings.unexpectedServiceResponsePleaseRetry,
        CustomerProblemKind.useAtLeast8CharactersForYour =>
          strings.useAtLeast8CharactersForYour,
        CustomerProblemKind.useLettersNumbersSpacesOrHyphenTo =>
          strings.useLettersNumbersSpacesOrHyphenTo,
        CustomerProblemKind.yourAccountChangedOpenNewSuggestion =>
          strings.yourAccountChangedOpenNewSuggestion,
        CustomerProblemKind.yourAccountChangedPleaseTryAgain =>
          strings.yourAccountChangedPleaseTryAgain,
        CustomerProblemKind.yourAccountCouldNotBeVerifiedPlease =>
          strings.yourAccountCouldNotBeVerifiedPlease,
        CustomerProblemKind.yourAccountIsBeingPreparedPleaseRetry =>
          strings.yourAccountIsBeingPreparedPleaseRetry,
        CustomerProblemKind.yourAccountIsNotReadyPleaseRetry =>
          strings.yourAccountIsNotReadyPleaseRetry,
        CustomerProblemKind.yourCartChangedOnAnotherDeviceRefresh =>
          strings.yourCartChangedOnAnotherDeviceRefresh,
        CustomerProblemKind.yourPriceQuoteExpiredCheckLatestPrice =>
          strings.yourPriceQuoteExpiredCheckLatestPrice,
        CustomerProblemKind.yourSessionChangedRefreshToContinue =>
          strings.yourSessionChangedRefreshToContinue,
        CustomerProblemKind.yourSessionExpiredSignInAgain =>
          strings.yourSessionExpiredSignInAgain,
      };
  String get english => localized(const SplyzoStrings(SplyzoLanguage.english));
}

class CustomerProblem implements Exception {
  const CustomerProblem(String message, {this.status, this.code})
      : _message = message,
        kind = null;
  const CustomerProblem.of(this.kind, {this.status, this.code})
      : _message = null;
  final String? _message;
  final CustomerProblemKind? kind;
  final int? status;
  final String? code;
  String get message => _message ?? kind!.english;
  String localizedMessage(SplyzoStrings strings) =>
      kind?.localized(strings) ?? message;
  @override
  String toString() => message;
}

class CustomerApi {
  CustomerApi({
    required this.origin,
    required this.token,
    this.refreshToken,
    http.Client? client,
  }) : client = client ?? http.Client() {
    parseOrigin(origin.toString());
  }
  final Uri origin;
  final Future<String?> Function() token;
  final Future<String?> Function()? refreshToken;
  final http.Client client;
  VoidCallback? onUnauthorized;
  int _scope = 0;
  void invalidate() => _scope++;
  static Uri parseOrigin(String raw, {bool release = kReleaseMode}) {
    final u = Uri.tryParse(raw.trim());
    if (u == null ||
        u.host.isEmpty ||
        u.userInfo.isNotEmpty ||
        u.hasQuery ||
        u.hasFragment ||
        (u.path != '' && u.path != '/') ||
        (u.scheme != 'https' &&
            (release ||
                u.scheme != 'http' ||
                !['localhost', '127.0.0.1', '10.0.2.2'].contains(u.host)))) {
      throw const CustomerProblem.of(
        CustomerProblemKind.configureTrustedHttpsApiOrigin,
      );
    }
    return u.replace(path: '');
  }

  Uri? imageUri(String? value) {
    if (value == null || value.isEmpty) return null;
    final uri = origin.resolve(value);
    return uri.origin == origin.origin &&
            uri.path.startsWith('/api/v2/catalog/images/') &&
            uri.userInfo.isEmpty &&
            !uri.hasQuery &&
            !uri.hasFragment
        ? uri
        : null;
  }

  static String errorCode(String body) {
    try {
      return field(object(object(jsonDecode(body))['error']), 'code');
    } on FormatException {
      return '';
    }
  }

  Future<dynamic> call(
    String path, {
    String method = 'GET',
    Data? body,
    Map<String, String>? query,
    bool authenticated = true,
    String? key,
    bool clearSessionOnUnauthorized = true,
  }) async {
    if (!path.startsWith('/api/v2/') ||
        path.contains('..') ||
        path.contains('?') ||
        path.contains('#')) {
      throw const CustomerProblem.of(CustomerProblemKind.invalidRequest);
    }
    final scope = _scope;
    final headers = <String, String>{
      'Accept': 'application/json',
      'Content-Type': 'application/json',
    };
    void checkScope() {
      if (scope != _scope) {
        throw const CustomerProblem.of(
          CustomerProblemKind.yourAccountChangedPleaseTryAgain,
        );
      }
    }

    Future<http.Response> send() {
      checkScope();
      final req = http.Request(
        method,
        origin.resolve(path).replace(queryParameters: query),
      );
      req.headers.addAll(headers);
      if (body != null) req.body = jsonEncode(body);
      req.followRedirects = false;
      return client
          .send(req)
          .then(http.Response.fromStream)
          .timeout(const Duration(seconds: 55));
    }

    try {
      if (authenticated) {
        final t = await token();
        checkScope();
        if (t == null || t.isEmpty) {
          throw const CustomerProblem.of(
            CustomerProblemKind.signInToContinue,
            status: 401,
          );
        }
        headers['Authorization'] = 'Bearer $t';
      }
      if (key != null) headers['Idempotency-Key'] = key;
      var res = await send();
      checkScope();
      // INVALID_SESSION is emitted by the identity guard before a write runs.
      // Preserve the original request and idempotency key on the single retry.
      if (authenticated &&
          res.statusCode == 401 &&
          errorCode(res.body) == 'INVALID_SESSION' &&
          refreshToken != null) {
        final refreshed = await refreshToken!();
        checkScope();
        if (refreshed != null && refreshed.isNotEmpty) {
          headers['Authorization'] = 'Bearer $refreshed';
          res = await send();
          checkScope();
        }
      }
      dynamic decoded;
      try {
        decoded = jsonDecode(res.body);
      } catch (_) {
        throw const CustomerProblem.of(
          CustomerProblemKind.serviceReturnedUnreadableResponsePleaseRetry,
        );
      }
      if (res.statusCode < 200 || res.statusCode >= 300) {
        final error = object(object(decoded)['error']);
        if (authenticated &&
            clearSessionOnUnauthorized &&
            res.statusCode == 401) {
          invalidate();
          onUnauthorized?.call();
        }
        final code = field(error, 'code');
        final paymentRequest = RegExp(
          r'^/api/v2/orders/[^/]+/(payments|cod)(/|$)',
        ).hasMatch(path);
        final accountRequest = path == '/api/v2/me';
        const kinds = {
          'CART_VERSION_CONFLICT':
              CustomerProblemKind.yourCartChangedOnAnotherDeviceRefresh,
          'QUOTE_EXPIRED':
              CustomerProblemKind.thisPriceQuoteExpiredReviewLatestPrices,
          'MEDIA_STORAGE_UNAVAILABLE':
              CustomerProblemKind.documentUploadIsTemporarilyUnavailable,
          'PROFILE_NOT_PROVISIONED':
              CustomerProblemKind.yourAccountIsBeingPreparedPleaseRetry,
          'INVALID_SEARCH':
              CustomerProblemKind.useLettersNumbersSpacesOrHyphenTo,
          // Deactivated/archived/no-photo legacy offers: truthful
          // unavailable message in the chosen language, never raw text
          // implying the item can still be bought or reordered.
          'LISTING_UNAVAILABLE':
              CustomerProblemKind.thisItemOrServiceIsUnavailable,
          'REORDER_UNAVAILABLE':
              CustomerProblemKind.thisItemOrServiceIsUnavailable,
        };
        if (paymentRequest || accountRequest) {
          // Keep the response code for diagnostics, never raw provider text.
          debugPrint('Customer service error: HTTP ${res.statusCode}');
        }
        final kind = kinds[code] ??
            (res.statusCode == 401
                ? CustomerProblemKind.yourSessionExpiredSignInAgain
                : res.statusCode == 403
                    ? CustomerProblemKind.thisActionIsNotAvailableForYour
                    : res.statusCode == 404
                        ? CustomerProblemKind.thisItemOrServiceIsUnavailable
                        : res.statusCode == 429
                            ? CustomerProblemKind
                                .tooManyRequestsPleaseWaitAndRetry
                            : res.statusCode >= 500
                                ? CustomerProblemKind
                                    .serviceIsTemporarilyUnavailablePleaseRetry
                                : paymentRequest
                                    ? CustomerProblemKind
                                        .paymentNotConfirmedYetCheckYourOrder
                                    : accountRequest
                                        ? CustomerProblemKind
                                            .yourAccountCouldNotBeVerifiedPlease
                                        : null);
        if (kind != null) {
          throw CustomerProblem.of(kind, status: res.statusCode, code: code);
        }
        // Unknown 4xx: preserve the server's own message; without one,
        // show the localized check-details message.
        final serverMessage = field(error, 'message');
        if (serverMessage.isEmpty) {
          throw CustomerProblem.of(
            CustomerProblemKind.pleaseCheckDetailsAndTryAgain,
            status: res.statusCode,
            code: code,
          );
        }
        throw CustomerProblem(
          serverMessage,
          status: res.statusCode,
          code: code,
        );
      }
      if (decoded is! Map || !decoded.containsKey('data')) {
        throw const CustomerProblem.of(
          CustomerProblemKind.unexpectedServiceResponsePleaseRetry,
        );
      }
      return decoded['data'];
    } on TimeoutException {
      throw const CustomerProblem.of(
        CustomerProblemKind.connectionIsTakingTooLongPleaseRetry,
      );
    } on http.ClientException {
      throw const CustomerProblem.of(
        CustomerProblemKind.unableToConnectCheckYourInternetAnd,
      );
    }
  }

  Future<Data> me() async =>
      object(await call('/api/v2/me', clearSessionOnUnauthorized: false));

  /// Every row of a cursor-paged list, following nextCursor to the end.
  /// For picker/master lists where a silently truncated first page would
  /// hide choices. A capped page (truncated, no cursor), a repeated
  /// cursor, or an absurd page count fails loudly instead of pretending
  /// the partial list is complete. Legacy bare arrays are one page.
  Future<List<Data>> allPages(
    String path, {
    Map<String, String>? query,
    bool authenticated = true,
  }) async {
    final items = <Data>[];
    final seen = <String>{};
    String? cursor;
    for (var pageNo = 0; pageNo < 20; pageNo++) {
      final raw = await call(
        path,
        authenticated: authenticated,
        query: {...?query, if (cursor != null) 'cursor': cursor},
      );
      if (raw is List) {
        if (cursor != null) {
          throw const CustomerProblem.of(
            CustomerProblemKind.unexpectedServiceResponsePleaseRetry,
          );
        }
        if (raw.length >= customerBareArrayCap) {
          throw const CustomerProblem.of(
            CustomerProblemKind.thisListIsTooLongToLoad,
          );
        }
        if (raw.any((row) => row is! Map)) {
          throw const CustomerProblem.of(
            CustomerProblemKind.unexpectedServiceResponsePleaseRetry,
          );
        }
        return rows(raw);
      }
      final result = page(raw);
      items.addAll(result.items);
      if (!result.truncated) return items;
      cursor = result.nextCursor;
      if (cursor == null || !seen.add(cursor)) {
        throw const CustomerProblem.of(
          CustomerProblemKind.thisListIsTooLongToLoad,
        );
      }
    }
    throw const CustomerProblem.of(CustomerProblemKind.thisListIsTooLongToLoad);
  }

  /// One page of a cursor-paged list endpoint for CustomerPagedList.
  Future<CustomerPage> pageOf(
    String path, {
    String? cursor,
    Map<String, String>? query,
    bool authenticated = true,
  }) async =>
      page(
        await call(
          path,
          authenticated: authenticated,
          query: {...?query, if (cursor != null) 'cursor': cursor},
        ),
      );

  Future<List<Data>> categories() async =>
      allPages('/api/v2/catalog/categories', authenticated: false);
  Future<CustomerPage> products({
    String? category,
    String? search,
    String? cursor,
    String? supplier,
    String? addressId,
  }) async =>
      page(
        await call(
          addressId == null
              ? '/api/v2/catalog/products'
              : '/api/v2/me/catalog/products',
          authenticated: addressId != null,
          query: {
            if (addressId != null) 'addressId': addressId,
            if (category != null) 'categoryId': category,
            if (supplier != null) 'supplierId': supplier,
            if (search != null && search.isNotEmpty) 'search': search,
            if (cursor != null) 'cursor': cursor,
          },
        ),
      );
  Future<List<Data>> offers(String id) async => allPages(
        '/api/v2/catalog/listings',
        authenticated: false,
        query: {'productId': id},
      );
  Future<bool> supports(String capability) async {
    final system = object(await call('/api/v2/system', authenticated: false));
    return system['apiVersion'] == 'v2' &&
        system['capabilities'] is List &&
        (system['capabilities'] as List).contains(capability);
  }

  Future<Data> productDetail(String productId) async {
    final result = object(
      await call('/api/v2/catalog/products/$productId', authenticated: false),
    );
    if (result['id'] != productId) {
      throw const CustomerProblem.of(
        CustomerProblemKind.materialDetailsCouldNotBeVerified,
      );
    }
    return result;
  }

  Future<CustomerPage> productOptions(
    String productId, {
    String? cursor,
  }) async =>
      page(
        await call(
          '/api/v2/catalog/products/$productId/options',
          authenticated: false,
          query: {if (cursor != null) 'cursor': cursor},
        ),
      );

  Future<CustomerPage> productOfferPage(
    String productId, {
    String? cursor,
  }) async =>
      page(
        await call(
          '/api/v2/catalog/products/$productId/offers',
          authenticated: false,
          query: {if (cursor != null) 'cursor': cursor},
        ),
      );

  /// Priced offers eligible at [addressId] right now. Authenticated: the
  /// backend checks the address belongs to the signed-in customer.
  Future<CustomerPage> addressProductOfferPage(
    String productId,
    String addressId, {
    String? cursor,
  }) async =>
      page(
        await call(
          '/api/v2/me/catalog/products/$productId/offers',
          query: {'addressId': addressId, if (cursor != null) 'cursor': cursor},
        ),
      );

  Future<CustomerPage> nearbySuppliers(
    String addressId, {
    String? category,
    String search = '',
    String? cursor,
  }) async =>
      page(
        await call(
          '/api/v2/me/catalog/nearby-suppliers',
          query: {
            'addressId': addressId,
            if (category != null) 'categoryId': category,
            if (search.isNotEmpty) 'search': search,
            if (cursor != null) 'cursor': cursor,
          },
        ),
      );
  Future<Data> offerAvailability(
    String listingId,
    String addressId,
    String quantity, {
    String? areaId,
  }) async =>
      object(
        await call(
          '/api/v2/me/offers/$listingId/availability',
          query: {
            'addressId': addressId,
            'quantity': quantity,
            if (areaId != null) 'areaId': areaId,
          },
        ),
      );
  Future<Data> cart() async => validateCart(object(await call('/api/v2/cart')));
  Future<Data> setLine(
    String id,
    String quantity,
    int version, {
    required String addressId,
  }) async =>
      validateCart(
        object(
          await call(
            '/api/v2/cart/lines/$id',
            method: 'PUT',
            body: {
              'quantity': quantity,
              'expectedVersion': version,
              'addressId': addressId,
            },
          ),
        ),
      );
  Future<Data> removeLine(String id, int version) async => validateCart(
        object(
          await call(
            '/api/v2/cart/lines/$id',
            method: 'DELETE',
            body: {'expectedVersion': version},
          ),
        ),
      );

  Future<List<Data>> addresses() async => allPages('/api/v2/me/addresses');
  Future<CustomerPage> ordersPage({String? cursor}) async => page(
        await call('/api/v2/orders',
            query: {if (cursor != null) 'cursor': cursor}),
      );
  Future<List<Data>> orders() async => (await ordersPage()).items;
  Future<CustomerPage> supportCasesPage({
    String? cursor,
    String? orderId,
  }) async =>
      page(
        await call(
          '/api/v2/support/cases',
          query: {
            if (cursor != null) 'cursor': cursor,
            if (orderId != null) 'orderId': orderId,
          },
        ),
      );
  Future<CustomerPage> refundsPage(String orderId, {String? cursor}) async =>
      page(
        await call(
          '/api/v2/orders/$orderId/refunds',
          query: {if (cursor != null) 'cursor': cursor},
        ),
      );

  /// Atomic reorder: server replaces the WHOLE cart with the past order's
  /// lines, or leaves it unchanged. [expectedVersion] is the fresh cart
  /// version the user confirmed against.
  Future<Data> reorder(
    String orderId, {
    required int expectedVersion,
    required String addressId,
  }) async =>
      validateCart(
        object(
          await call(
            '/api/v2/orders/$orderId/reorder',
            method: 'POST',
            body: {'expectedVersion': expectedVersion, 'addressId': addressId},
          ),
        ),
      );

  /// Similar materials: address-scoped when an address is selected (real
  /// nearby prices/offers), public guest list otherwise.
  Future<CustomerPage> similarProducts(
    String productId, {
    String? addressId,
    String? cursor,
  }) async =>
      page(
        await call(
          addressId == null
              ? '/api/v2/catalog/products/$productId/similar'
              : '/api/v2/me/catalog/products/$productId/similar',
          authenticated: addressId != null,
          query: {
            if (addressId != null) 'addressId': addressId,
            if (cursor != null) 'cursor': cursor,
          },
        ),
      );
  Future<Data> order(String id) async =>
      object(await call('/api/v2/orders/$id'));
  Future<Data> preview(
    String address,
    int version,
    String key, {
    String? site,
    String? promotion,
    List<String> dailyDealIds = const [],
  }) async {
    if (dailyDealIds.any((id) => id.trim().isEmpty)) {
      throw const CustomerProblem.of(
        CustomerProblemKind.selectedDealCouldNotBeVerifiedOpen,
      );
    }
    return object(
      await call(
        '/api/v2/checkouts',
        method: 'POST',
        key: key,
        body: {
          'addressId': address,
          'expectedCartVersion': version,
          if (site != null) 'siteId': site,
          if (promotion != null && promotion.isNotEmpty)
            'promotionCode': promotion,
          if (dailyDealIds.isNotEmpty) 'dailyDealIds': dailyDealIds,
        },
      ),
    );
  }

  Future<Data> checkoutQuote(String quote) async =>
      object(await call('/api/v2/checkouts/$quote'));

  Future<Data> place(
    String quote,
    String key, {
    List<String> deliveryConfirmationIds = const [],
  }) async {
    if (deliveryConfirmationIds.any((id) => id.trim().isEmpty)) {
      throw const CustomerProblem.of(
        CustomerProblemKind.deliveryConfirmationCouldNotBeVerifiedCheck,
      );
    }
    final order = object(
      await call(
        '/api/v2/checkouts/$quote/place',
        method: 'POST',
        key: key,
        body: {
          'clientRequestId': key,
          if (deliveryConfirmationIds.isNotEmpty)
            'deliveryConfirmationIds': deliveryConfirmationIds,
        },
      ),
    );
    if (order['id'] is! String || (order['id'] as String).trim().isEmpty) {
      throw const CustomerProblem.of(
        CustomerProblemKind.orderNotConfirmedCheckYourOrdersBefore,
      );
    }
    return order;
  }

  void close() => client.close();
}

/// Structural cart validation. A corrupt cart must surface as an error,
/// never as an empty cart (which would invite a duplicate order) and
/// never as a cast crash. Price/quantity parsing is handled separately
/// by [estimatedLinePaise] so the line can still be shown and removed.
Data validateCart(Data cart) {
  final version = cart['version'];
  final items = cart['items'];
  if (version is! int || version < 0 || items is! List) {
    throw const CustomerProblem.of(
      CustomerProblemKind.cartCouldReadPullRefreshPlace,
    );
  }
  for (final item in items) {
    if (item is! Map ||
        item['listingId'] is! String ||
        (item['listingId'] as String).trim().isEmpty ||
        item['supplierId'] is! String ||
        (item['supplierId'] as String).trim().isEmpty) {
      throw const CustomerProblem.of(
        CustomerProblemKind.cartCouldReadPullRefreshPlace,
      );
    }
  }
  return cart;
}

/// The one cart-version accessor for every surface (deals, catalog,
/// checkout, orders, workspace): validates shape instead of casting.
int cartVersion(Data cart) => validateCart(cart)['version'] as int;

List<Data> cartItems(Data cart) => rows(validateCart(cart)['items']);

BigInt estimatedLinePaise(Data line) {
  try {
    final unitPrice = line['unitPrice'];
    final quantity = line['quantity'];
    if (unitPrice is! String || quantity is! String) {
      throw const FormatException('missing price or quantity');
    }
    return (scaled(unitPrice, 4) * scaled(quantity, 3) + BigInt.from(50000)) ~/
        BigInt.from(100000);
  } on FormatException {
    throw const CustomerProblem.of(
      CustomerProblemKind.cartPriceCouldNotBeReadRefresh,
    );
  }
}
