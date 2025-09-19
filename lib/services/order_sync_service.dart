import 'dart:convert';
import 'dart:io';
import 'package:hive/hive.dart';
import 'package:http/http.dart' as http;
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:rcspos/localdb/purchaseDbHelper.dart';
import 'package:rcspos/utils/urls.dart';

class OrderSyncService {
  static Future<void> syncUnsyncedOrders() async {
    final online = await Connectivity().checkConnectivity();
    if (online != ConnectivityResult.none) {
      final purchaseDb = PurchaseDBHelper();
      final unsyncedOrders = await purchaseDb.getUnsyncedPurchases();
      if (unsyncedOrders.isNotEmpty) {
        print('🔄 Syncing ${unsyncedOrders.length} unsynced orders...');
        final box = await Hive.openBox('login');
        final rawSession = box.get('session_id');
        if (rawSession == null || (rawSession as String).trim().isEmpty) {
          print("❌ No session ID available for posting order.");
          return;
        }
        final sessionId = rawSession.startsWith('session_id=')
            ? rawSession
            : 'session_id=$rawSession';
        for (var order in unsyncedOrders) {
          try {
            final response = await http.post(
              Uri.parse('$baseurl/web/dataset/call_kw/pos.order/create_from_ui'),
              headers: {
                'Content-Type': 'application/json',
                'Accept': 'application/json',
                HttpHeaders.cookieHeader: sessionId,
                'Cookie': sessionId,
              },
              body: jsonEncode({'params': order}),
            );
            if (response.statusCode == 200) {
              await purchaseDb.markPurchaseAsSynced(order['order_id'].toString());
              print('✅ Order ${order['order_id']} synced successfully.');
            } else {
              print('❌ Failed to sync order ${order['order_id']}: ${response.statusCode} - ${response.body}');
            }
          } catch (e) {
            print('❌ Error syncing order ${order['order_id']}: $e');
          }
        }
      }
    }
  }
}
