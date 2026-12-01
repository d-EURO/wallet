import 'dart:async';
import 'dart:typed_data';

import 'package:deuro_wallet/generated/i18n.dart';
import 'package:deuro_wallet/models/asset.dart';
import 'package:deuro_wallet/models/balance.dart';
import 'package:deuro_wallet/models/blockchain.dart';
import 'package:deuro_wallet/packages/open_crypto_pay/models.dart';
import 'package:deuro_wallet/packages/open_crypto_pay/open_crypto_pay_fee.dart';
import 'package:deuro_wallet/packages/open_crypto_pay/open_crypto_pay_service.dart';
import 'package:deuro_wallet/packages/service/app_store.dart';
import 'package:deuro_wallet/packages/service/balance_service.dart';
import 'package:deuro_wallet/packages/wallet/payment_uri.dart';
import 'package:deuro_wallet/packages/wallet/wallet.dart';
import 'package:deuro_wallet/screens/send_invoice/bloc/send_invoice_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:web3dart/web3dart.dart' hide Wallet;

const _testSeed = 'test test test test test test test test test test test junk';
const _payeeAddress = '0x00000000000000000000000000000000000000aa';
final _gwei = BigInt.from(1000000000);

/// Node client double: answers fee queries and records what gets signed.
class FakeNodeClient implements Web3Client {
  FakeNodeClient({
    required this.gasPrice,
    required this.gasEstimate,
    required this.nativeBalance,
  });

  BigInt gasPrice;
  BigInt gasEstimate;
  BigInt nativeBalance;
  bool failEstimate = false;

  /// When set, the next estimate waits for it and returns [previewEstimate].
  Completer<void>? estimateGate;
  BigInt previewEstimate = BigInt.from(21000);

  final signedTransactions = <Transaction>[];
  final signedChainIds = <int?>[];

  @override
  Future<EtherAmount> getGasPrice() async => EtherAmount.inWei(gasPrice);

  @override
  Future<BigInt> estimateGas({
    EthereumAddress? sender,
    EthereumAddress? to,
    EtherAmount? value,
    BigInt? amountOfGas,
    EtherAmount? gasPrice,
    EtherAmount? maxPriorityFeePerGas,
    EtherAmount? maxFeePerGas,
    Uint8List? data,
    @Deprecated('') BlockNum? atBlock,
  }) async {
    if (failEstimate) throw StateError('execution reverted');
    final gate = estimateGate;
    if (gate != null) {
      estimateGate = null;
      await gate.future;
      return previewEstimate;
    }
    return gasEstimate;
  }

  @override
  Future<EtherAmount> getBalance(EthereumAddress address,
          {BlockNum? atBlock}) async =>
      EtherAmount.inWei(nativeBalance);

  @override
  Future<Uint8List> signTransaction(
    Credentials cred,
    Transaction transaction, {
    int? chainId = 1,
    bool fetchChainIdFromNetworkId = false,
  }) async {
    signedTransactions.add(transaction);
    signedChainIds.add(chainId);
    return Uint8List.fromList([0xde, 0xad]);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeAppStore extends AppStore {
  FakeAppStore(this.client) {
    wallet = Wallet(1, 'test', _testSeed);
  }

  final FakeNodeClient client;

  @override
  Web3Client getClient(int chainId) => client;
}

class FakeBalanceService implements BalanceService {
  @override
  Future<Balance?> getBalance(Asset asset, String address) async => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Payment request double: hands out the payee address and records commits.
class FakeOpenCryptoPayService implements OpenCryptoPayService {
  final committedTransactions = <String>[];
  bool failCommit = false;

  @override
  Future<ERC681URI> getOpenCryptoPayAddress(
          OpenCryptoPayRequest request, Asset asset) async =>
      ERC681URI(
        chainId: asset.chainId,
        address: _payeeAddress,
        amount: '4.9',
        contractAddress: asset.address,
      );

  @override
  Future<String> commitOpenCryptoPayRequest(
    String txHex, {
    required OpenCryptoPayRequest request,
    required Asset asset,
  }) async {
    committedTransactions.add(txHex);
    if (failCommit) throw Exception('commit rejected');
    return '0xtxid';
  }

  @override
  Future<void> cancelOpenCryptoPayRequest(OpenCryptoPayRequest request) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

OpenCryptoPayRequest _invoice(BigInt payeeMinGasPrice) => OpenCryptoPayRequest(
      amount: '4.90',
      amountSymbol: 'EUR',
      receiverName: 'Test Merchant',
      expiration: DateTime.now().add(const Duration(minutes: 5)),
      callbackUrl: 'https://payee.example/cb/1',
      quote: 'quote-1',
      methods: {
        for (final blockchain in Blockchain.values)
          blockchain.name: [
            OpenCryptoPayQuoteAsset('dEURO', '4.9', payeeMinGasPrice.toInt()),
          ],
      },
    );

Future<void> _settle() async {
  for (var i = 0; i < 50; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeNodeClient client;
  late FakeOpenCryptoPayService service;
  late List<OpenCryptoPayConfirmation> confirmations;
  late List<String> errors;
  late bool confirmAnswer;
  late SendInvoiceBloc bloc;

  SendInvoiceBloc buildBloc(BigInt payeeMinGasPrice,
      {void Function(OpenCryptoPayConfirmation)? onConfirm}) {
    bloc = SendInvoiceBloc(
      FakeAppStore(client),
      service,
      FakeBalanceService(),
      invoice: _invoice(payeeMinGasPrice),
      confirmPayment: (confirmation) async {
        confirmations.add(confirmation);
        onConfirm?.call(confirmation);
        return confirmAnswer;
      },
      showError: (message) async => errors.add(message),
    );
    return bloc;
  }

  setUpAll(() => S.current = const S());

  setUp(() {
    client = FakeNodeClient(
      gasPrice: _gwei,
      gasEstimate: BigInt.from(52391),
      nativeBalance: BigInt.from(10).pow(18),
    );
    service = FakeOpenCryptoPayService();
    confirmations = [];
    errors = [];
    confirmAnswer = true;
  });

  tearDown(() => bloc.close());

  for (final blockchain in Blockchain.values) {
    group(blockchain.name, () {
      test('fee within bound: signed fee equals the displayed fee', () async {
        final payeeMin = _gwei * BigInt.from(3) ~/ BigInt.from(2); // 1.5x
        buildBloc(payeeMin);
        bloc.add(ChainChanged(blockchain));
        await _settle();

        expect(
            bloc.state.fee,
            OpenCryptoPayNetworkFee(
                gasPrice: payeeMin, gasLimit: client.gasEstimate));

        bloc.add(const SendSubmitted());
        await _settle();

        expect(confirmations, hasLength(1));
        final confirmation = confirmations.single;
        expect(confirmation.receiverName, 'Test Merchant');
        expect(confirmation.receiverAddress, _payeeAddress);
        expect(confirmation.formattedAmount, '4.9 dEURO');
        expect(confirmation.fee, bloc.state.fee);

        expect(client.signedTransactions, hasLength(1));
        final signed = client.signedTransactions.single;
        expect(signed.gasPrice?.getInWei, confirmation.fee.gasPrice);
        expect(BigInt.from(signed.maxGas!), confirmation.fee.gasLimit);
        expect(signed.gasPrice!.getInWei * BigInt.from(signed.maxGas!),
            confirmation.fee.total);
        expect(signed.isEIP1559, isFalse);
        expect(client.signedChainIds.single, blockchain.chainId);

        expect(service.committedTransactions, ['0xdead']);
        expect(bloc.state.status, SendStatus.success);
        expect(errors, isEmpty);
      });

      test('payee minimum below node price: node price is signed', () async {
        buildBloc(BigInt.one);
        bloc.add(ChainChanged(blockchain));
        await _settle();
        bloc.add(const SendSubmitted());
        await _settle();

        expect(confirmations.single.fee.gasPrice, _gwei);
        expect(client.signedTransactions.single.gasPrice?.getInWei, _gwei);
      });

      test('fee above bound: error state and nothing is signed', () async {
        final payeeMin =
            _gwei * BigInt.from(kMaxPayeeGasPriceFactor) + BigInt.one;
        buildBloc(payeeMin);
        bloc.add(ChainChanged(blockchain));
        await _settle();

        expect(bloc.state.isFeeTooHigh, isTrue);
        expect(bloc.state.fee, isNull);

        bloc.add(const SendSubmitted());
        await _settle();

        expect(confirmations, isEmpty);
        expect(client.signedTransactions, isEmpty);
        expect(service.committedTransactions, isEmpty);
        expect(bloc.state.isFeeTooHigh, isTrue);
        expect(errors, [S.current.open_crypto_pay_fee_too_high]);
      });
    });
  }

  test('fee exceeding the bound at submit time is rejected', () async {
    final payeeMin = _gwei * BigInt.from(kMaxPayeeGasPriceFactor);
    buildBloc(payeeMin);
    await _settle();
    expect(bloc.state.isFeeTooHigh, isFalse);

    // The node price drops after the preview, so the payee minimum is now
    // above the bound.
    client.gasPrice = _gwei ~/ BigInt.two;
    bloc.add(const SendSubmitted());
    await _settle();

    expect(bloc.state.isFeeTooHigh, isTrue);
    expect(bloc.state.fee, isNull);
    expect(bloc.state.status, SendStatus.initial);
    expect(errors, [S.current.open_crypto_pay_fee_too_high]);
    expect(confirmations, isEmpty);
    expect(client.signedTransactions, isEmpty);
    expect(service.committedTransactions, isEmpty);
  });

  test('fee too high in the preview: Pay checks the current node price again',
      () async {
    final payeeMin = _gwei * BigInt.from(3); // 3x the node price
    buildBloc(payeeMin);
    await _settle();
    expect(bloc.state.isFeeTooHigh, isTrue);

    // The node price rises, so the payee minimum is now within the bound.
    client.gasPrice = _gwei * BigInt.two;
    bloc.add(const SendSubmitted());
    await _settle();

    expect(bloc.state.isFeeTooHigh, isFalse);
    expect(confirmations.single.fee.gasPrice, payeeMin);
    expect(client.signedTransactions.single.gasPrice?.getInWei, payeeMin);
    expect(errors, isEmpty);
  });

  test(
      'fee accepted on Pay clears the too-high flag even if a later step fails',
      () async {
    buildBloc(_gwei * BigInt.from(3)); // 3x the node price
    await _settle();
    expect(bloc.state.isFeeTooHigh, isTrue);

    client.gasPrice = _gwei * BigInt.two; // now within the bound
    client.failEstimate = true;
    bloc.add(const SendSubmitted());
    await _settle();

    expect(bloc.state.isFeeTooHigh, isFalse);
    expect(bloc.state.status, SendStatus.initial);
    expect(errors, [S.current.open_crypto_pay_send_failed]);
    expect(client.signedTransactions, isEmpty);
  });

  test('nothing is signed or sent before the confirmation', () async {
    int? signedAtConfirmation;
    int? committedAtConfirmation;
    buildBloc(_gwei, onConfirm: (_) {
      signedAtConfirmation = client.signedTransactions.length;
      committedAtConfirmation = service.committedTransactions.length;
    });
    await _settle();
    bloc.add(const SendSubmitted());
    await _settle();

    expect(confirmations, hasLength(1));
    expect(signedAtConfirmation, 0);
    expect(committedAtConfirmation, 0);
    expect(client.signedTransactions, hasLength(1));
    expect(service.committedTransactions, hasLength(1));
  });

  test('invoice expired during the confirmation: nothing is signed or sent',
      () async {
    buildBloc(_gwei, onConfirm: (_) {
      bloc.expiryCubit.expiryDate =
          DateTime.now().subtract(const Duration(seconds: 1));
    });
    await _settle();
    bloc.add(const SendSubmitted());
    await _settle();

    expect(confirmations, hasLength(1));
    expect(client.signedTransactions, isEmpty);
    expect(service.committedTransactions, isEmpty);
    expect(bloc.state.status, SendStatus.initial);
  });

  test('invoice expired before the confirmation: no confirmation is shown',
      () async {
    buildBloc(_gwei);
    await _settle();
    bloc.expiryCubit.expiryDate =
        DateTime.now().subtract(const Duration(seconds: 1));
    bloc.add(const SendSubmitted());
    await _settle();

    expect(confirmations, isEmpty);
    expect(client.signedTransactions, isEmpty);
    expect(service.committedTransactions, isEmpty);
  });

  test('error before signing: error shown and Pay can be retried', () async {
    buildBloc(_gwei);
    await _settle();
    client.failEstimate = true;
    bloc.add(const SendSubmitted());
    await _settle();

    expect(errors, [S.current.open_crypto_pay_send_failed]);
    expect(confirmations, isEmpty);
    expect(client.signedTransactions, isEmpty);
    expect(bloc.state.status, SendStatus.initial);

    client.failEstimate = false;
    bloc.add(const SendSubmitted());
    await _settle();

    expect(client.signedTransactions, hasLength(1));
    expect(bloc.state.status, SendStatus.success);
  });

  test('error after signing: error shown and nothing is signed again',
      () async {
    service.failCommit = true;
    buildBloc(_gwei);
    await _settle();
    bloc.add(const SendSubmitted());
    await _settle();

    expect(errors, [S.current.open_crypto_pay_send_failed]);
    expect(client.signedTransactions, hasLength(1));
    expect(bloc.state.status, SendStatus.failure);

    bloc.add(const SendSubmitted());
    await _settle();

    expect(client.signedTransactions, hasLength(1));
    expect(service.committedTransactions, hasLength(1));
  });

  test('a fee preview finishing during a payment does not replace its fee',
      () async {
    final gate = Completer<void>();
    client.estimateGate = gate;
    confirmAnswer = false;
    buildBloc(_gwei, onConfirm: (_) => gate.complete());
    await _settle();
    expect(bloc.state.fee, isNull); // preview still waiting

    bloc.add(const SendSubmitted());
    await _settle();

    expect(confirmations, hasLength(1));
    expect(confirmations.single.fee.gasLimit, client.gasEstimate);
    expect(bloc.state.fee, confirmations.single.fee);
    expect(bloc.state.status, SendStatus.initial);
  });

  test('chain changes are ignored while a payment is in progress', () async {
    buildBloc(_gwei, onConfirm: (_) => bloc.add(ChainChanged(Blockchain.base)));
    await _settle();
    bloc.add(const SendSubmitted());
    await _settle();

    expect(bloc.state.blockchain, Blockchain.ethereum);
    expect(bloc.state.fee, confirmations.single.fee);
    expect(client.signedChainIds.single, Blockchain.ethereum.chainId);
  });

  test('declined confirmation: nothing is signed or sent', () async {
    confirmAnswer = false;
    buildBloc(_gwei);
    await _settle();
    bloc.add(const SendSubmitted());
    await _settle();

    expect(confirmations, hasLength(1));
    expect(client.signedTransactions, isEmpty);
    expect(service.committedTransactions, isEmpty);
    expect(bloc.state.status, SendStatus.initial);
  });

  test('native balance below the fee: no confirmation, nothing signed',
      () async {
    client.nativeBalance = BigInt.from(1000);
    buildBloc(_gwei);
    await _settle();
    bloc.add(const SendSubmitted());
    await _settle();

    expect(errors, hasLength(1));
    expect(confirmations, isEmpty);
    expect(client.signedTransactions, isEmpty);
    expect(service.committedTransactions, isEmpty);
    expect(bloc.state.status, SendStatus.initial);
  });
}
