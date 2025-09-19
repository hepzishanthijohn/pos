// product_page.dart
import 'dart:convert';
import 'dart:io';
import 'dart:async';
import 'package:rcspos/services/product_service.dart';
import 'package:getwidget/getwidget.dart';
import 'package:flutter/material.dart';
import 'package:rcspos/localdb/product_sqlite_helper.dart';


class ProductPage extends StatefulWidget {
    final Function(Map<String, dynamic>)? onAddToCart; // Made optional
  final Set<int>? addedProductIds;
  final int? categoryId;
  final String? categoryName;
  final String? searchQuery;
  final bool? showOnlyInStock;
final ValueChanged<int>? onTotalProductsChanged;
  final VoidCallback? onProductsFetched;
  const ProductPage({
    super.key,
    this.onAddToCart,
    this.onTotalProductsChanged,
    this.addedProductIds,
    this.categoryId,
    this.categoryName,
    this.searchQuery,
    this.showOnlyInStock, // ✅ now nullable
    this.onProductsFetched,
  });

  @override
  State<ProductPage> createState() => ProductPageState();
}

class ProductPageState extends State<ProductPage> {
   final ProductService _productService = ProductService();
  List<Map<String, dynamic>> products = [];
  List<Map<String, dynamic>> taxes = [];
    String _filterMode = 'in_stock'; // 'all', 'in_stock', 'out_of_stock'
  String _filterLabel = 'In Stock';
  bool _loading = true;
  bool _syncing = false; // Add this for sync loading state
  Map<int, int> cartQuantities = {};
Map<int, double> originalQuantities = {};
// Store original qty_available
  bool _toggleValue = false; // true = In Stock only, false = All
  String _searchQuery = '';
  late Set<int> localAddedProductIds;
@override
void initState() {
  super.initState();
   _searchQuery = widget.searchQuery?.toLowerCase() ?? '';
   localAddedProductIds = widget.addedProductIds ?? {};
  //  _syncProducts();
  fetchProducts();       // Show only from local DB
  startSyncTimer();  
  
      // Start periodic sync
}
@override

  void didUpdateWidget(ProductPage oldWidget) {
  super.didUpdateWidget(oldWidget);

  // If category, stock filter, or search query changes, refetch
  if (oldWidget.categoryId != widget.categoryId ||
      oldWidget.searchQuery != widget.searchQuery ||
      oldWidget.showOnlyInStock != widget.showOnlyInStock) {
    fetchProducts(); // <-- this is your product loading function
  }

  if (oldWidget.addedProductIds != widget.addedProductIds) {
    localAddedProductIds = widget.addedProductIds ?? {};
  }
}

// ProductPage.dart
  void updateQuantities(List<Map<String, dynamic>> cart) {
    setState(() {
      for (final product in products) {
        final productId = product['id'];
        final original = originalQuantities[productId] ?? product['qty_available'] ?? 0;

        // Find if this product is in the cart
  final cartItem = cart.firstWhere(
  (item) => item['id'] == productId,
  orElse: () => <String, int>{'quantity': 0}, // Explicit int map
);


        final cartQty = cartItem['quantity'] ?? 0;

        // 🔑 Recalculate available stock
        product['qty_available'] = (original - cartQty).clamp(0, original).toInt();
      }
    });
  }


void startSyncTimer() {
  // Immediate sync at startup
  // _syncProducts();

  // ✅ Periodic sync every 30 minutes
  Timer.periodic(const Duration(minutes: 10), (timer) {
    _syncProducts();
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

  try {
    // ✅ Load from local DB, filter by category if specified
    List<Map<String, dynamic>> localProducts;
    if (widget.categoryId != null) {
      localProducts = await productHelper.fetchProductsByCategory(widget.categoryId!);
    } else {
      localProducts = await productHelper.fetchProducts();
    }

    // ✅ Directly process and assign to products (no mergedProducts)
    products = localProducts.map((product) {
      final shopPrice = (product['shop_price'] ?? 0).toDouble();
      final listPrice = (product['list_price'] ?? 0).toDouble();
      final displayPrice = shopPrice > 0 ? shopPrice : listPrice;

      return {
        ...product,
        'display_price': displayPrice,
        'display_name': product['name'] ?? 'Unnamed',
      };
    }).toList();

    // Store original quantities
    originalQuantities.clear();
   for (var product in products) {
  int id = product['id'];
  double qty = (product['qty_available'] ?? 0).toDouble(); // not toInt
  originalQuantities[id] = qty;
}


    setState(() => _loading = false);
    widget.onTotalProductsChanged?.call(products.length);
    widget.onProductsFetched?.call();
  } catch (e) {
    debugPrint('❌ Local fetch failed: $e');
    setState(() => _loading = false);
    showError('Could not load products from local DB.');
  } finally {
    productHelper.close();
  }
}


  Future<void> _syncProducts() async {
    setState(() => _loading = true);
    await _productService.syncProductsFromServer();

    // Refresh local DB products
    products = await _productService.fetchLocalProducts(categoryId: widget.categoryId);

    // Update original quantities
    for (var product in products) {
      int id = product['id'];
     double qty = (product['qty_available'] ?? 0).toDouble();
originalQuantities[id] = qty;

    }

    setState(() => _loading = false);
    widget.onTotalProductsChanged?.call(products.length);
    widget.onProductsFetched?.call();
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
  final name = product['name']?.toLowerCase() ?? '';
  final code = product['default_code'] is String
      ? product['default_code']!.toLowerCase()
      : product['default_code'] is bool
          ? product['default_code'].toString().toLowerCase()
          : '';
  final matchesSearch = name.contains(_searchQuery) || code.contains(_searchQuery);

final stock = (product['qty_available'] ?? 0).toDouble();

if (actualShowOnlyInStock == true) {
    return matchesSearch && stock > 0;
} else if (actualShowOnlyInStock == false) {
    return matchesSearch && stock <= 0;
} else {
    return matchesSearch;
}

}).toList();

final int totalCount = filteredProducts.length; // ✅ total count based on filter


 return LayoutBuilder(
 
      builder: (context, constraints) {
        return Scaffold( // Wrap with Scaffold to support FloatingActionButton
          backgroundColor: const Color.fromARGB(255, 255, 255, 255),
          body: Column(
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
  mainAxisExtent: 170, // 👈 fixed height in pixels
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
  orElse: () => {'id': 0, 'amount': 0, 'name': 'No Tax'}, // default values
);

            gstRate = (matchingTax['amount'] ?? 0).toDouble();

            }

            final gstAmount = price * (gstRate / 100);

final stock = (product['qty_available'] ?? 0).toDouble();

// Utility function as before
String formatQty(num value) {
  final d = value.toDouble();
  if (d % 1 == 0) {
    // whole number -> "60"
    return d.toInt().toString();
  }
  // 1 decimal precision if that's enough (e.g., 60.5)
  if ((d * 10) % 1 == 0) return d.toStringAsFixed(1);
  return d.toStringAsFixed(2);
}

final stockDisplay = formatQty(stock);

            final productId = product['id'];
            final productCode = product['default_code'] ?? '';

          final alreadyInCart = localAddedProductIds.contains(productId);
         String category = 'No Category';

Map<String, dynamic> categMap;
if (product['pos_categ_ids'] is List && product['pos_categ_ids'].isNotEmpty) {
  categMap = product['pos_categ_ids'][0] as Map<String, dynamic>;
} else if (product['pos_categ_ids'] is Map) {
  categMap = product['pos_categ_ids'] as Map<String, dynamic>;
} else {
  categMap = {'id': null, 'name': null};
}
if (categMap['name'] != null && categMap['name'] is String && (categMap['name'] as String).isNotEmpty) {
  category = categMap['name'] as String;
}
final shopPrice = (product['shop_price'] as num?)?.toDouble() ?? 0.0;
final listPrice = (product['list_price'] as num?)?.toDouble() ?? 0.0;
final displayPrice = shopPrice > 0 ? shopPrice : listPrice;

//  final stock = (product['qty_available'] ?? 0).toDouble();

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

            String unitName = '';
            if (product['uom_id'] is List && product['uom_id'].isNotEmpty) {
              final uomMap = product['uom_id'][0] as Map<String, dynamic>;
              unitName = uomMap['name'] ?? '';
            }

            return InkWell( // Wrap the Card with InkWell
  

onTap: product['qty_available'] > 0
  ? () {
      // Update Cart
      setState(() {
        // Actual stock is recalculated each time
        cartQuantities[productId] = (cartQuantities[productId] ?? 0) + 1;
        localAddedProductIds.add(productId);

        // Always recalculate after cart change
        final cart = cartQuantities.entries.map((e) => <String, int>{
          'id': e.key,
          'quantity': e.value,
        }).toList();
        updateQuantities(cart);
      });

      widget.onAddToCart?.call({
        ...product,
        'list_price': price,
        'quantity': cartQuantities[productId],
      });
    }
  : null,


 // alreadyInCart is not needed!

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
  height: 60,
  decoration: BoxDecoration(
    borderRadius: BorderRadius.circular(5),
    color: const Color.fromARGB(255, 255, 255, 255),
  ),
  child: Padding(
    padding: const EdgeInsets.only(top: 18), // 👈 Add space above text
    child: Text(
      product['name'] ?? 'Unnamed',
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
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
    decoration: BoxDecoration(
      color: stock > 0 
        ? const Color.fromARGB(255, 1, 129, 5).withOpacity(0.8)
        : Colors.red.withOpacity(0.8),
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
      stock > 0 ? stockDisplay : 'Out of Stock', // <-- Always show decimal if present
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
  if (productId == null || productId is! int) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Invalid product ID')),
    );
    return;
  }
  setState(() {
    localAddedProductIds.remove(productId);

    // Restore the stock quantity in the UI
    final originalQty = originalQuantities[productId] ?? 0;
    product['qty_available'] = originalQty;

    if ((cartQuantities[productId] ?? 0) < product['qty_available']) {
  // Allow add/increment
  cartQuantities[productId] = (cartQuantities[productId] ?? 0) + 1;
} else {
  // Show message: Cannot exceed available stock
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text('Cannot add more than available stock!')),
  );
}
  });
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
  productCode,
  style: TextStyle(
    fontSize: 13,
    fontWeight: FontWeight.w500,
    fontFamily: 'Arial',
    color: const Color.fromARGB(255, 2, 88, 248)
  ),
),
Text(
  '₹${displayPrice.toStringAsFixed(2)}${unitName.isNotEmpty ? ' / $unitName' : ''}',
  style: const TextStyle(
    fontSize: 13,
    fontWeight: FontWeight.w500,
    fontFamily: 'Arial',
    color: Color.fromARGB(255, 248, 133, 2),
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
)                  
  ); 
          },  
        ),
        ),
          ],
         ),
          // Floating Action Button for sync
          floatingActionButton: FloatingActionButton(
            mini: true, // Make the button smaller
            onPressed: () async {
            await fetchProducts();
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('Products refreshed successfully!'),
                backgroundColor: Colors.green,
              ),
            );
          },
            backgroundColor: _syncing
              ? Colors.grey.shade400
              : const Color.fromARGB(255, 33, 150, 243),
            child: _syncing
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    color: Colors.white,
                    strokeWidth: 2,
                  ),
                )
              : const Icon(
                  Icons.sync,
                  color: Colors.white,
                  size: 18,
                ),
            tooltip: _syncing ? 'Syncing...' : 'Sync Products',
          ),
          floatingActionButtonLocation: FloatingActionButtonLocation.endFloat,
        );
        
     },
    );
  

  }
}