import 'dart:async';
import 'dart:developer' as developer;

import 'package:deuro_wallet/generated/i18n.dart';
import 'package:deuro_wallet/models/asset.dart';
import 'package:deuro_wallet/models/blockchain.dart';
import 'package:deuro_wallet/navigator_key.dart';
import 'package:deuro_wallet/packages/open_crypto_pay/exceptions.dart';
import 'package:deuro_wallet/packages/open_crypto_pay/models.dart';
import 'package:deuro_wallet/packages/open_crypto_pay/open_crypto_pay_fee.dart';
import 'package:deuro_wallet/packages/open_crypto_pay/open_crypto_pay_service.dart';
import 'package:deuro_wallet/packages/service/app_store.dart';
import 'package:deuro_wallet/packages/service/balance_service.dart';
import 'package:deuro_wallet/packages/utils/default_assets.dart';
import 'package:deuro_wallet/packages/utils/format_fixed.dart';
import 'package:deuro_wallet/packages/utils/parse_fixed.dart';
import 'package:deuro_wallet/packages/wallet/create_transaction.dart';
import 'package:deuro_wallet/screens/send_invoice/bloc/expiry_cubit.dart';
import 'package:deuro_wallet/screens/transaction_sent/transaction_sent_page.dart';
import 'package:deuro_wallet/widgets/confirm_bottom_sheet.dart';
import 'package:deuro_wallet/widgets/error_bottom_sheet.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:web3dart/web3dart.dart'
    show CredentialsWithKnownAddress, Web3Client;

part 'send_invoice_event.dart';
part 'send_invoice_state.dart';

/// Asks the user to confirm a payment; resolves to `true` only on confirmation.
typedef ConfirmOpenCryptoPayPayment = Future<bool> Function(
    OpenCryptoPayConfirmation confirmation);

typedef ShowSendInvoiceError = Future<void> Function(String message);

class SendInvoiceBloc extends Bloc<SendInvoiceEvent, SendInvoiceState> {
  SendInvoiceBloc(
    this._appStore,
    this._openCryptoPayService,
    this._balanceService, {
    required OpenCryptoPayRequest invoice,
    ConfirmOpenCryptoPayPayment? confirmPayment,
    ShowSendInvoiceError? showError,
  })  : expiryCubit = ExpiryCubit(invoice.expiration),
        _confirmPayment = confirmPayment ?? _showConfirmBottomSheet,
        _showError = showError ?? _showErrorBottomSheet,
        super(SendInvoiceState(invoice: invoice)) {
    on<ChainChanged>(_onChainChanged);
    on<CancelInvoice>(_onCancelInvoice);
    on<SendSubmitted>(_onSubmitted);

    add(ChainChanged(state.blockchain));
    _selectPreferredBlockchain();
  }

  @override
  Future<void> close() async {
    await expiryCubit.close();
    return super.close();
  }

  final ExpiryCubit expiryCubit;

  final AppStore _appStore;
  final OpenCryptoPayService _openCryptoPayService;
  final BalanceService _balanceService;
  final ConfirmOpenCryptoPayPayment _confirmPayment;
  final ShowSendInvoiceError _showError;
  int _feePreviewId = 0;

  Future<void> _onChainChanged(
      ChainChanged event, Emitter<SendInvoiceState> emit) async {
    // The chain stays fixed while a payment is being confirmed or sent.
    if (state.status != SendStatus.initial) return;

    final asset = _getAsset(event.blockchain);
    emit(state.copyWith(asset: asset, clearFee: true, isFeeTooHigh: false));
    final previewId = ++_feePreviewId;
    bool isCurrentPreview() =>
        previewId == _feePreviewId && state.status == SendStatus.initial;

    // Preview of the network fee before the payee's receiving address is
    // known. The fee that is signed is computed again on submit and shown in
    // the confirmation.
    try {
      final client = _appStore.getClient(asset.chainId);
      final gasPrice = await _resolveGasPrice(client, event.blockchain);
      final gasLimit = await estimateERC20TransferGas(
        client,
        sender: _credentials.address,
        receiveAddress: _credentials.address.hexEip55,
        amount: state.dEuroAmount,
        contractAddress: asset.address,
        chainId: asset.chainId,
      );
      if (!isCurrentPreview()) return;
      emit(state.copyWith(
          fee:
              OpenCryptoPayNetworkFee(gasPrice: gasPrice, gasLimit: gasLimit)));
    } on OpenCryptoPayFeeTooHighException catch (_) {
      if (!isCurrentPreview()) return;
      emit(state.copyWith(isFeeTooHigh: true));
    } catch (e) {
      developer.log('Error during fee estimation',
          error: e, name: 'SendInvoiceBloc');
    }
  }

  Future<void> _onCancelInvoice(
          CancelInvoice event, Emitter<SendInvoiceState> emit) =>
      _openCryptoPayService.cancelOpenCryptoPayRequest(state.invoice);

  Future<void> _onSubmitted(
      SendSubmitted event, Emitter<SendInvoiceState> emit) async {
    // A fee flagged as too high by the preview is checked again here against
    // the current node price.
    if (state.status != SendStatus.initial) return;
    // A fee preview still running must not replace the fee of this payment.
    _feePreviewId++;

    final asset = state.asset;
    final blockchain = state.blockchain;
    final credentials = _credentials;

    emit(state.copyWith(status: SendStatus.inProgress));
    var isSigned = false;
    final String id;
    try {
      final client = _appStore.getClient(asset.chainId);
      final gasPrice = await _resolveGasPrice(client, blockchain);
      if (state.isFeeTooHigh) emit(state.copyWith(isFeeTooHigh: false));

      final uri = await _openCryptoPayService.getOpenCryptoPayAddress(
          state.invoice, asset);
      final amount = parseFixed(uri.amount, asset.decimals);

      final gasLimit = await estimateERC20TransferGas(
        client,
        sender: credentials.address,
        receiveAddress: uri.address,
        amount: amount,
        contractAddress: asset.address,
        chainId: asset.chainId,
      );
      final fee =
          OpenCryptoPayNetworkFee(gasPrice: gasPrice, gasLimit: gasLimit);
      emit(state.copyWith(fee: fee, isFeeTooHigh: false));

      final nativeBalance = await client.getBalance(credentials.address);
      if (nativeBalance.getInWei < fee.total) {
        emit(state.copyWith(status: SendStatus.initial));
        await _showError(S.current
            .error_not_enough_money(blockchain.nativeSymbol, blockchain.name));
        return;
      }

      if (_isInvoiceExpired) {
        emit(state.copyWith(status: SendStatus.initial));
        return;
      }

      final confirmed = await _confirmPayment(OpenCryptoPayConfirmation(
        receiverName: state.invoice.receiverName,
        receiverAddress: uri.address,
        amount: amount,
        asset: asset,
        fee: fee,
      ));
      // The invoice may have expired while the confirmation was open.
      if (!confirmed || _isInvoiceExpired) {
        emit(state.copyWith(status: SendStatus.initial));
        return;
      }

      final transaction = await prepareERC20Transaction(
        client,
        currentAccount: credentials,
        receiveAddress: uri.address,
        amount: amount,
        contractAddress: asset.address,
        chainId: asset.chainId,
        gasPrice: fee.gasPrice,
        maxGas: fee.gasLimit,
      );
      isSigned = true;

      id = await _openCryptoPayService.commitOpenCryptoPayRequest(
          '0x$transaction',
          request: state.invoice,
          asset: asset);
    } on OpenCryptoPayFeeTooHighException catch (e) {
      emit(state.copyWith(
          status: SendStatus.initial, clearFee: true, isFeeTooHigh: true));
      await _showError(e.message);
      return;
    } catch (e) {
      developer.log('Error during send!', error: e, name: 'SendInvoiceBloc');
      // Before signing the payment can be retried; once a transaction is
      // signed and handed over it must not be signed a second time.
      emit(state.copyWith(
          status: isSigned ? SendStatus.failure : SendStatus.initial));
      await _showError(S.current.open_crypto_pay_send_failed);
      return;
    }

    developer.log(id, name: 'SendInvoiceBloc');
    emit(state.copyWith(status: SendStatus.success));

    if (navigatorKey.currentContext != null) {
      navigatorKey.currentContext?.pop();
      showCupertinoSheet(
        context: navigatorKey.currentContext!,
        pageBuilder: (_) => TransactionSentPage(
          title: S.current.transaction_sent,
          transactionId: id,
          blockchain: blockchain,
        ),
      );
    }
  }

  CredentialsWithKnownAddress get _credentials =>
      _appStore.wallet.currentAccount.primaryAddress;

  bool get _isInvoiceExpired =>
      !DateTime.now().isBefore(expiryCubit.expiryDate);

  /// The gas price to sign: the payee's minimum, bounded by the node's price.
  Future<BigInt> _resolveGasPrice(
      Web3Client client, Blockchain blockchain) async {
    final method = state.invoice.methods[blockchain.name];
    if (method == null || method.isEmpty) {
      throw OpenCryptoPayException('No payment method for ${blockchain.name}');
    }
    final nodeGasPrice = await client.getGasPrice();
    return resolveOpenCryptoPayGasPrice(
      payeeMinGasPrice: BigInt.from(method.first.gasFee),
      nodeGasPrice: nodeGasPrice.getInWei,
    );
  }

  static Future<bool> _showConfirmBottomSheet(
      OpenCryptoPayConfirmation confirmation) async {
    final context = navigatorKey.currentContext;
    if (context == null) return false;

    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      builder: (context) => ConfirmBottomSheet(
        onConfirm: () => context.pop(true),
        title: S.current.open_crypto_pay_confirm_title,
        message: S.current.open_crypto_pay_confirm_content(
          confirmation.formattedAmount,
          confirmation.receiverName,
          confirmation.receiverAddress,
        ),
        fee: confirmation.fee.formattedTotal,
        feeSymbol: confirmation.blockchain.nativeSymbol,
      ),
    );
    return confirmed == true;
  }

  static Future<void> _showErrorBottomSheet(String message) async {
    final context = navigatorKey.currentContext;
    if (context == null) return;
    await showModalBottomSheet<void>(
      context: context,
      builder: (_) => ErrorBottomSheet(message: message),
    );
  }

  Future<void> _selectPreferredBlockchain() async {
    for (final blockchain in [
      Blockchain.base,
      Blockchain.arbitrum,
      Blockchain.optimism,
      Blockchain.polygon,
      Blockchain.ethereum
    ]) {
      final asset = _getAsset(blockchain);
      final balance =
          await _balanceService.getBalance(asset, _appStore.primaryAddress);
      if (balance == null) continue;
      if (balance.balance > state.dEuroAmount) {
        add(ChainChanged(blockchain));
        break;
      }
    }
  }

  Asset _getAsset(Blockchain blockchain) {
    switch (blockchain) {
      case Blockchain.ethereum:
        return dEUROAsset;
      case Blockchain.polygon:
        return dEUROPolygonAsset;
      case Blockchain.arbitrum:
        return dEUROArbitrumAsset;
      case Blockchain.base:
        return dEUROBaseAsset;
      case Blockchain.optimism:
        return dEUROOptimismAsset;
    }
  }
}
