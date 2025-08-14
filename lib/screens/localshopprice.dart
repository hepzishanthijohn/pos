import 'dart:convert';
import 'dart:io';
import 'dart:async';
import 'package:hive/hive.dart';
import 'package:http/http.dart' as http;
import 'package:flutter/material.dart';
import 'package:rcspos/localdb/localshopsqlitehelper.dart';
import 'package:rcspos/localdb/product_sqlite_helper.dart';
import 'package:rcspos/utils/urls.dart';

class LocalShopPricePage extends StatefulWidget {
  final int posId;
  final String? searchQuery;
  final bool? showOnlyInStock;

  const LocalShopPricePage({
    super.key,
 

    required this.posId,
    this.searchQuery,
    this.showOnlyInStock,
  });

  @override
  State<LocalShopPricePage> createState() => _LocalShopPricePageState();
}

class _LocalShopPricePageState extends State<LocalShopPricePage> {
  List<Map<String, dynamic>> _allProducts = [];
  List<Map<String, dynamic>> _filteredAndSortedProducts = [];
  List<Map<String, dynamic>> _paginatedProducts = [];

  bool _loading = true;
  int? _sortColumnIndex;
  bool _sortAscending = true;

  final TextEditingController _searchController = TextEditingController();
  String _currentSearchQuery = '';
  String _filterLabel = 'All Products';
  bool? _currentShowOnlyInStock;
  Timer? _debounce;

  int _currentPage = 0;
  int _rowsPerPage = 10;
  int _totalFilteredProductsCount = 0;

  final LocalShopPriceSQLiteHelper _localDbHelper = LocalShopPriceSQLiteHelper();

  @override
  void initState() {
    super.initState();
    _currentSearchQuery = (widget.searchQuery ?? '').toLowerCase();
    _searchController.text = widget.searchQuery ?? '';
    _currentShowOnlyInStock = widget.showOnlyInStock;
    _updateFilterLabel(_currentShowOnlyInStock);
    _initializeData();
    print('shop id: ${widget.posId}');
  }


  @override
  void dispose() {
    _searchController.dispose();
    _debounce?.cancel();
    super.dispose();
  }

  void _updateFilterLabel(bool? showOnlyInStock) {
    if (showOnlyInStock == true) {
      _filterLabel = 'In Stock Only';
    } else if (showOnlyInStock == false) {
      _filterLabel = 'Out of Stock Only';
    } else {
      _filterLabel = 'All Products';
    }
  }

Future<void> _initializeData() async {
  setState(() => _loading = true);
final dbHelper = LocalShopPriceSQLiteHelper();
final unsyncedPrices = await dbHelper.fetchPendingSyncPrices();

print("UNSYNCED LOCAL SHOP PRICES : $unsyncedPrices");

  // Fetch all product records saved in the local_prices SQLite table
  final localData = await _localDbHelper.fetchAllLocalPrices();

  // ✅ CHECK if local data is empty. If so, fetch from server to initialize.
  if (localData.isEmpty) {
    debugPrint("Local price data is empty. Fetching from server to initialize.");
    await _fetchAndLoadData();
  } else {
    debugPrint("Local price data found. Using local records.");
    // Map SQLite columns to UI model keys expected by your DataTable
    _allProducts = localData.map((row) {
  return {
    'id': row['product_id'],
    'display_name': row['product_name'] ?? '',
    'default_code': row['product_code'] ?? '',
    'list_price': row['original_price'] ?? 0.0,
    'local_shop_price': row['local_shop_price'] ?? 0.0,
    'updated': row['updated'] ?? 0,

    'synced': row['synced'] ?? false, // <-- default false if not present in DB
  };
}).toList();

  }

  _applyAllFiltersSortAndPaginate();
  setState(() => _loading = false);
}
Future<void> _fetchAndLoadData() async {
  setState(() => _loading = true);
  
  final serverProducts = await _fetchProductsFromServer();
  final localPrices = await _localDbHelper.fetchAllLocalPrices();

  final localPricesMap = {
    for (var price in localPrices) price['product_id']: price,
  };

  final localPriceDb = _localDbHelper;

  // Insert/update each server product in local DB with initial local_shop_price
  for (final product in serverProducts) {
    final productId = product['id'];
    final localPriceExists = localPricesMap.containsKey(productId);

    await localPriceDb.setLocalShopPrice(
      productId: productId,
      productName: product['display_name'] ?? '',
      productCode: product['default_code'] is String ? product['default_code'] : '',
      originalPrice: _toDouble(product['list_price']),
      newLocalShopPrice: localPriceExists
          ? localPricesMap[productId]!['local_shop_price']
          // ✅ CORRECTED: Use original_price as the default local_shop_price
          : _toDouble(product['list_price']),
    );
  }






  // Combine data for UI display with local_shop_price set
  _allProducts = serverProducts.map((product) {
    final productId = product['id'];
    final localPriceData = localPricesMap[productId];

    final displayLocalPrice = localPriceData != null
        ? localPriceData['local_shop_price']
        : _toDouble(product['list_price']); // ✅ Also set this fallback for display

final updatedValue = localPriceData != null ? localPriceData['updated'] ?? 0 : 0;


    return {
      ...product,
      'local_shop_price': displayLocalPrice,
      'updated': updatedValue,
    };
  }).toList();

  // _applyAllFiltersSortAndPaginate();
  setState(() => _loading = false);
}

Future<void> _syncPendingPrices() async {
  final dbHelper = LocalShopPriceSQLiteHelper();
  final pendingPrices = await dbHelper.fetchPendingSyncPrices();

  if (pendingPrices.isEmpty) {
    debugPrint("✅ No pending prices to sync.");
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text("All prices are already synced.")),
    );
    return;
  }

  // Build body for API request
  final payload = {
    "jsonrpc": "2.0",
    "params": {
      "prices": pendingPrices.map((row) {
        return {
          "product_id": row['product_id'].toString(),
          "changed_price": row['local_shop_price'].toString()
        };
      }).toList(),
    }
  };

  final url = Uri.parse("${baseurl}api/update_prices/${widget.posId}");

  // Get session from Hive
  final box = await Hive.openBox('login');
  final rawSession = box.get('session_id');
  if (rawSession == null || (rawSession as String).trim().isEmpty) {
    debugPrint("❌ No valid session ID — cannot sync.");
    return;
  }
  final sessionId = rawSession.startsWith('session_id=')
      ? rawSession
      : 'session_id=${rawSession.toString()}';

  try {
    final response = await http.post(
      url,
      headers: {
        HttpHeaders.cookieHeader: sessionId,
        HttpHeaders.contentTypeHeader: 'application/json',
      },
      body: jsonEncode(payload),
    );

    if (response.statusCode == 200) {
      debugPrint("✅unsynced local shop Prices synced successfully.");
      final db = await dbHelper.getDatabase();

      for (final row in pendingPrices) {
        db.execute(
          'UPDATE local_prices SET pending_sync = 0, updated = 0 WHERE product_id = ?',
          [row['product_id']],
        );
      }

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Prices synced successfully")),
      );
    } else {
      debugPrint(
          "❌ Sync failed. Status: ${response.statusCode} | Body: ${response.body}");
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text("Failed to sync: ${response.statusCode}")),
      );
    }
  } catch (e) {
    debugPrint("❌ Error syncing prices: $e");
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text("Error syncing prices: $e")),
    );
  }
}



Future<void> _updatePricesOnServer(
    List<Map<String, dynamic>> updatedPrices) async {
  if (updatedPrices.isEmpty) return;

  final url = Uri.parse('$baseurl/api/update_prices/${widget.posId}');
  final box = await Hive.openBox('login');
  final rawSession = box.get('session_id');

  if (rawSession == null || (rawSession as String).trim().isEmpty) {
    debugPrint("No session ID available to update prices.");
    return;
  }

  final sessionId = rawSession.startsWith('session_id=')
      ? rawSession
      : 'session_id=${rawSession.toString()}';

  final Map<String, dynamic> payload = {
    "jsonrpc": "2.0",
    "params": {
      "prices": updatedPrices.map((e) {
        return {
          "product_id": e['product_id'],
          "changed_price": e['changed_price'],
        };
      }).toList(),
    }
  };

  // Get our SQLite helper & database
  
final dbHelper = LocalShopPriceSQLiteHelper();
final db = await dbHelper.getDatabase(); // ✅ safe public getter // sqlite3.Database instance

  try {
    final response = await http.post(
      url,
      headers: {
        HttpHeaders.cookieHeader: sessionId,
        HttpHeaders.contentTypeHeader: 'application/json',
      },
      body: jsonEncode(payload),
    );

    if (response.statusCode == 200) {
      debugPrint('✅ Prices updated on server successfully.');

      for (var price in updatedPrices) {
        db.execute(
          'UPDATE local_prices SET pending_sync = ?, updated = ? WHERE product_id = ?',
          [0, 0, price['product_id']],
        );
      }
    } else {
      debugPrint('❌ Failed to update prices. Status: ${response.statusCode}');

      for (var price in updatedPrices) {
        db.execute(
          'UPDATE local_prices SET pending_sync = ?, updated = ? WHERE product_id = ?',
          [1, 1, price['product_id']],
        );
      }
    }
  } catch (e) {
    debugPrint('❌ Error updating prices on server: $e');

    for (var price in updatedPrices) {
      db.execute(
        'UPDATE local_prices SET pending_sync = ?, updated = ? WHERE product_id = ?',
        [1, 0, price['product_id']],
      );
    }
  }
}

Future<List<Map<String, dynamic>>> _fetchProductsFromServer() async {
  final url = Uri.parse('$baseurl/api/product.template?query={id,display_name,default_code,list_price}');
  final box = await Hive.openBox('login');
  final rawSession = box.get('session_id');

  if (rawSession == null || (rawSession as String).trim().isEmpty) {
    debugPrint("No session ID available for fetching products.");
    return [];
  }

  final sessionId = (rawSession as String).startsWith('session_id=')
      ? rawSession
      : 'session_id=${rawSession.toString()}';

  try {
    final response = await http.get(
      url,
      headers: {
        HttpHeaders.cookieHeader: sessionId,
        HttpHeaders.contentTypeHeader: 'application/json',
      },
    );

    if (response.statusCode == 200) {
      final Map<String, dynamic> responseJson = jsonDecode(response.body);

      /// --- **IMPORTANT: use 'result', not 'results'** ---
      final List<dynamic>? rawProducts = responseJson['result'];
      if (rawProducts == null) {
        debugPrint('Server response has no "result" key or it is null.');
        return [];
      }

      // Clean/normalize data (handle default_code == false)
      return rawProducts.map<Map<String, dynamic>>((product) {
        final defaultCode = (product['default_code'] is String)
            ? product['default_code']
            : '';
        return {
          ...product,
          'default_code': defaultCode,
        };
      }).toList();
    } else {
      debugPrint('Failed to load products from server: Status ${response.statusCode}');
      _showError('Failed to load products from server: ${response.statusCode}');
      return [];
    }
  } catch (e) {
    debugPrint('Error fetching products from server: $e');
    _showError('Error fetching products: $e');
    return [];
  }
}
  


  double _toDouble(dynamic value) {
    if (value == null) return 0.0;
    if (value is int) return value.toDouble();
    if (value is double) return value;
    return double.tryParse(value.toString()) ?? 0.0;
  if (value is double) return value;
  return double.tryParse(value.toString()) ?? 0.0;
}


  // Central method to apply all filters, then sort, then paginate
  void _applyAllFiltersSortAndPaginate() {
    List<Map<String, dynamic>> tempFiltered = List.from(_allProducts);

    // 1. Apply Search Filter
    if (_currentSearchQuery.isNotEmpty) {
      tempFiltered = tempFiltered.where((product) {
        final name = product['display_name']?.toString().toLowerCase() ?? '';
        final code = product['default_code'] is String && product['default_code'] != 'false'
            ? product['default_code'].toString().toLowerCase()
            : '';
        final query = _currentSearchQuery;
        return name.contains(query) || code.contains(query);
      }).toList();
    }

    // 2. Apply Category Filter (CORRECTED)


    // 3. Apply Stock Filter
    if (_currentShowOnlyInStock != null) {
      tempFiltered = tempFiltered.where((p) {
        final qty = p['qty_available'];
        if (qty is num) {
          return _currentShowOnlyInStock! ? qty > 0 : qty <= 0;
        }
        return false; // Exclude if qty_available is not a number
      }).toList();
    }

    // 4. Sort the filtered products
    _sortData(tempFiltered);

    setState(() {
      _filteredAndSortedProducts = tempFiltered;
      _totalFilteredProductsCount = _filteredAndSortedProducts.length;

      // 5. Paginate
      final int totalPagesAfterFilter = (_totalFilteredProductsCount / _rowsPerPage).ceil();

      // Adjust _currentPage if it's out of bounds after filtering
      if (_currentPage >= totalPagesAfterFilter && totalPagesAfterFilter > 0) {
        _currentPage = totalPagesAfterFilter - 1;
      } else if (totalPagesAfterFilter == 0) {
        _currentPage = 0; // No pages if no products after filtering
      }

      final int startIndex = _currentPage * _rowsPerPage;
      final int endIndex = (startIndex + _rowsPerPage).clamp(0, _totalFilteredProductsCount);

      _paginatedProducts = _filteredAndSortedProducts.sublist(startIndex, endIndex);
    });
  }

  void _sortData(List<Map<String, dynamic>> list) {
    if (_sortColumnIndex == null) {
      return; // No column selected for sorting
    }

    list.sort((a, b) {
      dynamic aValue;
      dynamic bValue;

      // Determine values for comparison based on _sortColumnIndex
      // Ensure these column indices match your DataTable columns and their intended sort fields
      switch (_sortColumnIndex) {
        case 1: // Product Name
          aValue = (a['display_name'] as String? ?? '').toLowerCase();
          bValue = (b['display_name'] as String? ?? '').toLowerCase();
          break;
        case 2: // Product Code
          aValue = (a['default_code'] is String && a['default_code'] != 'false' ? a['default_code'] as String : '').toLowerCase();
          bValue = (b['default_code'] is String && b['default_code'] != 'false' ? b['default_code'] as String : '').toLowerCase();
          break;
        case 3: // Category (CORRECTED ACCESS)
          aValue = (a['categ_id'] is Map && a['categ_id']['name'] != null)
              ? a['categ_id']['name'].toString().toLowerCase()
              : '';
          bValue = (b['categ_id'] is Map && b['categ_id']['name'] != null)
              ? b['categ_id']['name'].toString().toLowerCase()
              : '';
          break;
        case 4: // Price
          aValue = a['list_price']?.toDouble() ?? 0.0;
          bValue = b['list_price']?.toDouble() ?? 0.0;
          break;
        case 5: // GST (Tax) - sorting by concatenated tax names
          aValue = (a['taxes_id'] is List)
              ? (a['taxes_id'] as List).map((tax) => tax is Map && tax['name'] != null ? tax['name'] as String : '').join(', ')
              : '';
          bValue = (b['taxes_id'] is List)
              ? (b['taxes_id'] as List).map((tax) => tax is Map && tax['name'] != null ? tax['name'] as String : '').join(', ')
              : '';
          break;
        case 6: // Stock
          aValue = a['qty_available']?.toInt() ?? 0;
          bValue = b['qty_available']?.toInt() ?? 0;
          break;
        default:
          return 0; // For S.No or any non-sortable/unspecified columns, do nothing
      }

      int comparisonResult;
      if (aValue is String && bValue is String) {
        comparisonResult = aValue.compareTo(bValue);
      } else if (aValue is num && bValue is num) {
        comparisonResult = aValue.compareTo(bValue);
      } else {
        comparisonResult = 0; // Fallback for incomparable types, or handle as an error
      }

      // Apply sorting direction
      return _sortAscending ? comparisonResult : -comparisonResult;
    });
  }

  // void _showError(String message) {
  //   if (mounted) {
  //     setState(() => _loading = false);
  //     ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  //   }
  // }

void _showError(String message) {
  if (!mounted) return; // ❗ Ensure widget is still in the tree

  setState(() => _loading = false);

  // ✅ Still check before using context
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(message)),
  );
}




  // This `onSort` method now sorts `_filteredAndSortedProducts`
  void onSort(int columnIndex, bool ascending) {
    if (columnIndex == 0) return; // S.No is not directly sortable by content

    setState(() {
      _sortColumnIndex = columnIndex;
      _sortAscending = ascending;
      _applyAllFiltersSortAndPaginate(); // Re-apply sort and paginate
    });
  }

  int get _totalPages {
    if (_totalFilteredProductsCount == 0) return 1;
    return (_totalFilteredProductsCount / _rowsPerPage).ceil();
  }

  // Define a TextStyle for header to avoid repetition
  static const TextStyle _headerStyle = TextStyle(
    color: Colors.white,
    fontWeight: FontWeight.bold,
    fontFamily: 'Arial',
    fontSize: 14,
  );

  @override
  Widget build(BuildContext context) {
    final bool isCompact = MediaQuery.of(context).size.shortestSide < 600;

    return Scaffold(
      backgroundColor: Colors.grey[50],
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        toolbarHeight: isCompact ? 100 : 120,
        titleSpacing: 0,
        flexibleSpace: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              colors: [Color.fromARGB(255, 44, 145, 113), Color(0xFF185A9D)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
          ),
        ),
        title: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 8.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                 Text(
                    'Local Shop Prices',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: isCompact ? 18 : 22,
                      fontFamily: 'Arial',
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  PopupMenuButton<bool?>(
                    onSelected: (value) {
                      setState(() {
                        _currentShowOnlyInStock = value;
                        _updateFilterLabel(value); // Update the label here
                        _currentPage = 0; // Reset page on filter change
                      });
                      _applyAllFiltersSortAndPaginate(); // Re-apply all filters
                    },
                    itemBuilder: (context) => const [
                      PopupMenuItem<bool?>(value: null, child: Text('All Products')),
                      PopupMenuItem<bool?>(value: true, child: Text('In Stock Only')),
                      PopupMenuItem<bool?>(value: false, child: Text('Out of Stock Only')),
                    ],
                    child: Container(
                      padding: EdgeInsets.symmetric(horizontal: isCompact ? 10 : 12, vertical: isCompact ? 5 : 6),
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.25),
                        borderRadius: BorderRadius.circular(25),
                        border: Border.all(color: Colors.white.withOpacity(0.6)),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.filter_list, color: Colors.white, size: isCompact ? 18 : 20),
                          SizedBox(width: isCompact ? 6 : 8),
                          Text(
                            _filterLabel, // Display the state-managed label
                            style: TextStyle(
                                color: Colors.white,
                                fontSize: isCompact ? 13 : 15,
                                fontFamily: 'Arial',
                                fontWeight: FontWeight.w500),
                          ),
                          Icon(Icons.arrow_drop_down, color: Colors.white, size: isCompact ? 18 : 20),
                        ],
                      ),
                    ),
                  ),
              IconButton(
  icon: const Icon(Icons.sync, color: Colors.white),
  tooltip: "Sync Prices",
  onPressed: () async {
    await _syncPendingPrices();
  },
),
                ],
              ),
              SizedBox(height: isCompact ? 10 : 12),
              Container(
                height: isCompact ? 40 : 44,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(28),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.15),
                      spreadRadius: 0,
                      blurRadius: 8,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
                child: TextField(
                  controller: _searchController,
                  onChanged: (value) {
                    _currentPage = 0; // Reset page on search change
                    if (_debounce?.isActive ?? false) _debounce!.cancel();
                    _debounce = Timer(const Duration(milliseconds: 500), () {
                      final newQuery = value.toLowerCase();
                      if (_currentSearchQuery != newQuery) {
                        setState(() {
                          _currentSearchQuery = newQuery;
                        });
                        _applyAllFiltersSortAndPaginate(); // Apply filters on debounced search
                      }
                    });
                  },
                  decoration: InputDecoration(
                    hintText: 'Search products by name or code...',
                    hintStyle:
                        TextStyle(color: Colors.grey, fontFamily: 'Arial', fontSize: isCompact ? 14 : 15),
                    border: InputBorder.none,
                    prefixIcon: Icon(Icons.search, color: Colors.grey, size: isCompact ? 20 : 22),
                    suffixIcon: _searchController.text.isNotEmpty
                        ? IconButton(
                            icon: Icon(Icons.clear, color: Colors.grey, size: isCompact ? 20 : 22),
                            onPressed: () {
                              _searchController.clear();
                              setState(() {
                                _currentSearchQuery = '';
                                _currentPage = 0;
                              });
                              _applyAllFiltersSortAndPaginate(); // Apply filters when clearing search
                            },
                          )
                        : null,
                    contentPadding: EdgeInsets.symmetric(horizontal: 15, vertical: isCompact ? 10 : 12),
                  ),
                  style: TextStyle(fontSize: isCompact ? 15 : 16, fontFamily: 'Arial', color: Colors.black87),
                  textInputAction: TextInputAction.search,
                  onSubmitted: (value) {
                    _debounce?.cancel(); // Cancel any pending debounce
                    final newQuery = value.toLowerCase();
                    if (_currentSearchQuery != newQuery) {
                      setState(() {
                        _currentSearchQuery = newQuery;
                        _currentPage = 0;
                      });
                      _applyAllFiltersSortAndPaginate(); // Apply filters on submit
                    }
                  },
                ),
              ),
            ],
          ),
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: _loading // Assuming _loading is a state variable
                ? const Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        CircularProgressIndicator(color: Color.fromARGB(255, 1, 139, 82)),
                        SizedBox(height: 16),
                        Text('Loading products...',
                            style: TextStyle(fontSize: 16, fontFamily: "Arial", color: Color.fromARGB(255, 43, 42, 42))),
                      ],
                    ),
                  )
                : _totalFilteredProductsCount == 0 && _currentSearchQuery.isEmpty && _currentShowOnlyInStock == null
                    ? Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.widgets_outlined, size: 80, color: Colors.grey[300]),
                            const SizedBox(height: 16),
                            Text(
                              'No products available. Please check back later.',
                              textAlign: TextAlign.center,
                              style: TextStyle(fontSize: 18, color: Colors.grey[600]),
                            ),
                          ],
                        ),
                      )
                    : _totalFilteredProductsCount == 0
                        ? Center(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(Icons.search_off, size: 80, color: Colors.grey[300]),
                                const SizedBox(height: 16),
                                Text(
                                  _currentSearchQuery.isNotEmpty
                                      ? 'No products found for "${_searchController.text}"'
                                      : 'No products match your current filters.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(fontSize: 18, color: Colors.grey[600]),
                                ),
                              ],
                            ),
                          )
                        : SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: ConstrainedBox(
                              constraints: BoxConstraints(minWidth: MediaQuery.of(context).size.width),
                              child: SizedBox(
                                height: MediaQuery.of(context).size.height -
                                    AppBar().preferredSize.height -
                                    MediaQuery.of(context).padding.top -
                                    (isCompact ? 100 : 120), // Adjusted height calculation
                                child: SingleChildScrollView(
                                  scrollDirection: Axis.vertical,
                                  child: DataTable(
                                    headingRowColor: MaterialStateColor.resolveWith(
                                      (states) => const Color.fromARGB(255, 8, 72, 150),
                                    ),
                                    columnSpacing: 30,
                                    sortColumnIndex: _sortColumnIndex,
                                    sortAscending: _sortAscending,
                                    columns: [
                                      DataColumn(label: Text('S.No', style: _headerStyle)),
                                      DataColumn(label: Text('Product Name', style: _headerStyle), onSort: onSort),
                                      DataColumn(label: Text('Product Code', style: _headerStyle), onSort: onSort),
                                      DataColumn(label: Text('Original Price', style: _headerStyle), numeric: true, onSort: onSort),
                                      DataColumn(label: Text('LocalShop Price', style: _headerStyle),numeric: true, onSort: onSort),
                                      DataColumn(label: Text('Actions', style: _headerStyle)),
                                     
                                    ],
                                    rows: 
  _paginatedProducts.asMap().entries.map((entry) {
  final index = entry.key;
  final product = entry.value;

  final serialNumber = _currentPage * _rowsPerPage + index + 1;
  final originalPrice = (product['list_price'] ?? 0.0).toDouble();
  final localShopPrice = (product['local_shop_price'] ?? originalPrice).toDouble(); // Use local_shop_price here

  final code = product['default_code'] is String && product['default_code'] != 'false'
      ? product['default_code'] as String
      : '-';

  return DataRow(
    cells: [
      DataCell(Text(serialNumber.toString())),
      DataCell(Text(product['display_name'] ?? 'Unnamed')),
      DataCell(Text(code)),
      DataCell(Text('₹${originalPrice.toStringAsFixed(2)}')),
      DataCell(Text('₹${localShopPrice.toStringAsFixed(2)}')), // Corrected to use localShopPrice
// ... inside your DataCell(IconButton)
DataCell(
  Row(children: [
          Tooltip(
        message: product['updated'] == 0
            ? "Price is synced with server"
            : "Price change pending sync",
        child: Icon(
          Icons.sync,
          color: product['updated'] == 0 ? Colors.green : Colors.orange,
          size: 20,
        ),
      ),
      const SizedBox(width: 8),
 IconButton(
    icon: const Icon(Icons.edit, color: Colors.blue),
    tooltip: "Edit Local Shop Price",
    onPressed: () async {
      final controller = TextEditingController(
        text: localShopPrice.toString(), // Use localShopPrice for consistency
      );

      final newLocalPrice = await showDialog<double>(
        context: context,
        builder: (context) {
          return AlertDialog(
            title: Text('Edit Local Shop Price - ${product['display_name']}'),
            content: TextField(
              controller: controller,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: "Enter new Local Shop Price"),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context), // Cancel edit dialog
                child: const Text("Cancel"),
              ),
              ElevatedButton(
                onPressed: () async {
                  final value = double.tryParse(controller.text);
                  if (value != null) {
                    // Show confirmation dialog
                    final confirm = await showDialog<bool>(
                      context: context,
                      builder: (context) => AlertDialog(
                        title: const Text('Confirm Update'),
                        content: Text('Are you sure you want to change the price to ₹${value.toStringAsFixed(2)}?'),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(context, false), // Cancel confirmation
                            child: const Text("Cancel"),
                          ),
                          ElevatedButton(
                            onPressed: () => Navigator.pop(context, true), // Confirm update
                            child: const Text("Confirm"),
                          ),
                        ],
                      ),
                    );

                    if (confirm == true) {
                      // If confirmed, save the value and close the edit dialog
                      Navigator.pop(context, value);
                    }
                  }
                },
                child: const Text("Save"),
              ),
            ],
          );
        },
      );

      // This part runs after both dialogs are closed
    if (newLocalPrice != null) {
  // 1️⃣ Save to local SQLite
  await _localDbHelper.setLocalShopPrice(
    productId: product['id'],
    productName: product['display_name'],
    productCode: product['default_code'],
    originalPrice: product['list_price'],
    newLocalShopPrice: newLocalPrice,
  );

  // 2️⃣ Send update to server as well (NEW)
  await _updatePricesOnServer([
    {
      "product_id": product['id'],
      "changed_price": newLocalPrice,
    }
  ]);

  // 3️⃣ Refresh UI
  await _initializeData();
}

    },
  ),

  ],)
 
),

    ],
  );
}).toList(),                                  ),
                                ),
                              ),
                            ),
                          ),
          ),
          if (!_loading && _totalFilteredProductsCount > 0)
            _buildFooter(
              _totalFilteredProductsCount,
              (_currentPage * _rowsPerPage), // startIndex of current page
              (_currentPage * _rowsPerPage + _paginatedProducts.length), // endIndex of current page
              _totalPages,
              isCompact,
            ),
        ],
      ),
    );
  }

  // --- Footer Widget Method ---
  Widget _buildFooter(
    int totalCount,
    int startIndex,
    int endIndex,
    int totalPages,
    bool isCompact,
  ) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 8.0),
      color: Colors.white,
      height: isCompact ? 60 : 70,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Text(
                'Rows per page:',
                style: TextStyle(fontSize: isCompact ? 13 : 14, color: Colors.black87, fontFamily: "Arial"),
              ),
              SizedBox(width: isCompact ? 8 : 10),
              DropdownButton<int>(
                value: _rowsPerPage,
                items: const [
                  DropdownMenuItem(value: 5, child: Text('5')),
                  DropdownMenuItem(value: 10, child: Text('10')),
                  DropdownMenuItem(value: 20, child: Text('20')),
                  DropdownMenuItem(value: 50, child: Text('50')),
                ],
                onChanged: (value) {
                  if (value != null) {
                    setState(() {
                      _rowsPerPage = value;
                      _currentPage = 0; // Reset to first page
                    });
                    _applyAllFiltersSortAndPaginate(); // Re-apply filters
                  }
                },
                style: TextStyle(fontSize: isCompact ? 13 : 14, color: Colors.black87),
                underline: Container(height: 1, color: Colors.grey),
              ),
            ],
          ),
          Row(
            children: [
              Text(
                '${startIndex + 1}-${endIndex} of $totalCount', // +1 for 1-based indexing
                style: TextStyle(fontSize: isCompact ? 13 : 14, color: Colors.black87),
              ),
              SizedBox(width: isCompact ? 12 : 16),
              IconButton(
                icon: Icon(Icons.chevron_left, size: isCompact ? 24 : 28),
                onPressed: _currentPage > 0
                    ? () {
                        setState(() {
                          _currentPage--;
                        });
                        _applyAllFiltersSortAndPaginate(); // Go to previous page
                      }
                    : null,
                color: _currentPage > 0 ? Colors.black87 : Colors.grey,
              ),
              Text(
                '${_currentPage + 1} / $totalPages',
                style: TextStyle(fontSize: isCompact ? 13 : 14, color: Colors.black87),
              ),
              IconButton(
                icon: Icon(Icons.chevron_right, size: isCompact ? 24 : 28),
                onPressed: _currentPage < totalPages - 1
                    ? () {
                        setState(() {
                          _currentPage++;
                        });
                        _applyAllFiltersSortAndPaginate(); // Go to next page
                      }
                    : null,
                color: _currentPage < totalPages - 1 ? Colors.black87 : Colors.grey,
              ),
            ],
          ),
        ],
      ),
    );
  }
}




