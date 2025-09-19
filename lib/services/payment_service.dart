import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:hive/hive.dart';
import 'package:rcspos/localdb/PaymentMethodSQLiteHelper.dart';
import 'package:workmanager/workmanager.dart';
import '../utils/urls.dart';

class PaymentService {
  static const String backgroundTaskName = "paymentMethodBackgroundSync";

  // Initialize local DB (Hive + SQLite)
  Future<void> initLocalDB() async {
    await PaymentMethodSQLiteHelper.instance.init();
  }

  // Fetch payment methods from API
  Future<List<Map<String, dynamic>>> fetchPaymentOptions(int posConfigId) async {
    // First try to get from local SQLite
    final localData = PaymentMethodSQLiteHelper.instance.fetchPaymentMethodsForConfig(posConfigId);
    if (localData.isNotEmpty) {
      // Return local data immediately
      return localData;
    }

    final box = await Hive.openBox('login');
    final rawSession = box.get('session_id');
    if (rawSession == null || (rawSession as String).trim().isEmpty) return [];

    final sessionId = rawSession.startsWith('session_id=')
        ? rawSession
        : 'session_id=$rawSession';

    final url = "$baseurl/api/pos.payment.method?query={id,name,journal_id,company_id,config_ids}";
    try {
      final response = await http.get(
        Uri.parse(url),
        headers: {
          HttpHeaders.cookieHeader: sessionId,
          HttpHeaders.contentTypeHeader: 'application/json',
        },
      );

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data['result'] is List) {
          // Filter by POS config
          List result = data['result'];
          final filtered = result.where((item) {
            final configIds = List<int>.from(item['config_ids'] ?? []);
            return configIds.contains(posConfigId);
          }).toList();

          // Save to SQLite for offline
          await PaymentMethodSQLiteHelper.instance.upsertPaymentMethods(
            List<Map<String, dynamic>>.from(filtered),
          );

          return List<Map<String, dynamic>>.from(filtered);
        }
      }
      return [];
    } catch (e) {
      print("Error fetching payment methods: $e");
      // Fallback: load from local SQLite
      return PaymentMethodSQLiteHelper.instance.fetchPaymentMethodsForConfig(posConfigId);
    }
  }

  // Register background sync with Workmanager
  void registerBackgroundSync() {
    Workmanager().registerPeriodicTask(
      backgroundTaskName,
      backgroundTaskName,
      frequency: const Duration(hours: 1),
      initialDelay: const Duration(seconds: 10),
      constraints: Constraints(
        networkType: NetworkType.connected,
      ),
      inputData: {},
    );

    Workmanager().executeTask((task, inputData) async {
      if (task == backgroundTaskName) {
        await _syncPaymentMethods();
      }
      return Future.value(true);
    });
  }

  // Background sync function
  Future<void> _syncPaymentMethods() async {
    try {
      await PaymentMethodSQLiteHelper.instance.init();
      final url = "$baseurl/api/pos.payment.method?query={id,name,journal_id,company_id,config_ids}";
      final response = await http.get(Uri.parse(url));

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data['result'] is List) {
          await PaymentMethodSQLiteHelper.instance.upsertPaymentMethods(
            List<Map<String, dynamic>>.from(data['result']),
          );
          print("Payment methods synced successfully");
        }
      }
    } catch (e) {
      print("Background sync failed: $e");
    }
  }
}
