// lib/components/app_drawer.dart
import 'dart:convert';
import 'dart:io';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:hive/hive.dart';
import 'package:http/http.dart' as http;
import 'package:rcspos/localdb/CategorySQLiteHelper.dart';
import 'package:rcspos/screens/customerpage.dart';
import 'package:rcspos/screens/home.dart';
import 'package:rcspos/screens/loginpage.dart';
import 'package:rcspos/screens/orderslistpage.dart';
import 'package:rcspos/screens/productstablepage.dart';
import 'package:rcspos/utils/urls.dart';


class AppDrawer extends StatefulWidget {
  final Map<String, dynamic> posConfig;
  final String? searchQuery;
  final Function(Map<String, dynamic>)? onAddToCart;
  final Set<int>? addedProductIds; 
    final bool sessionState; 
  final int posId;

  const AppDrawer({
    super.key,
    required this.posConfig,
    this.searchQuery,
    this.onAddToCart,
    this.addedProductIds,
     required this.posId, // Required POS ID for the specific POS config
     required this.sessionState,
    });
   
  @override
  State<AppDrawer> createState() => _AppDrawerState();
}

class _AppDrawerState extends State<AppDrawer> {
  List<Map<String, dynamic>> categories = [];
  bool _loading = true;


 Timer? _syncTimer;

  @override
  void initState() {
    super.initState();
    _loadLocalCategories();
    _startPeriodicSync();
  }

@override
void dispose() {
  _syncTimer?.cancel();
  super.dispose();
}



void printLastSyncTime() async {
 final categoryHelper = CategorySQLiteHelper();
await categoryHelper.init();



}

// Load categories from local DB
  Future<void> _loadLocalCategories() async {
    final catHelper = CategorySQLiteHelper();
    await catHelper.init();
    final localCats = await catHelper.fetchCategories();
    print("Loaded from local DB: $localCats");  // 👈 check this
    setState(() {
      categories = localCats;
      _loading = false;
    });
    // Removed catHelper.close() to keep DB connection open
    // catHelper.close();
  }

// Periodic sync timer
void _startPeriodicSync() {
  // _syncTimer = Timer.periodic(Duration(minutes: 1), (timer) {
  //   _fetchAndUpdateCategories();
  // });
  // Also trigger immediately:
  _fetchAndUpdateCategories();
}

// Fetch from server and update local DB
Future<void> _fetchAndUpdateCategories() async {
  final box = await Hive.openBox('login');
  final session = box.get('session_id') ?? '';
  if (session.isEmpty) return;

  final catHelper = CategorySQLiteHelper();
  await catHelper.init();
  final url = '${baseurl}api/pos.category';
  try {
    final response = await http.get(Uri.parse(url), headers: {
      HttpHeaders.cookieHeader: session.startsWith('session_id=')
          ? session
          : 'session_id=$session',
      HttpHeaders.contentTypeHeader: 'application/json',
    });

      if (response.statusCode == 200) {
        final jsonResp = jsonDecode(response.body);
        print("Server response for categories: $jsonResp");
        if (jsonResp['result'] is List) {
          final serverCategories = List<Map<String, dynamic>>.from(jsonResp['result']);

          if (serverCategories.isNotEmpty) {
            final serverIds = serverCategories.map((c) => c['id'] as int).toList();
            print("Server category IDs: $serverIds");
            await catHelper.deleteCategoriesNotIn(serverIds);
            await catHelper.insertOrUpdateCategories(serverCategories);

            final updatedCategories = await catHelper.fetchCategories();
            print("Categories after update: $updatedCategories");
            if (mounted) {
              if (updatedCategories.isNotEmpty) {
                setState(() {
                  categories = updatedCategories;
                  _loading = false;
                });
              } else {
                print("⚠️ Updated categories empty, retaining previous categories.");
              }
            }
          } else {
            print("⚠️ Server returned empty categories, keeping local data.");
            // Do not delete categories if server returns empty
            final localCategories = await catHelper.fetchCategories();
            print("Local categories retained: $localCategories");
            if (mounted) {
              if (localCategories.isNotEmpty) {
                setState(() {
                  categories = localCategories;
                  _loading = false;
                });
              } else {
                print("⚠️ Local categories empty, no categories to display.");
              }
            }
          }
        } else {
          print("⚠️ Server response 'result' is not a list, loading local categories.");
          final localCategories = await catHelper.fetchCategories();
          print("Local categories loaded: $localCategories");
          if (mounted) {
            setState(() {
              categories = localCategories;
              _loading = false;
            });
          }
        }
      }
  } catch (e) {
    print("❌ Failed to fetch categories: $e");
    // Local categories stay as fallback
  } finally {
    catHelper.close();
  }
}




  @override
  Widget build(BuildContext context) {
    return Drawer(
      child: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: EdgeInsets.zero,
              children: [
                const DrawerHeader(
 decoration: const BoxDecoration(
    gradient: LinearGradient(
      colors: [Color.fromARGB(255, 11, 87, 163),Color(0xFF43CEA2), ],
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
    ),
  ),
                  child: Align(
                    alignment: Alignment.bottomLeft,
                   
                    child: Text(
                      'Categories',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 20,
                      ),
                    ),
                  ),
                ),

                // All Products option
                ListTile(
                  leading: const Icon(Icons.inventory),
                  title: const Text('All Products'),
                  onTap: () {
                    Navigator.pushReplacement(
                      context,
                      MaterialPageRoute(
                        builder: (_) => HomePage(
                          posId: widget.posId,
                          sessionState: widget.sessionState,
                          categoryId: null,
                          categoryName: null,
                          posConfig: widget.posConfig,
                        ),
                      ),
                    );
                  },
                ),

//  ...categories.map((cat) {
//                 print("Rendering category: $cat");  // 👈 log each
//                 return ListTile(
//                   leading: const Icon(Icons.category),
//                   title: Text(cat['display_name'] ?? 'Unnamed'),
//                      onTap: () {
//   print('Category tapped: id=${cat['id']}, name=${cat['name']}');
//   Navigator.pushReplacement(
//     context,
//     MaterialPageRoute(
//       builder: (_) => HomePage(
//         posId: widget.posId, 
//         sessionState: widget.sessionState,
//         categoryId: cat['id'],
//         categoryName: cat['name'], // Make sure HomePage accepts this
//         posConfig: widget.posConfig,
//       ),
//     ),
//   );
// },

//                 );
//               }).toList(),
  
ListTile(
                leading: const Icon(Icons.inventory_2), // Changed from Icons.grid_view
                title: const Text('Inventory'),
                onTap: () {
                  Navigator.pushReplacement(
                    context,
                    MaterialPageRoute(
                      builder: (_) => Productstablepage(
                       
                        searchQuery: widget.searchQuery ?? '',
                      ),
                    ),
                  );
                },
              ),
ListTile(
                leading: const Icon(Icons.people), // Changed from Icons.grid_view
                title: const Text('Customers'),
                onTap: () {
  Navigator.push( // Keeping this as Navigator.push for standard back button behavior
    context,
    MaterialPageRoute(builder: (context) => CustomerPage(
       posId: widget.posId,
        sessionState: widget.sessionState,
    )),
  );
},
              ), 
           ListTile(
                leading: const Icon(Icons.receipt_long), // Changed from Icons.people
                title: const Text('Sales'),
                onTap: () {
                  Navigator.push( // Keeping this as Navigator.push for standard back button behavior
                    context,
                    MaterialPageRoute(
                      builder: (_) => const OrderListPage(),
                    ),
                  );
                },
              ),// ✅ Logout Option
    ListTile(
      leading: const Icon(Icons.exit_to_app, color: Colors.redAccent),
      title: const Text('Logout', style: TextStyle(color: Colors.redAccent)),
      onTap: () {
        Navigator.pushAndRemoveUntil(
          context,
          MaterialPageRoute(builder: (context) => const Login()),
          (route) => false,
        );
      },
    ),

              ],
            ),
    );
  }
}
