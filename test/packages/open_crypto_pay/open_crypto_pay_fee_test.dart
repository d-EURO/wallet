import 'package:deuro_wallet/packages/open_crypto_pay/exceptions.dart';
import 'package:deuro_wallet/packages/open_crypto_pay/open_crypto_pay_fee.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final nodeGasPrice = BigInt.from(1000000000); // 1 gwei

  group('resolveOpenCryptoPayGasPrice', () {
    test('uses the payee minimum when it is within the bound', () {
      final payeeMin = BigInt.from(1500000000);
      expect(
        resolveOpenCryptoPayGasPrice(
            payeeMinGasPrice: payeeMin, nodeGasPrice: nodeGasPrice),
        payeeMin,
      );
    });

    test('accepts a payee minimum of exactly the bound', () {
      final payeeMin = nodeGasPrice * BigInt.from(kMaxPayeeGasPriceFactor);
      expect(
        resolveOpenCryptoPayGasPrice(
            payeeMinGasPrice: payeeMin, nodeGasPrice: nodeGasPrice),
        payeeMin,
      );
    });

    test('uses the node price when the payee minimum is lower', () {
      expect(
        resolveOpenCryptoPayGasPrice(
            payeeMinGasPrice: BigInt.from(10), nodeGasPrice: nodeGasPrice),
        nodeGasPrice,
      );
      expect(
        resolveOpenCryptoPayGasPrice(
            payeeMinGasPrice: BigInt.zero, nodeGasPrice: nodeGasPrice),
        nodeGasPrice,
      );
    });

    test('rejects a payee minimum above the bound', () {
      expect(
        () => resolveOpenCryptoPayGasPrice(
            payeeMinGasPrice:
                nodeGasPrice * BigInt.from(kMaxPayeeGasPriceFactor) +
                    BigInt.one,
            nodeGasPrice: nodeGasPrice),
        throwsA(isA<OpenCryptoPayFeeTooHighException>()),
      );
    });
  });

  group('OpenCryptoPayNetworkFee', () {
    test('total is gas price times gas limit', () {
      final fee = OpenCryptoPayNetworkFee(
          gasPrice: BigInt.from(2000000000), gasLimit: BigInt.from(52000));
      expect(fee.total, BigInt.from(104000000000000));
      expect(fee.formattedTotal, '0.000104');
    });

    test('formatted total is rounded up, never below the signed maximum', () {
      final fee = OpenCryptoPayNetworkFee(
          gasPrice: BigInt.from(1500000000), gasLimit: BigInt.from(52391));
      expect(fee.total, BigInt.from(78586500000000)); // 0.0000785865
      expect(fee.formattedTotal, '0.000079');
    });

    test('formatted total below 0.000001 is shown as an upper bound', () {
      final fee = OpenCryptoPayNetworkFee(
          gasPrice: BigInt.from(1000), gasLimit: BigInt.from(21000));
      expect(fee.formattedTotal, '< 0.000001');
    });
  });
}
