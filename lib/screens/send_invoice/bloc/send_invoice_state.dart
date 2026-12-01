part of 'send_invoice_bloc.dart';

enum SendStatus { initial, inProgress, success, failure }

class SendInvoiceState extends Equatable {
  const SendInvoiceState({
    required this.invoice,
    this.status = SendStatus.initial,
    this.asset = dEUROAsset,
    this.fee,
    this.isFeeTooHigh = false,
  });

  final SendStatus status;
  final OpenCryptoPayRequest invoice;
  final Asset asset;

  /// The network fee that is shown to the user and used to sign the payment.
  final OpenCryptoPayNetworkFee? fee;

  /// The network fee requested by the payee exceeds the accepted bound.
  final bool isFeeTooHigh;

  Blockchain get blockchain => Blockchain.getFromChainId(asset.chainId);

  BigInt get dEuroAmount => parseFixed(
      invoice.methods[blockchain.name]!
          .firstWhere((m) => m.symbol.toUpperCase() == "DEURO")
          .amount,
      18);

  SendInvoiceState copyWith({
    OpenCryptoPayRequest? invoice,
    SendStatus? status,
    Asset? asset,
    OpenCryptoPayNetworkFee? fee,
    bool clearFee = false,
    bool? isFeeTooHigh,
  }) {
    return SendInvoiceState(
      invoice: invoice ?? this.invoice,
      status: status ?? this.status,
      asset: asset ?? this.asset,
      fee: clearFee ? null : fee ?? this.fee,
      isFeeTooHigh: isFeeTooHigh ?? this.isFeeTooHigh,
    );
  }

  @override
  List<Object?> get props => [status, invoice, asset, fee, isFeeTooHigh];
}

/// What the user confirms before an Open CryptoPay payment is signed.
class OpenCryptoPayConfirmation {
  const OpenCryptoPayConfirmation({
    required this.receiverName,
    required this.receiverAddress,
    required this.amount,
    required this.asset,
    required this.fee,
  });

  final String receiverName;
  final String receiverAddress;
  final BigInt amount;
  final Asset asset;
  final OpenCryptoPayNetworkFee fee;

  Blockchain get blockchain => Blockchain.getFromChainId(asset.chainId);

  String get formattedAmount =>
      '${formatFixed(amount, asset.decimals)} ${asset.symbol}';
}
