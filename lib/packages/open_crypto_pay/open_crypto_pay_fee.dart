import 'package:deuro_wallet/packages/open_crypto_pay/exceptions.dart';
import 'package:deuro_wallet/packages/utils/format_fixed.dart';
import 'package:equatable/equatable.dart';

/// The payee may ask for a minimum gas price so that the payment confirms in
/// time. It is accepted up to this multiple of the node's current gas price.
const kMaxPayeeGasPriceFactor = 2;

/// Returns the gas price (in wei) to sign for an Open CryptoPay payment.
///
/// The payee's [payeeMinGasPrice] is never undercut: if the node's current
/// [nodeGasPrice] is higher, the node price is used instead. A payee minimum
/// above [kMaxPayeeGasPriceFactor] times the node price is rejected with an
/// [OpenCryptoPayFeeTooHighException].
BigInt resolveOpenCryptoPayGasPrice({
  required BigInt payeeMinGasPrice,
  required BigInt nodeGasPrice,
}) {
  final maxGasPrice = nodeGasPrice * BigInt.from(kMaxPayeeGasPriceFactor);
  if (payeeMinGasPrice > maxGasPrice) {
    throw OpenCryptoPayFeeTooHighException(
        requestedGasPrice: payeeMinGasPrice, maxGasPrice: maxGasPrice);
  }
  return payeeMinGasPrice > nodeGasPrice ? payeeMinGasPrice : nodeGasPrice;
}

/// The network fee of an Open CryptoPay payment. The same [gasPrice] and
/// [gasLimit] are shown to the user and used to sign the transaction.
class OpenCryptoPayNetworkFee extends Equatable {
  const OpenCryptoPayNetworkFee({
    required this.gasPrice,
    required this.gasLimit,
  });

  final BigInt gasPrice;
  final BigInt gasLimit;

  /// The maximum fee in wei the signed transaction can cost.
  BigInt get total => gasPrice * gasLimit;

  /// [total] with 6 decimals, rounded up so the shown fee is never below
  /// the maximum that is signed.
  String get formattedTotal {
    final step = BigInt.from(10).pow(12); // 0.000001 of the native token
    if (total < step) return '< 0.000001';
    final roundedUp = (total + step - BigInt.one) ~/ step * step;
    return formatFixed(roundedUp, 18, fractionalDigits: 6);
  }

  @override
  List<Object> get props => [gasPrice, gasLimit];
}
