import 'package:deuro_wallet/packages/wallet/erc20_extension.dart';
import 'package:deuro_wallet/packages/wallet/transaction_priority.dart';
import 'package:erc20/erc20.dart';
import 'package:web3dart/web3dart.dart';

Future<Future<String> Function()> createNativeTransaction(
  Web3Client client, {
  required Credentials currentAccount,
  required String receiveAddress,
  required BigInt amount,
  required String contractAddress,
  required int chainId,
  required TransactionPriority priority,
}) async {
  final transaction = Transaction(
    from: currentAccount.address,
    to: EthereumAddress.fromHex(receiveAddress),
    maxPriorityFeePerGas:
        chainId == 1 ? EtherAmount.fromInt(EtherUnit.gwei, priority.tip) : null,
    value: EtherAmount.inWei(amount),
  );

  var signedTransaction = await client
      .signTransaction(currentAccount, transaction, chainId: chainId);

  return () =>
      client.sendRawTransaction(prependTransactionType(2, signedTransaction));
}

Future<Future<String> Function()> createERC20Transaction(
  Web3Client client, {
  required Credentials currentAccount,
  required String receiveAddress,
  required BigInt amount,
  required String contractAddress,
  required int chainId,
  required TransactionPriority priority,
}) async {
  final transaction = Transaction(
    from: currentAccount.address,
    to: EthereumAddress.fromHex(contractAddress),
    maxPriorityFeePerGas:
        chainId == 1 ? EtherAmount.fromInt(EtherUnit.gwei, priority.tip) : null,
    value: EtherAmount.zero(),
  );

  final erc20 = ERC20(
    client: client,
    address: EthereumAddress.fromHex(contractAddress),
    chainId: chainId,
  );

  return () => erc20.transfer(
        EthereumAddress.fromHex(receiveAddress),
        amount,
        credentials: currentAccount,
        transaction: transaction,
      );
}

Future<String> prepareERC20Transaction(
  Web3Client client, {
  required Credentials currentAccount,
  required String receiveAddress,
  required BigInt amount,
  required String contractAddress,
  required int chainId,
  TransactionPriority? priority,
  BigInt? gasPrice,
  BigInt? maxGas,
}) {
  final transaction = Transaction(
    from: currentAccount.address,
    to: EthereumAddress.fromHex(contractAddress),
    maxPriorityFeePerGas: chainId == 1 && priority != null
        ? EtherAmount.fromInt(EtherUnit.gwei, priority.tip)
        : null,
    value: EtherAmount.zero(),
    gasPrice: gasPrice != null ? EtherAmount.inWei(gasPrice) : null,
    maxGas: maxGas?.toInt(),
  );

  final erc20 = ERC20(
    client: client,
    address: EthereumAddress.fromHex(contractAddress),
    chainId: chainId,
  );

  return erc20.prepareTransfer(
    EthereumAddress.fromHex(receiveAddress),
    amount,
    credentials: currentAccount,
    transaction: transaction,
  );
}

/// Estimates the gas of an ERC-20 `transfer` from [sender] to [receiveAddress].
Future<BigInt> estimateERC20TransferGas(
  Web3Client client, {
  required EthereumAddress sender,
  required String receiveAddress,
  required BigInt amount,
  required String contractAddress,
  required int chainId,
}) {
  final erc20 = ERC20(
    client: client,
    address: EthereumAddress.fromHex(contractAddress),
    chainId: chainId,
  );

  return client.estimateGas(
    sender: sender,
    to: erc20.self.address,
    data: erc20.self
        .function('transfer')
        .encodeCall([EthereumAddress.fromHex(receiveAddress), amount]),
  );
}
