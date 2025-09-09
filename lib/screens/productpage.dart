// product_page.dart
import 'dart:convert';
import 'dart:io';
import 'dart:async';
import 'package:shimmer/shimmer.dart';
import 'package:getwidget/getwidget.dart';
import 'package:flutter/material.dart';
import 'package:hive/hive.dart';
import 'package:http/http.dart' as http;
import 'package:rcspos/localdb/localshopsqlitehelper.dart';
import 'package:rcspos/localdb/product_sqlite_helper.dart';
import 'package:rcspos/utils/urls.dart';

class ProductPage extends StatefulWidget {
    final Function(Map<String, dynamic>)? onAddToCart; // Made optional
  final Set<int>? addedProductIds;
  final int? categoryId;
  final String? categoryName;
  final String? searchQuery;
  final bool? showOnlyInStock;
final ValueChanged<int>? onTotalProductsChanged;
  const ProductPage({
    super.key,
    this.onAddToCart,
    this.onTotalProductsChanged,
    this.addedProductIds,
    this.categoryId,
    this.categoryName,
    this.searchQuery,
    this.showOnlyInStock, // ✅ now nullable
  });

  @override
  State<ProductPage> createState() => ProductPageState();
}

class ProductPageState extends State<ProductPage> {
  List<Map<String, dynamic>> products = [];
  List<Map<String, dynamic>> taxes = [];
    String _filterMode = 'in_stock'; // 'all', 'in_stock', 'out_of_stock'
  String _filterLabel = 'In Stock';
  bool _loading = true;
  Map<int, int> cartQuantities = {};
  Map<int, int> originalQuantities = {}; // Store original qty_available
  bool _toggleValue = false; // true = In Stock only, false = All
  String _searchQuery = '';
@override
void initState() {
  super.initState();
   _searchQuery = widget.searchQuery?.toLowerCase() ?? '';
   
  fetchProducts();       // Show only from local DB
  startSyncTimer();  
      // Start periodic sync
}
@override
@override
void didUpdateWidget(ProductPage oldWidget) {
  super.didUpdateWidget(oldWidget);

  // If category, stock filter, or search query changes, refetch
  if (oldWidget.categoryId != widget.categoryId ||
      oldWidget.searchQuery != widget.searchQuery ||
      oldWidget.showOnlyInStock != widget.showOnlyInStock) {
    fetchProducts(); // <-- this is your product loading function
  }
}


void startSyncTimer() {
  // Immediate sync at startup
  syncWithServer();

  // ✅ Periodic sync every 30 minutes
  Timer.periodic(const Duration(minutes: 1), (timer) {
    syncWithServer();
  });
}



  Future<void> _initializeData() async {
    setState(() => _loading = true);
  
    await fetchProducts();
    setState(() => _loading = false);
  }
// product_page.dart

Future<void> fetchProducts() async {
  setState(() => _loading = true);

  final productHelper = ProductSQLiteHelper();
  final localPriceDbHelper = LocalShopPriceSQLiteHelper();

  try {
    // ✅ Load from local DB, filter by category if specified
    List<Map<String, dynamic>> localProducts;
    if (widget.categoryId != null) {
      localProducts = await productHelper.fetchProductsByCategory(widget.categoryId!);
    } else {
      localProducts = await productHelper.fetchProducts();
    }

    // Merge local price overrides
    final localPriceOverrides = await localPriceDbHelper.fetchAllLocalPrices();
    final Map<int, double> localPriceMap = {
      for (var override in localPriceOverrides)
        override['product_id']: override['local_shop_price'],
    };

    final mergedProducts = localProducts.map((product) {
      final int productId = product['id'];
      final displayPrice = localPriceMap.containsKey(productId)
          ? localPriceMap[productId]!
          : (product['list_price'] as num).toDouble();
      return {...product, 'display_price': displayPrice};
    }).toList();

    // Store original quantities
    originalQuantities.clear();
    for (var product in mergedProducts) {
      int id = product['id'];
      int qty = product['qty_available']?.toInt() ?? 0;
      originalQuantities[id] = qty;
    }

    setState(() {
      products = mergedProducts;
      _loading = false;
    });

    widget.onTotalProductsChanged?.call(products.length);
  } catch (e) {
    debugPrint('❌ Local fetch failed: $e');
    setState(() => _loading = false);
    showError('Could not load products from local DB.');
  } finally {
    productHelper.close();
    localPriceDbHelper.close();
  }
}


Future<void> syncWithServer() async {
  final box = await Hive.openBox('login');
  final sessionId = box.get('session_id') ?? '';
  if (sessionId.isEmpty) return;

  final url = '${baseurl}api/product.product?query={id,display_name,taxes_id{id,name},default_code,pos_categ_ids{id,name},list_price,qty_available}';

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
  print("products fetched from server: ${data.length} items");
  final productDb = ProductSQLiteHelper();
  await productDb.fullSyncProductsFromServer(List<Map<String, dynamic>>.from(data));

  // Refresh UI from local DB immediately
  await fetchProducts();
}
 else {
      throw Exception("Server returned ${response.statusCode}");
    }
  } catch (e) {
    print("❌ Sync failed: $e");
  }
}



  void showError(String message) {
    setState(() => _loading = false);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Widget buildProductImage(dynamic imageData) {
    if (imageData is! String || imageData.isEmpty || imageData == 'false') {
      return const Icon(Icons.image_not_supported, size: 50, color: Colors.grey);
    }

    try {
      return Image.memory(
        base64Decode(imageData),
        fit: BoxFit.cover,
        errorBuilder: (context, error, stackTrace) =>
            const Icon(Icons.broken_image, size: 40, color: Colors.grey),
      );
    } catch (_) {
      return const Icon(Icons.broken_image, size: 40, color: Colors.grey);
    }
  }

  @override
  Widget build(BuildContext context) {
    
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
 bool? actualShowOnlyInStock;
if (_filterMode == 'in_stock') {
  actualShowOnlyInStock = true;
} else if (_filterMode == 'out_of_stock') {
  actualShowOnlyInStock = false;
}
// If _filterMode is 'all', actualShowOnlyInStock remains null.

final List<Map<String, dynamic>> filteredProducts = products.where((product) {
  final name = product['display_name']?.toLowerCase() ?? '';
  final code = product['default_code'] is String
      ? product['default_code']!.toLowerCase()
      : product['default_code'] is bool
          ? product['default_code'].toString().toLowerCase()
          : '';
  final matchesSearch = name.contains(_searchQuery) || code.contains(_searchQuery);

  final stock = product['qty_available']?.toInt() ?? 0;

  if (actualShowOnlyInStock == true) {
    return matchesSearch && stock > 0;
  } else if (actualShowOnlyInStock == false) {
    return matchesSearch && stock <= 0;
  } else {
    return matchesSearch; // null = show all
  }
}).toList();

final int totalCount = filteredProducts.length; // ✅ total count based on filter


 return LayoutBuilder(
 
      builder: (context, constraints) {
        return Container(
          color: const Color.fromARGB(255, 255, 255, 255),
         child:Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
          children: [
Padding(
  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
  child: Row(
    children: [
      Expanded(
        flex: 7,
        child: Container(
          height: 35, // Slightly increased height for a better touch target
          decoration: BoxDecoration(
            color: const Color.fromARGB(255, 255, 255, 255),
            borderRadius: BorderRadius.circular(24), // Increased border radius
          
            border: Border.all(
              color: const Color.fromARGB(73, 192, 9, 209), // Lighter, more professional border
              width: 1,
            ),
          ),
          child: TextField(
            onChanged: (value) {
              setState(() => _searchQuery = value.toLowerCase());
            },
            decoration: InputDecoration(
              hintText: 'What would you like to buy?',
              hintStyle: TextStyle(color: const Color.fromARGB(255, 145, 143, 143)), // Lighter hint text
              border: InputBorder.none,
              prefixIcon: Icon(Icons.search, color: const Color.fromARGB(255, 95, 95, 95)),
              contentPadding: const EdgeInsets.symmetric(horizontal: 0, vertical: 16),
            ),
            style: const TextStyle(fontSize: 12),
          ),
        ),
      ),
      const SizedBox(width: 5), // Increased spacing between elements
      Expanded(
        flex: 4,
        child: PopupMenuButton<String>(
          onSelected: (value) {
            setState(() {
              _filterLabel = value;
              if (value == 'All') {
                _filterMode = 'all';
              } else if (value == 'In Stock') {
                _filterMode = 'in_stock';
              } else if (value == 'Out of Stock') {
                _filterMode = 'out_of_stock';
              }
            });
          },
          itemBuilder: (context) => const [
            PopupMenuItem(value: 'All', child: Text('All')),
            PopupMenuItem(value: 'In Stock', child: Text('In Stock')),
            PopupMenuItem(value: 'Out of Stock', child: Text('Out of Stock')),
          ],
          child: Container(
            height: 35, // Matched height with the search bar
            padding: const EdgeInsets.symmetric(horizontal: 0), // Increased horizontal padding
            decoration: BoxDecoration(
              border: Border.all(
                color: const Color.fromARGB(179, 146, 156, 172),
                width: 1.0,
              ),
              borderRadius: BorderRadius.circular(24), // Matched border radius
              color: const Color.fromARGB(78, 255, 255, 255),
              // boxShadow: [ // Added subtle box shadow for a unified look
              //   BoxShadow(
              //     color: Colors.grey.withOpacity(0.2),
              //     blurRadius: 10,
              //     offset: const Offset(0, 5),
              //   ),
              // ],
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.filter_list, color: Colors.grey.shade600, size: 20),
                const SizedBox(width: 4),
                Text(
                  _filterLabel,
                  style: TextStyle(
                    color: Colors.grey.shade800, // A more muted, professional color
                    fontSize: 14,
                    fontFamily: 'Arial',
                    fontWeight: FontWeight.w500,
                  ),
                ),
                Icon(Icons.arrow_drop_down, color: Colors.grey.shade600),
              ],
            ),
          ),
        ),
      ),
    ],
  ),
),
// ---
// The products count container
Padding(
  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 0), // Increased padding
  child: Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 0), // Increased padding
    decoration: BoxDecoration(
    
      borderRadius: BorderRadius.circular(16), // Increased border radius
      
    ),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Row(
          children: [
            const Icon(Icons.inventory_2_outlined, color: Color.fromARGB(255, 128, 16, 219), size: 20),
            const SizedBox(width: 5),
            Text(
              "Total Products",
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: Colors.grey.shade800,
                fontFamily: 'Arial',
              ),
            ),
          ],
        ),
        // Circular badge for count
        Container(
          padding: const EdgeInsets.all(4), // Increased padding for a larger circle
          decoration: BoxDecoration(
            color: const Color.fromARGB(255, 255, 168, 68),
            shape: BoxShape.circle,
            border: Border.all(
              color: Colors.white, // Changed to white for better contrast
              width: 2,
            ),
            boxShadow: [
              BoxShadow(
                color: const Color.fromARGB(255, 255, 174, 68).withOpacity(0.4),
                blurRadius: 8,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Text(
            "$totalCount",
            style: const TextStyle(
              color: Colors.white,
              fontSize: 14,
              fontWeight: FontWeight.bold,
              fontFamily: 'Arial',
            ),
          ),
        ),
      ],
    ),
  ),
),
        const SizedBox(height: 0),
             

         Expanded(
          child:GridView.builder(
     padding: const EdgeInsets.all(3),
          itemCount: filteredProducts.length,
gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
  crossAxisCount: constraints.maxWidth < 460
      ? 3
      : constraints.maxWidth < 500
          ? 3
          : constraints.maxWidth < 1000
              ? 3
              : 4,
  crossAxisSpacing: 0,
  mainAxisSpacing: 0,
  mainAxisExtent: 150, // 👈 fixed height in pixels
),
        itemBuilder: (context, index) {
            final product = filteredProducts[index];
           final price = (product['display_price'] ?? product['list_price'] ?? 0).toDouble();
            final dynamic taxesId = product['taxes_id']; // Use dynamic to safely check type

            double gstRate = 0.0;
            if (taxesId is List && taxesId.isNotEmpty) {
              final taxId = taxesId.first;
              final matchingTax = taxes.firstWhere(
                (tax) => tax['id'] == taxId,
                orElse: () => {},
              );
              gstRate = (matchingTax['amount'] ?? 0).toDouble();
            }

            final gstAmount = price * (gstRate / 100);

            final stock = product['qty_available']?.toInt() ?? 0;
            final productId = product['id'];
          final alreadyInCart = (widget.addedProductIds ?? {}).contains(productId);
         String category = 'No Category';

final categ = product['categ_id'];
if (categ is Map && categ.containsKey('name')) {
  final name = categ['name'];
  if (name is String && name.isNotEmpty) {
    category = name;
  }
}



final taxListRaw = (product['taxes_id'] is List)
    ? (product['taxes_id'] as List)
        .map((tax) {
          // Check if 'tax' element is a Map and has a 'name' key
          if (tax is Map && tax['name'] != null) {
            return tax['name'] as String; // Explicitly cast to String
          } else if (tax is int) { // Handle cases where tax might just be an ID (though your API sends map)
            return 'Tax ID: $tax'; // Or fetch its name if needed
          }
          return 'N/A Tax Item'; // Default for other unexpected types
        })
        .where((name) => name != 'N/A Tax Item' && !name.startsWith('Tax ID: ')) // Filter out internal placeholders
        .join(', '):"s";

final taxList = taxListRaw.isNotEmpty ? taxListRaw : 'No Tax';

            String unit = '';
            if (product['uom_id'] is List && product['uom_id'].length > 1) {
              unit = '/${product['uom_id'][1]}';
            }

            return InkWell( // Wrap the Card with InkWell
         onTap: stock > 0 && !alreadyInCart
  ? () {
      print('Selected product:');
      print(product);

      // Add to cart
      widget.onAddToCart?.call({
        ...product,
        'list_price': price,
        'quantity': 1
      });

      // Reduce stock immediately in UI
      setState(() {
        cartQuantities[productId] = 1;
        widget.addedProductIds?.add(productId);

        // Reduce the stock locally in your UI
        product['qty_available'] = (product['qty_available'] ?? 1) - 1;
      });
  }
  : alreadyInCart
      ? () {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('${product['display_name']} is already in cart. Use quantity controls to adjust.'),
            ),
          );
      }
      : null,

                 child: Container(
  decoration: BoxDecoration(
    borderRadius: BorderRadius.circular(8),
    border: Border.all(
      color: const Color.fromARGB(255, 4, 108, 150),
      width: 0.5,
    ),
    // The main gradient for the static shine
    gradient: const LinearGradient(
      colors: [
        Color.fromRGBO(255, 255, 255, 1), 
         Color.fromRGBO(255, 255, 255, 1),// Pure white at the top-left
        Color.fromARGB(255, 228, 220, 220), // Fades to a light gray
        // Ends with pure white
      ],
  
    ),
  
  ),
  margin: const EdgeInsets.symmetric(horizontal: 3, vertical: 3),
  child: Padding(
    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 4),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Your existing content starts here
        Stack(
          children: [
            // Full width image with fixed height and rounded corners
    Container(
  width: double.infinity,
  height: 70,
  decoration: BoxDecoration(
    borderRadius: BorderRadius.circular(5),
    color: const Color.fromARGB(255, 255, 255, 255),
  ),
  child: Padding(
    padding: const EdgeInsets.only(top: 25), // 👈 Add space above text
    child: Text(
      product['display_name'] ?? 'Unnamed',
      style: const TextStyle(
        fontWeight: FontWeight.w600,
        color: Color.fromARGB(255, 24, 1, 107),
        fontSize: 14,
        fontFamily: 'Arial',
      ),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
    ),
  ),
),
     // Stock status overlay positioned at top-right
            Positioned(
              top: 0,
              right: 0,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                decoration: BoxDecoration(
                  color: stock > 0 ? const Color.fromARGB(255, 1, 129, 5).withOpacity(0.8) : Colors.red.withOpacity(0.8),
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
                  stock > 0 ? '$stock' : 'Out of Stock',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w500,
                    fontSize: 11.5,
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
if (alreadyInCart)
              Positioned(
                top: 0,
                left: 0,
                child: GestureDetector(
             onTap: () {
  setState(() {
    widget.addedProductIds?.remove(productId);

    // Restore the stock quantity in the UI
    final originalQty = originalQuantities[productId] ?? 0;
    product['qty_available'] = originalQty;

    cartQuantities.remove(productId);
    widget.onAddToCart?.call({...product, 'remove': true});
  });

  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text('${product['display_name']} removed from cart')),
  );
},
   child: Container(
                   
                    padding: const EdgeInsets.all(2),
                   child: Icon(
  alreadyInCart
      ? Icons.check_circle_rounded   // ✅ selected (in cart)
      : Icons.add_circle_outline,    // ➕ not selected
  size: 18,
  color: alreadyInCart
      ? const Color.fromARGB(255, 50, 206, 2) // green for selected
      : Colors.grey.shade600,                 // gray for unselected
  semanticLabel: alreadyInCart
      ? 'Remove from cart'
      : 'Add to cart',
),

                  ),
                ),
              ),
          ],
        ),
     const SizedBox(height: 0),

Text(
  '₹${price.toStringAsFixed(2)}$unit',
  style: TextStyle(
    fontSize: 13,
    fontWeight: FontWeight.w500,
    fontFamily: 'Arial',
    color: const Color.fromARGB(255, 248, 133, 2)
  ),
),
        const SizedBox(height: 0.5),
        Text(
          category,
          style: const TextStyle(
            fontWeight: FontWeight.w600,
            fontSize: 13.5,
            fontFamily: 'Arial',
            color: Color.fromRGBO(71, 3, 182, 1)
          ),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 0.5),
        Text(
          'GST:$taxList',
          style: const TextStyle(
            fontSize: 11,
            color: GFColors.SECONDARY,
            fontWeight: FontWeight.w400,
            fontFamily: 'Arial',
          ),
        ),
      ],
    ),
  ),
)                    );
  


            
          },
        ),

        ),
 
          ],

         )
          
          
        );
        
     },
    );
  

  }
} 