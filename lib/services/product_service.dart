import 'dart:convert';
import 'dart:io';
import 'package:hive/hive.dart';
import 'package:http/http.dart' as http;
import 'package:rcspos/localdb/product_sqlite_helper.dart';
import 'package:rcspos/services/posconfig_service.dart';
import 'package:rcspos/utils/urls.dart';

class ProductService {
  final ProductSQLiteHelper _productDb = ProductSQLiteHelper();
 
  final POSConfigService _posConfigService = POSConfigService();

  /// Fetch products from the local SQLite DB
  Future<List<Map<String, dynamic>>> fetchLocalProducts({int? categoryId}) async {
    try {
      if (categoryId != null) {
        return await _productDb.fetchProductsByCategory(categoryId);
      }
      return await _productDb.fetchProducts();
    } catch (e) {
      print('❌ Local fetch failed: $e');
      return [];
    }
  }

  /// Sync products from the server and update local DB
Future<void> syncProductsFromServer() async {
    final box = await Hive.openBox('login');
    final sessionId = box.get('session_id') ?? '';
    if (sessionId.isEmpty) return;

    // ✅ Fetch shopId from POSConfigService
    final shopId = await _posConfigService.getShopId();
    if (shopId == null) {
      print('❌ Shop ID not found. Cannot sync products.');
      return;
    }

    final url = '${baseurl}mobiles/shop_products/$shopId';

    try {
      final response = await http.get(
        Uri.parse(url),
        headers: {
          HttpHeaders.cookieHeader:
              sessionId.startsWith('session_id=') ? sessionId : 'session_id=$sessionId',
          HttpHeaders.contentTypeHeader: 'application/json',
        },
      );

      if (response.statusCode == 200) {
        final List data = jsonDecode(response.body)['result'];
          final decoded = jsonDecode(response.body);
         print('✅ Decoded Response: $decoded');
        await _productDb.fullSyncProductsFromServer(List<Map<String, dynamic>>.from(data));
        print('✅ Products synced from server: ${data.length}');
      } else {
        throw Exception("Server returned ${response.statusCode}");
      }
    } catch (e) {
      print('❌ Product sync failed: $e');
    }
  }

  /// Close DB connection
  void close() {
    _productDb.close();
  }
}
