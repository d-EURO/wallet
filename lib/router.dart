import 'package:deuro_wallet/di.dart';
import 'package:deuro_wallet/models/blockchain.dart';
import 'package:deuro_wallet/navigator_key.dart';
import 'package:deuro_wallet/packages/open_crypto_pay/models.dart';
import 'package:deuro_wallet/packages/service/app_store.dart';
import 'package:deuro_wallet/screens/create_wallet/create_wallet_page.dart';
import 'package:deuro_wallet/screens/dashboard/dashboard_page.dart';
import 'package:deuro_wallet/screens/home/home.dart';
import 'package:deuro_wallet/screens/invest/invest_page.dart';
import 'package:deuro_wallet/screens/receive/receive_page.dart';
import 'package:deuro_wallet/screens/restore_wallet/restore_wallet_page.dart';
import 'package:deuro_wallet/screens/savings/savings_page.dart';
import 'package:deuro_wallet/screens/savings_edit/savings_edit_page.dart';
import 'package:deuro_wallet/screens/send/send_page.dart';
import 'package:deuro_wallet/screens/send_invoice/send_invoice_page.dart';
import 'package:deuro_wallet/screens/settings/settings_page.dart';
import 'package:deuro_wallet/screens/settings_edit_node/settings_edit_node_page.dart';
import 'package:deuro_wallet/screens/settings_languages/settings_languages_page.dart';
import 'package:deuro_wallet/screens/settings_nodes/settings_nodes_page.dart';
import 'package:deuro_wallet/screens/settings_seed/settings_seed_page.dart';
import 'package:deuro_wallet/screens/swap/swap_page.dart';
import 'package:deuro_wallet/screens/transaction_sent/transaction_sent_page.dart';
import 'package:deuro_wallet/screens/web_view/web_view_page.dart';
import 'package:deuro_wallet/screens/welcome/welcome_page.dart';
import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import 'generated/i18n.dart';

export 'package:deuro_wallet/navigator_key.dart';

void setupRouter() {
  getIt.registerSingleton(GoRouter(
    navigatorKey: navigatorKey,
    initialLocation: '/',
    // observers: [GoRouterObserver()],
    routes: <RouteBase>[
      GoRoute(path: "/", builder: (context, state) => HomePage()),
      GoRoute(path: "/welcome", builder: (context, state) => WelcomePage()),
      GoRoute(
          path: "/wallet/create",
          builder: (context, state) => CreateWalletPage()),
      GoRoute(
          path: "/wallet/restore",
          builder: (context, state) => RestoreWalletPage()),
      GoRoute(
          path: "/dashboard",
          builder: (context, state) => DashboardPage(getIt<AppStore>())),
      GoRoute(
          path: "/receive",
          builder: (context, state) => ReceivePage(isBottomSheet: false)),
      GoRoute(
        path: "/send",
        builder: (context, state) => SendPage(
            params: (state.extra as SendRouteParams?) ?? SendRouteParams()),
        routes: [
          GoRoute(
            path: "/openCryptoPay",
            builder: (context, state) =>
                SendInvoicePage(request: state.extra as OpenCryptoPayRequest),
          ),
          GoRoute(
            path: "/success/:txId",
            builder: (context, state) => TransactionSentPage(
              title: S.of(context).transaction_sent,
              transactionId: state.pathParameters["txId"]!,
              blockchain: Blockchain.ethereum,
            ),
          ),
        ],
      ),
      GoRoute(
        path: "/settings",
        routes: [
          GoRoute(
              path: '/languages',
              builder: (context, state) => SettingsLanguagePage()),
          GoRoute(
              path: '/seed', builder: (context, state) => SettingsSeedPage()),
          GoRoute(
            path: '/nodes',
            builder: (context, state) => SettingsNodesPage(),
            routes: [
              GoRoute(
                path: "/:chainId",
                builder: (context, state) => SettingsEditNodePage(
                  blockchain: Blockchain.getFromChainId(
                    int.parse(state.pathParameters["chainId"]!),
                  ),
                ),
              ),
            ],
          ),
        ],
        builder: (context, state) => SettingsPage(),
      ),
      GoRoute(
        path: "/swap",
        builder: (context, state) => SwapPage(),
      ),
      GoRoute(
        path: "/invest",
        builder: (context, state) => InvestPage(),
      ),
      GoRoute(
        path: "/savings",
        routes: [
          GoRoute(
              path: '/add',
              builder: (context, state) => SavingsEditPage(isAdding: true)),
          GoRoute(
              path: '/remove',
              builder: (context, state) => SavingsEditPage(isAdding: false)),
        ],
        builder: (context, state) => SavingsPage(),
      ),
      GoRoute(
          path: '/webView',
          builder: (context, state) =>
              WebViewPage(state.extra as WebViewRouteParams)),
    ],
  ));
}
