
import 'package:deuro_wallet/generated/i18n.dart';

class OpenCryptoPayException implements Exception {
  final String message;

  OpenCryptoPayException([this.message = '']);

  @override
  String toString() =>
      'OpenCryptoPayException${message.isNotEmpty ? ': $message' : ''}';
}

class OpenCryptoPayNotSupportedException extends OpenCryptoPayException {
  final String provider;

  OpenCryptoPayNotSupportedException(this.provider);

  @override
  String get message => S.current.open_crypto_pay_not_supported(provider);
}

class OpenCryptoPayFeeTooHighException extends OpenCryptoPayException {
  final BigInt requestedGasPrice;
  final BigInt maxGasPrice;

  OpenCryptoPayFeeTooHighException(
      {required this.requestedGasPrice, required this.maxGasPrice});

  @override
  String get message => S.current.open_crypto_pay_fee_too_high;
}
