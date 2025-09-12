import 'dart:convert';
import 'dart:io';
import 'dart:async';
import 'package:http/http.dart' as http;
import 'package:flutter/material.dart';
import 'package:hive_flutter/adapters.dart';
import 'package:rcspos/localdb/CategorySQLiteHelper.dart';
import 'package:rcspos/localdb/product_sqlite_helper.dart';
import 'package:rcspos/screens/localshopprice.dart';
import 'package:rcspos/services/categoryservice.dart';
import 'package:rcspos/utils/urls.dart'; // Ensure this path is correct

class Productstablepage extends StatefulWidget {
  final Function(Map<String, dynamic>)? onAddToCart;
  final Set<int>? addedProductIds;
  final int? categoryId;
  final String? categoryName;
  
  final String? searchQuery;
  final bool? showOnlyInStock; // This is the filter control from parent

  const Productstablepage({
    super.key,
    this.onAddToCart,
    this.addedProductIds,
    this.categoryId,
    this.categoryName,
    this.searchQuery,
    this.showOnlyInStock,
  });

  @override
  State<Productstablepage> createState() => _ProductstablepageState();
}

class _ProductstablepageState extends State<Productstablepage> {
  late final CategoryService _categoryService;
  int? _selectedCategoryId;
  List<Map<String, dynamic>> categories = [];
  List<Map<String, dynamic>> _allProducts = [];
  List<Map<String, dynamic>> _filteredAndSortedProducts = [];
  List<Map<String, dynamic>> _paginatedProducts = [];

  bool _loading = true;
  int? _sortColumnIndex;
  bool _sortAscending = true;

  final TextEditingController _searchController = TextEditingController();
  String _currentSearchQuery = '';
  String _filterLabel = 'All Products'; // Default label
  bool? _currentShowOnlyInStock; // Internal state for the stock filter
  Timer? _debounce;

  // Pagination Variables
  int _currentPage = 0;
  int _rowsPerPage = 10;
  int _totalFilteredProductsCount = 0; // Total count after filtering, before pagination

@override
void initState() {
  super.initState();
  _selectedCategoryId = widget.categoryId;
  _currentSearchQuery = (widget.searchQuery ?? '').toLowerCase();
  _searchController.text = widget.searchQuery ?? '';
  _currentShowOnlyInStock = widget.showOnlyInStock;
  _updateFilterLabel(_currentShowOnlyInStock);

  _initializeData();
  _startPeriodicSync();
  _loadLocalCategories();
}
void _startPeriodicSync() {
  Timer.periodic(Duration(minutes: 10), (timer) {
    _fetchAndUpdateCategories();
  });
  // Also trigger immediately:
  _fetchAndUpdateCategories();
}
Future<void> _fetchAndUpdateCategories() async {
  await CategoryService.syncCategories();
  final updatedCats = await CategoryService.getLocalCategories();
  if (mounted && updatedCats.isNotEmpty) {
    setState(() {
      categories = updatedCats;
      _loading = false;
    });
  }
}

  @override
  void didUpdateWidget(covariant Productstablepage oldWidget) {
    super.didUpdateWidget(oldWidget);
    bool shouldReapplyFilters = false;

    if ((widget.searchQuery ?? '').toLowerCase() != _currentSearchQuery) {
      _currentSearchQuery =(widget.searchQuery ?? '').toLowerCase();
      _searchController.text =(widget.searchQuery ?? ''); // Update controller text
      _currentPage = 0; // Reset page on search change
      shouldReapplyFilters = true;
    }

    if (widget.showOnlyInStock != _currentShowOnlyInStock) {
      _currentShowOnlyInStock = widget.showOnlyInStock;
      _updateFilterLabel(_currentShowOnlyInStock);
      _currentPage = 0; // Reset page on filter change
      shouldReapplyFilters = true;
    }

    if (widget.categoryId != oldWidget.categoryId) {
      _currentPage = 0; // Reset page on category change
      shouldReapplyFilters = true;
    }

    if (shouldReapplyFilters) {
      _applyAllFiltersSortAndPaginate();
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    _debounce?.cancel();
    super.dispose();
  }

  // Helper to update the filter label based on the selected stock filter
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
    await _fetchRawProductsFromLocalDb();
    _applyAllFiltersSortAndPaginate(); // Apply initial filters/sort/paginate
    setState(() => _loading = false);
  }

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



  // Fetches ALL products from local DB, does NOT apply any filters
  Future<void> _fetchRawProductsFromLocalDb() async {
    try {
      final productDb = ProductSQLiteHelper();
      final localProducts = await productDb.fetchProducts(); // Fetches all products
      setState(() {
        _allProducts = localProducts;
      });
      productDb.close();
    } catch (e) {
      _showError('Failed to load products from local DB: $e');
      setState(() {
        _allProducts = []; // Ensure it's empty on error
      });
    }
  }

  // Central method to apply all filters, then sort, then paginate
  void _applyAllFiltersSortAndPaginate() {
    List<Map<String, dynamic>> tempFiltered = List.from(_allProducts);

    // 1. Apply Search Filter
    if (_currentSearchQuery.isNotEmpty) {
      tempFiltered = tempFiltered.where((product) {
        final name = product['name']?.toString().toLowerCase() ?? '';
        final code = product['default_code'] is String && product['default_code'] != 'false'
            ? product['default_code'].toString().toLowerCase()
            : '';
        final query = _currentSearchQuery;
        return name.contains(query) || code.contains(query);
      }).toList();
    }

    // 2. Apply Category Filter (CORRECTED)
    if (_selectedCategoryId != null && _selectedCategoryId != 0) {
  tempFiltered = tempFiltered.where((product) {
    Map<String, dynamic> categoryMap;
    if (product['pos_categ_ids'] is List && product['pos_categ_ids'].isNotEmpty) {
      categoryMap = product['pos_categ_ids'][0] as Map<String, dynamic>;
    } else if (product['pos_categ_ids'] is Map) {
      categoryMap = product['pos_categ_ids'] as Map<String, dynamic>;
    } else {
      return false;
    }
    return categoryMap['id'] == _selectedCategoryId;
  }).toList();
}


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
          aValue = (a['name'] as String? ?? '').toLowerCase();
          bValue = (b['name'] as String? ?? '').toLowerCase();
          break;
        case 2: // Product Code
          aValue = (a['default_code'] is String && a['default_code'] != 'false' ? a['default_code'] as String : '').toLowerCase();
          bValue = (b['default_code'] is String && b['default_code'] != 'false' ? b['default_code'] as String : '').toLowerCase();
          break;
        case 3: // Category (CORRECTED ACCESS)
          Map<String, dynamic> aCateg;
          if (a['pos_categ_ids'] is List && a['pos_categ_ids'].isNotEmpty) {
            aCateg = a['pos_categ_ids'][0] as Map<String, dynamic>;
          } else if (a['pos_categ_ids'] is Map) {
            aCateg = a['pos_categ_ids'] as Map<String, dynamic>;
          } else {
            aCateg = {'name': null};
          }
          aValue = (aCateg['name'] != null) ? aCateg['name'].toString().toLowerCase() : '';
          Map<String, dynamic> bCateg;
          if (b['pos_categ_ids'] is List && b['pos_categ_ids'].isNotEmpty) {
            bCateg = b['pos_categ_ids'][0] as Map<String, dynamic>;
          } else if (b['pos_categ_ids'] is Map) {
            bCateg = b['pos_categ_ids'] as Map<String, dynamic>;
          } else {
            bCateg = {'name': null};
          }
          bValue = (bCateg['name'] != null) ? bCateg['name'].toString().toLowerCase() : '';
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

      return _sortAscending ? comparisonResult : -comparisonResult;
    });
  }

void _showError(String message) {
  if (!mounted) return; 
  setState(() => _loading = false);

  // ✅ Still check before using context
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(message)),
  );
}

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
                    'Products',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: isCompact ? 18 : 22,
                      fontFamily: 'Arial',
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Row(
                   
                    children: [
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
                  const SizedBox(width: 10,),
                 ElevatedButton(
      onPressed: () {
        Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (context) =>
                              LocalShopPricePage(),
                        ),
                      );
      },
      style: ElevatedButton.styleFrom(
        
        backgroundColor: const Color.fromARGB(255, 219, 224, 224),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      ),
      child: const Text("Set Local Price",style: TextStyle(fontWeight: FontWeight.bold),),
    ),

                  ],),
               ],
              ),
              SizedBox(height: isCompact ? 10 : 12),
        ],
          ),
        ),
      ),
      body:
       Column(
        children: [
          const SizedBox(height: 10,),
       Row(
  children: [
    // 🔍 Search Bar
    Expanded(
      child: Container(
        height: isCompact ? 40 : 44,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(28),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.45),
              spreadRadius: 0,
              blurRadius: 8,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: TextField(
          controller: _searchController,
          onChanged: (value) {
            _currentPage = 0;
            if (_debounce?.isActive ?? false) _debounce!.cancel();
            _debounce = Timer(const Duration(milliseconds: 500), () {
              final newQuery = value.toLowerCase();
              if (_currentSearchQuery != newQuery) {
                setState(() {
                  _currentSearchQuery = newQuery;
                });
                _applyAllFiltersSortAndPaginate();
              }
            });
          },
          decoration: InputDecoration(
            hintText: 'Search products by name or code...',
            hintStyle: TextStyle(
              color: Colors.grey,
              fontFamily: 'Arial',
              fontSize: isCompact ? 14 : 15,
            ),
            border: InputBorder.none,
            prefixIcon: Icon(Icons.search, color: Colors.grey, size: isCompact ? 20 : 22),
            contentPadding: EdgeInsets.symmetric(horizontal: 15, vertical: isCompact ? 10 : 12),
          ),
        ),
      ),
    ),

    const SizedBox(width: 10),

// 3️⃣ Update DropdownButton
Container(
  height: isCompact ? 40 : 44,
  padding: const EdgeInsets.symmetric(horizontal: 12),
  decoration: BoxDecoration(
    color: Colors.white,
    borderRadius: BorderRadius.circular(28),
    boxShadow: [
      BoxShadow(
        color: Colors.black.withOpacity(0.25),
        spreadRadius: 0,
        blurRadius: 6,
        offset: const Offset(0, 3),
      ),
    ],
  ),
  child: DropdownButtonHideUnderline(
    child: DropdownButton<int?>(
      value: _selectedCategoryId, // Use state variable
      hint: Text(
        "Category",
        style: TextStyle(
          fontSize: isCompact ? 14 : 15,
          fontFamily: 'Arial',
          color: Colors.grey[700],
        ),
      ),
      icon: Icon(Icons.arrow_drop_down, color: Colors.grey[700]),
      items: [
        const DropdownMenuItem<int?>(
          value: null,
          child: Text("All Categories"),
        ),
        ...categories.map((cat) {
          return DropdownMenuItem<int?>(
            value: cat['id'] as int,
            child: Row(
              children: [
                const Icon(Icons.category, size: 18, color: Colors.black54),
                const SizedBox(width: 8),
                Text(cat['name'] ?? 'Unnamed'),
              ],
            ),
          );
        }).toList(),
      ],
      onChanged: (value) {
        setState(() {
          _selectedCategoryId = value; // Save selected category
          _currentPage = 0; // Reset pagination
        });
        _applyAllFiltersSortAndPaginate(); // Re-filter products
        print("Category selected: $value");
      },
    ),
  ),
),
    const SizedBox(width: 10),

    // 💰 Set Local Price Button
  ],
),
  const SizedBox(height: 10,),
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
                : _totalFilteredProductsCount == 0 && _currentSearchQuery.isEmpty && widget.categoryId == null && _currentShowOnlyInStock == null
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
                                      DataColumn(label: Text('Category', style: _headerStyle), onSort: onSort),
                                      DataColumn(label: Text('Price', style: _headerStyle), numeric: true, onSort: onSort),
                                      DataColumn(label: Text('GST', style: _headerStyle), numeric: true, onSort: onSort), // Changed from Gst to GST for consistency
                                      DataColumn(label: Text('Stock', style: _headerStyle), numeric: true, onSort: onSort),
                                      DataColumn(label: Text('Actions', style: _headerStyle)),
                                    ],
                                    rows: _paginatedProducts.asMap().entries.map((entry) {
                                      final index = entry.key;
                                      final product = entry.value;

                                      final serialNumber = _currentPage * _rowsPerPage + index + 1;

                                      final price = (product['list_price'] ?? 0.0).toDouble();
                                      final code = product['default_code'] is String && product['default_code'] != 'false'
                                          ? product['default_code'] as String
                                          : '-';
                                      final stock = (product['qty_available']?.toInt() ?? 0); // Removed unnecessary .toInt()
                                      // final productId = product['id']; // Not used in this snippet
                                      // final inCart = widget.addedProductIds.contains(productId); // Not used here

                                      // Corrected Category access
                                      Map<String, dynamic> categMap;
                                      if (product['pos_categ_ids'] is List && product['pos_categ_ids'].isNotEmpty) {
                                        categMap = product['pos_categ_ids'][0] as Map<String, dynamic>;
                                      } else if (product['pos_categ_ids'] is Map) {
                                        categMap = product['pos_categ_ids'] as Map<String, dynamic>;
                                      } else {
                                        categMap = {'name': null};
                                      }
                                      final category = (categMap['name'] != null) ? categMap['name'] as String : 'No Category';

                                      // Corrected Tax access and handling
                                      final taxListRaw = (product['taxes_id'] is List)
                                          ? (product['taxes_id'] as List)
                                              .map((tax) {
                                                if (tax is Map && tax['name'] != null) {
                                                  return tax['name'] as String;
                                                }
                                                return ''; // Return empty string for invalid tax items
                                              })
                                              .where((name) => name.isNotEmpty) // Filter out empty strings
                                              .join(', ')
                                          : ''; // Default to empty string if not a list

                                      final taxList = taxListRaw.isNotEmpty ? taxListRaw : 'No Tax';

                                      final unit = (product['uom_id'] is List && product['uom_id'].length > 1)
                                          ? '/${product['uom_id'][1]} técnicos'
                                          : '';

                                      return DataRow(
                                        cells: [
                                          DataCell(Text(serialNumber.toString())),
                                          DataCell(Text(product['name'] ?? 'Unnamed')),
                                          DataCell(Text(code)),
                                          DataCell(Text(category)),
                                          DataCell(Text('₹${price.toStringAsFixed(2)}$unit')),
                                          DataCell(Text(taxList)),
DataCell(
  Align(
    alignment: Alignment.centerRight, // 👈 aligns content to start
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: BoxDecoration(
        color: stock > 0 ? const Color.fromARGB(255, 25, 167, 29).withOpacity(0.8) : Colors.red.withOpacity(0.8),
        borderRadius: BorderRadius.circular(8),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.25),
            blurRadius: 4,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Text(
        stock > 0 ? '$stock' : '0',
        style: const TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w500,
          fontSize: 12,
          fontFamily: 'Arial',
          shadows: [
            Shadow(
              blurRadius: 3,
              color: Colors.black45,
              offset: Offset(0, 1),
            ),
          ],
        ),
      ),
    ),
  ),
),
                                          DataCell(
                                            IconButton(
                                              icon: const Icon(Icons.remove_red_eye),
                                              onPressed: () {
                                                showDialog(
                                                  context: context,
                                                  builder: (_) => AlertDialog(
                                                    title: Text(product['name'] ?? 'No name'),
                                                    content: Column(
                                                      mainAxisSize: MainAxisSize.min,
                                                      crossAxisAlignment: CrossAxisAlignment.start,
                                                      children: [
                                                        Text("Price: ₹${product['list_price'] ?? '0'}"),
                                                        Text("Category: $category"), // Use already parsed category
                                                        Text("Taxes: $taxList"), // Use already parsed taxList
                                                        Text("Stock: $stock"),
                                                      ],
                                                    ),
                                                    actions: [
                                                      TextButton(
                                                        onPressed: () => Navigator.pop(context),
                                                        child: const Text("Close"),
                                                      )
                                                    ],
                                                  ),
                                                );
                                              },
                                            ),
                                          ),
                                        ],
                                      );
                                    }).toList(),
                                  ),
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