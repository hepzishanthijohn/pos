import 'dart:io' show Directory, Platform;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:hive/hive.dart';
import 'package:hive_flutter/hive_flutter.dart'; // 👈 for web-safe init
import 'package:path_provider/path_provider.dart'; // desktop/mobile only
import 'package:rcspos/localdb/CategorySQLiteHelper.dart';
import 'package:rcspos/localdb/CloseSessionSqliteHelper.dart';
import 'package:rcspos/localdb/HeldOrderSQLiteHelper.dart';
import 'package:rcspos/localdb/PaymentMethodSQLiteHelper.dart';

import 'package:rcspos/localdb/customersqlitehelper.dart';
import 'package:rcspos/localdb/localshop_sqlite_helper.dart';

import 'package:rcspos/localdb/orders_sqlite_helper.dart';
import 'package:rcspos/localdb/posconfigsqlitehelper.dart';
import 'package:rcspos/localdb/product_sqlite_helper.dart';
import 'package:rcspos/localdb/purchaseDbHelper.dart';
import 'package:rcspos/screens/localshopprice.dart';

import 'package:rcspos/screens/loginpage.dart';
import 'package:rcspos/screens/home.dart';
import 'package:rcspos/offlinelineNote.dart';
import 'package:connectivity_plus/connectivity_plus.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
   await OrderSQLiteHelper().init();
   await Customersqlitehelper.instance.init();
    final dbHelper = PurchaseDBHelper();
  final path = await dbHelper.getDbPath();
    final localpricedbpath = await LocalShopPriceSQLiteHelper();
  // final localpricedbpath = await LocalShopPriceSQLiteHelper().getDbPath();
  debugPrint("🗂 Purchase Database Path: $path");
  debugPrint("🗂 localprice db Path: $localpricedbpath");
   await PaymentMethodSQLiteHelper.instance.init();
  // await localpricedbpath.deleteLocalPricesDb();
  //  await ProductSQLiteHelper().clearProducts();
//  await posConfigSQLiteHelper.instance.deleteDatabaseFile();
await posConfigSQLiteHelper.instance.database;
  final dbpath =await posConfigSQLiteHelper.instance.getDatabasePath();
  debugPrint('posconfig dbpath: $dbpath');
  //  await Customersqlitehelper.instance.clearCustomersTable();
await ProductSQLiteHelper().init();

await PaymentMethodSQLiteHelper.instance.init();
final paymentpath = PaymentMethodSQLiteHelper.instance.dbpath;
print('Database path: $paymentpath');

final dbPath = await CloseSessionSQLiteHelper.instance.getDbPath();
print('Close session DB path: $dbPath');


final categorypath = await CategorySQLiteHelper().getDatabasePath();
print('Category DB path: $categorypath');

final heldOrderHelper = HeldOrderSQLiteHelper.instance;
await heldOrderHelper.init(); // Ensure DB initialized
print('Held Orders DB path: ${heldOrderHelper.dbPath ?? "Not available"}');

//say hello
// heldOrderHelper.clearAllHeldOrders();

// final purchaseDb = PurchaseDBHelper();
// await purchaseDb.deleteAllPurchases();

// final orderDb = OrderSQLiteHelper();
// await orderDb.init(); // Only if not already initialized
// orderDb.deleteAllOrders();

// await CloseSessionSQLiteHelper.instance.deleteDatabaseFile();
// await OrderSQLiteHelper().deleteDatabaseFile();
//  await InvoiceDBHelper().deleteExistingDatabase();
//  await InvoiceDBHelper().database;
//  debugPrint("✅ Invoice database recreated successfully.");

  // Platform-specific Hive initialization
  if (!kIsWeb) { // For mobile and desktop
    final appDocDir = await getApplicationDocumentsDirectory();
    Hive.init(appDocDir.path);
  } else { // For web
    await Hive.initFlutter(); // Use hive_flutter for web
  }

  await Hive.openBox('login');
  runApp(const MyApp());
}


class MyApp extends StatelessWidget {
  const MyApp({super.key});

  Future<bool> isOnline() async {
    final result = await Connectivity().checkConnectivity();
    return result != ConnectivityResult.none;
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'RCSPOS',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.deepPurple),
        useMaterial3: true,
        // Set the default font family for the entire app
        fontFamily: 'Arial', // <-- This line sets Arial as the default font

        // Define a comprehensive TextTheme
     ),
      home: FutureBuilder<bool>(
        future: isOnline(),
        builder: (context, snapshot) {
          if (!snapshot.hasData) {
            return const Scaffold(
              body: Center(child: CircularProgressIndicator()),
            );
          }

          final online = snapshot.data!;
          return online ? const Login() : const OfflineNotice();
        },
      ),
    );
  }
}
