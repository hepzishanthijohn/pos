// file: services/CategoryService.dart
import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:hive_flutter/hive_flutter.dart';
import 'package:rcspos/localdb/CategorySQLiteHelper.dart';
import 'package:rcspos/utils/urls.dart';

class CategoryService {
  /// 🔄 Sync categories from server to local SQLite
  static Future<void> syncCategories() async {
    final box = await Hive.openBox('login');
    final session = box.get('session_id') ?? '';
    if (session.isEmpty) {
      print("⚠️ No session found. Skipping category sync.");
      return;
    }

    final catHelper = CategorySQLiteHelper();
    await catHelper.init();

    final url = '${baseurl}api/pos.category';
    print("🌐 Fetching categories from $url");

    try {
      final response = await http.get(
        Uri.parse(url),
        headers: {
          HttpHeaders.cookieHeader:
              session.startsWith('session_id=') ? session : 'session_id=$session',
          HttpHeaders.contentTypeHeader: 'application/json',
        },
      );

      if (response.statusCode == 200) {
        final jsonResp = jsonDecode(response.body);
        if (jsonResp['result'] is List) {
          final serverCategories =
              List<Map<String, dynamic>>.from(jsonResp['result']);

          if (serverCategories.isNotEmpty) {
            final serverIds =
                serverCategories.map((c) => c['id'] as int).toList();

            // 🗑️ Remove deleted categories
            await catHelper.deleteCategoriesNotIn(serverIds);

            // 📝 Insert or update categories
            await catHelper.insertOrUpdateCategories(serverCategories);

            print("✅ Synced ${serverCategories.length} categories.");
          } else {
            print("⚠️ No categories found from server.");
          }
        } else {
          print("⚠️ Unexpected response: ${jsonResp.toString()}");
        }
      } else {
        print("❌ Failed to fetch categories. Status: ${response.statusCode}");
      }
    } catch (e) {
      print("❌ Category sync failed: $e");
    } finally {
      catHelper.close();
    }
  }

  /// 📦 Get categories from local DB (offline-safe)
  static Future<List<Map<String, dynamic>>> getLocalCategories() async {
    final catHelper = CategorySQLiteHelper();
    await catHelper.init();
    final categories = await catHelper.fetchCategories();
    catHelper.close();
    return categories;
  }

  /// 🔍 Search categories locally by name/display_name
  static Future<List<Map<String, dynamic>>> searchCategories(String query) async {
    final all = await getLocalCategories();
    if (query.isEmpty) return all;

    return all
        .where((cat) =>
            (cat['name'] ?? '').toString().toLowerCase().contains(query.toLowerCase()) ||
            (cat['display_name'] ?? '').toString().toLowerCase().contains(query.toLowerCase()))
        .toList();
  }
}
