import 'dart:convert';
import 'dart:io';
import 'dart:async';
import 'package:hive/hive.dart';
import 'package:http/http.dart' as http;
import 'package:flutter/material.dart';

import 'package:rcspos/localdb/product_sqlite_helper.dart';
import 'package:rcspos/services/posconfig_service.dart';

import 'package:rcspos/utils/urls.dart';

class LocalShopPricePage extends StatefulWidget {
  final int? posId;
  final String? searchQuery;
  final bool? showOnlyInStock;

  const LocalShopPricePage({
    super.key,
 

    this.posId,
    this.searchQuery,
    this.showOnlyInStock,
  });

  @override
  State<LocalShopPricePage> createState() => _LocalShopPricePageState();
}

class _LocalShopPricePageState extends State<LocalShopPricePage> {
    final ProductSQLiteHelper _productDb = ProductSQLiteHelper();
  List<Map<String, dynamic>> _allProducts = [];
  List<Map<String, dynamic>> _filteredAndSortedProducts = [];
  List<Map<String, dynamic>> _paginatedProducts = [];
   final POSConfigService _posConfigService = POSConfigService();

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

  @override
  void initState() {
    super.initState();
    _currentSearchQuery = (widget.searchQuery ?? '').toLowerCase();
    _searchController.text = widget.searchQuery ?? '';
    _currentShowOnlyInStock = widget.showOnlyInStock;
    _updateFilterLabel(_currentShowOnlyInStock);
    _initializeData();
      _productDb.init();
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

  // Fetch from server and set local_shop_price = list_price
  await _fetchAndLoadData();

  _applyAllFiltersSortAndPaginate();
  setState(() => _loading = false);
}
Future<void> _fetchAndLoadData() async {
  setState(() => _loading = true);

  final serverProducts = await _fetchProductsFromServer();

  // Set local_shop_price = list_price for all products
_allProducts = serverProducts.map((product) {
  final listPrice = _toDouble(product['list_price']);
  final shopPrice = _toDouble(product['shop_price']); // may be null or 0
  return {
    ...product,
    'display_name': product['name'] ?? product['display_name'] ?? '',
    'local_shop_price': shopPrice > 0 ? shopPrice : listPrice,
  };
}).toList();

  setState(() => _loading = false);
}



Future<List<Map<String, dynamic>>> _fetchProductsFromServer() async {
  try {
    final productDbHelper = ProductSQLiteHelper();
    final localProducts = await productDbHelper.fetchProducts(); // Fetch from local SQLite
    return localProducts;
  } catch (e) {
    debugPrint('Error fetching products from local DB: $e');
    _showError('Error loading products from local database.');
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

Future<bool> _updatePriceOnServer(int productId, double newPrice) async {
  try {
    final box = await Hive.openBox('login');
    final sessionId = box.get('session_id') ?? '';
    if (sessionId.isEmpty) {
      _showError('Session ID not found. Please login again.');
      return false;
    }

    final shopId = await _posConfigService.getShopId();
    if (shopId == null) {
      _showError('Shop ID not found.');
      return false;
    }

    final url = '$baseurl/api/update_prices/$shopId/'; // ✅ Make sure URL ends with /

    final payload = {
      "jsonrpc": "2.0",
      "params": {
        "prices": [
          {"product_id": productId, "changed_price": newPrice}
        ]
      }
    };

    final response = await http.post(
      Uri.parse(url),
      headers: {
        HttpHeaders.cookieHeader:
            sessionId.startsWith('session_id=') ? sessionId : 'session_id=$sessionId',
        HttpHeaders.contentTypeHeader: 'application/json',
      },
      body: jsonEncode(payload),
    );

    if (response.statusCode == 200) {
      final res = jsonDecode(response.body);
      // Optional: check server response for success
      return true;
    } else {
      print('Failed to update price: ${response.body}');
      return false;
    }
  } catch (e) {
    _showError('Error updating price on server: $e');
    return false;
  }
}


Future<void> _syncLocalPricesToServer() async {
  final unsyncedPrices = await ProductSQLiteHelper().getUnsyncedShopPrices();
  if (unsyncedPrices.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('No local changes to sync.')),
    );
    return;
  }

  final box = await Hive.openBox('login');
  final sessionId = box.get('session_id') ?? '';
  if (sessionId.isEmpty) {
    _showError('Session ID not found. Please login.');
    return;
  }

  final shopId = await _posConfigService.getShopId();
  if (shopId == null) {
    _showError('Shop ID not found.');
    return;
  }

  final url = '$baseurl/api/update_prices/$shopId/';

  final payload = {
    "jsonrpc": "2.0",
    "params": {
      "prices": unsyncedPrices
          .map((p) => {"product_id": p['id'], "changed_price": p['local_shop_price']})
          .toList()
    }
  };

  try {
    final response = await http.post(
      Uri.parse(url),
      headers: {
        HttpHeaders.cookieHeader:
            sessionId.startsWith('session_id=') ? sessionId : 'session_id=$sessionId',
        HttpHeaders.contentTypeHeader: 'application/json',
      },
      body: jsonEncode(payload),
    );

    if (response.statusCode == 200) {
      // Mark all synced
      for (var p in unsyncedPrices) {
        await ProductSQLiteHelper().markShopPriceAsSynced(p['id']);
      }

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Local prices synced successfully!')),
      );
      _applyAllFiltersSortAndPaginate(); // Refresh UI
    } else {
      debugPrint('Failed to sync prices: ${response.body}');
      _showError('Failed to sync prices with server.');
    }
  } catch (e) {
    _showError('Error syncing prices: $e');
  }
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
        // toolbarHeight: isCompact ? 100 : 120,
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
IconButton(
  icon: const Icon(Icons.sync, color: Colors.white),
  tooltip: "Sync Prices",
  onPressed: () async {
    final unsynced = await _productDb.getUnsyncedShopPrices();

    for (var product in unsynced) {
      final success = await _updatePriceOnServer(
        product['id'],
        product['shop_price']?.toDouble() ?? 0.0,
      );
      if (success) {
        await _productDb.markShopPriceAsSynced(product['id']);
      }
    }

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text("Sync complete")),
    );

    // Refresh table
    _initializeData();
  },
),

                ],
              ),
              SizedBox(height: isCompact ? 10 : 12),
            ],
          ),
        ),
      ),
      body: Column(
        children: [
          
           Padding(
  padding: const EdgeInsets.symmetric(horizontal: 12.0, vertical: 8.0),
                   child:Container(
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

           ),
    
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
                                      DataColumn(label: Text('Price Difference', style: _headerStyle),numeric: true, onSort: onSort),
                                      DataColumn(label: Text('Actions', style: _headerStyle)),
                                     
                                    ],
                                    rows: 
  _paginatedProducts.asMap().entries.map((entry) {
  final index = entry.key;
  final product = entry.value;

  final serialNumber = _currentPage * _rowsPerPage + index + 1;
  final originalPrice = (product['list_price'] ?? 0.0).toDouble();
  final localShopPrice = (product['shop_price'] ?? originalPrice).toDouble(); // Use local_shop_price here
 final double difference = localShopPrice != 0
    ? (localShopPrice - originalPrice)
    : 0.0;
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
    DataCell(
  difference != 0 && localShopPrice != 0
      ? Text(
          '+ ₹${difference.abs().toStringAsFixed(2)}',
          style: TextStyle(
            color: difference > 0 ? Colors.green : Colors.red,
            fontWeight: FontWeight.bold,
          ),
        )
      : const Text('0.00'), // Empty if no difference or localShopPrice is zero
),
DataCell(
  IconButton(
    icon: const Icon(Icons.edit, color: Colors.blue),
    tooltip: "Edit Local Shop Price",
    onPressed: () async {
      final controller = TextEditingController(
        text: localShopPrice.toString(),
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
                onPressed: () => Navigator.pop(context),
                child: const Text("Cancel"),
              ),
              ElevatedButton(
                onPressed: () {
                  final value = double.tryParse(controller.text);
                  if (value != null) {
                    Navigator.pop(context, value);
                  }
                },
                child: const Text("Save"),
              ),
            ],
          );
        },
      );

      if (newLocalPrice != null) {
        // 1️⃣ Update SQLite locally
        await _productDb.updateLocalPrice(product['id'], newLocalPrice);
       await _fetchAndLoadData(); 
        // 2️⃣ Update in-memory list for immediate UI refresh
        final index = _allProducts.indexWhere((p) => p['id'] == product['id']);
        if (index != -1) {
          _allProducts[index]['local_shop_price'] = newLocalPrice;
          _allProducts[index]['unsynced'] = true; // mark as unsynced
        }

        _applyAllFiltersSortAndPaginate();

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Price updated locally')),
        );
      }
    },
  ),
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




