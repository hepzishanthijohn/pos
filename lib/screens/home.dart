import 'package:flutter/material.dart';
import 'package:rcspos/components/bottonnavbar.dart';
import 'package:rcspos/components/sidebar.dart';
import 'package:rcspos/data/sampleproduct.dart';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:hive/hive.dart';
import 'package:http/http.dart' as http;
import 'package:rcspos/localdb/product_sqlite_helper.dart';
import 'package:rcspos/localdb/HeldOrderSQLiteHelper.dart';
import 'package:rcspos/localdb/customersqlitehelper.dart';
import 'package:rcspos/models/customer_model.dart';
import 'package:rcspos/services/order_sync_service.dart';
import 'package:rcspos/models/loyalityoffer.dart';
import 'package:rcspos/screens/cartpage.dart';
import 'package:rcspos/screens/closeSession.dart';
import 'package:rcspos/screens/customerpage.dart';
import 'package:rcspos/screens/holdlistpage.dart';
import 'package:rcspos/screens/localshopprice.dart';
import 'package:rcspos/screens/orderslistpage.dart';
import 'package:rcspos/screens/posconfigpage.dart';
import 'dart:async';
import 'package:rcspos/screens/productpage.dart';
import 'package:rcspos/screens/productstablepage.dart';
import 'package:rcspos/utils/urls.dart';
import 'package:rcspos/components/snackbar_helper.dart';

class HomePage extends StatefulWidget {
  final int? productId;
  final Map<String, dynamic>? posConfig;
  final String? categoryName;
  final int? categoryId;
  final String? shopCode;
  final String? shopSessionId;
  final bool? sessionState; 
  final int? posId; 
  final String? sessionId;
  final String? shopOwnerId;
  

  const HomePage({
    Key? key,
    this.posConfig,
    this.categoryName,
    this.shopCode,
    this.sessionId,
    this.shopSessionId,
    this.productId,
    this.categoryId,
    this.shopOwnerId,
    this.posId, // Required POS ID for the specific POS config
    this.sessionState,
  }) : super(key: key);

  @override
  State<HomePage> createState() => _HomePageState();
}



class _HomePageState extends State<HomePage> {
  List<LoyaltyOffer> _offers = [];

  String? _customerName;
  String? _customerPhone;
 double _minAmountForDiscount = 0.0;
double _discountPercent = 0.0;
  int totalProducts = 0;
  String? _currentHoldId;

  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  final GlobalKey<ProductPageState> productPageKey = GlobalKey<ProductPageState>();
  final Set<int> addedProductIds = {};
  final List<Map<String, dynamic>> cart = [];
  Map<String, dynamic>? selectedCustomer;
  Map<String, dynamic>? _currentCustomer;
bool _isDiscountApplied = false;

  // Add a unique key to force complete refresh when navigating back

  void _onCustomerChanged(Map<String, dynamic>? customer) {
    setState(() {
      selectedCustomer = customer;
    });
  }


  String _searchQuery = '';
  String _filterMode = 'in_stock'; // 'all', 'in_stock', 'out_of_stock'
  String _filterLabel = 'In Stock';
  int _selectedIndex = 0;
  // bool _showOnlyInStock = true; // This can be removed, as _filterMode dictates it now.

  List<Map<String, dynamic>> taxes = [];


  void showError(String message) {
    setState(() {});
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }
 @override
  void initState() {
    super.initState();

    fetchLoyaltyDiscount();
    print('shop session id: ${widget.shopSessionId}');
    print("Owner: ${widget.shopOwnerId ?? 'N/A'}"); // ✅ here
    _customerName = widget.categoryName ?? '';
    _customerPhone = '';

    // ⏰ Sync with server every 30 minutes
    Timer.periodic(const Duration(minutes: 30), (Timer timer) {
      syncWithServer();
    });

    // ⏰ Periodic sync for unsynced orders every 5 minutes
    Timer.periodic(const Duration(minutes: 20), (Timer timer) async {
      await OrderSyncService.syncUnsyncedOrders();
    });
  }

Future<void> fetchLoyaltyDiscount() async {
  final box = await Hive.openBox('login');
  final rawSession = box.get('session_id');

  if (rawSession == null) {
    debugPrint('Session not found. Sync with server aborted.');
    return;
  }

  final sessionId = rawSession.contains('session_id=')
      ? rawSession
      : 'session_id=$rawSession';

  try {
    final url =
        '${baseurl}api/loyalty.program?query={id, name,date_from,date_to,rule_ids{id,minimum_amount},reward_ids{id,discount}}';

    final response = await http.get(
      Uri.parse(url),
      headers: {
        HttpHeaders.cookieHeader: sessionId,
        HttpHeaders.contentTypeHeader: 'application/json',
      },
    );

    if (response.statusCode == 200) {
      final data = jsonDecode(response.body);

      if (data['result'] != null) {
        final List<dynamic> results = data['result'];
        final offers =
            results.map((json) => LoyaltyOffer.fromJson(json)).toList();

        // ✅ Only keep offers that are not expired
        final now = DateTime.now();
        final activeOffers =
            offers.where((offer) => offer.expiryDate.isAfter(now)).toList();

        setState(() {
          _offers = activeOffers;
        });

        debugPrint("✅ Active Loyalty offers: ${activeOffers.length}");
      }
    } else {
      debugPrint(
          '⚠ Loyalty discount fetch failed. Status code: ${response.statusCode}');
    }
  } catch (e) {
    print('❌ Failed to load loyalty discount: $e');
  }
}

Future <void> syncWithServer() async {
  final productHelper = ProductSQLiteHelper();
//  await ProductSQLiteHelper().updateStockAfterOrder(cart);



  try {
    // Fetch session
    final box = await Hive.openBox('login');
    final sessionIdRaw = box.get('session_id');
    final sessionId = sessionIdRaw?.contains('session_id=') == true
        ? sessionIdRaw
        : 'session_id=$sessionIdRaw';

    final url = '${baseurl}api/product.template'; 

    final response = await http.get(
      Uri.parse(url),
      headers: {
        HttpHeaders.cookieHeader: sessionId,
        HttpHeaders.contentTypeHeader: 'application/json',
      },
    );

    if (response.statusCode == 200) {
      // print('Shop code: ${widget.shopCode}');
      final jsonData = jsonDecode(response.body);
      final List<Map<String, dynamic>> products = List<Map<String, dynamic>>.from(jsonData['result']);
      await productHelper.insertProducts(products);
      debugPrint('✅ Products synced with central server');
    } else {
      debugPrint('❌ Failed to sync: ${response.statusCode}');
    }
  } catch (e) {
    debugPrint('❌ Sync error: $e');
  } finally {
    productHelper.close();
  }
}

void handleAddToCart(Map<String, dynamic> product) {
  final int productId = product['id'];
  final index = cart.indexWhere((item) => item['id'] == productId);

  // Get original total stock from ProductPage or fall back to qty_available
  final originalStock = productPageKey.currentState?.originalQuantities[productId] ?? product['qty_available'] ?? 0;

  // Current quantity already in cart
  final currentQty = index >= 0 ? (cart[index]['quantity'] ?? 0) : 0;

  // Remaining stock = original - current cart qty
  final remainingStock = originalStock - currentQty;

  if (remainingStock <= 0) {
    showError('No more stock available for this product');
    return;
  }

  // Calculate GST per unit (only when adding new item)
  double gstRate = 0.0;
  final dynamic taxesId = product['taxes_id'];
    if (taxesId is List && taxesId.isNotEmpty) {
      final taxId = taxesId.first;
      final matchingTax = taxes.firstWhere(
        (tax) => tax['id'] == taxId,
        orElse: () => {'id': 0, 'amount': 0, 'name': 'No Tax'}, // default values
      );
      gstRate = (matchingTax['amount'] ?? 0).toDouble();
    }
  final price = (product['list_price'] ?? 0).toDouble();
  final gstPerUnit = price * (gstRate / 100);

  setState(() {
    if (product.containsKey('remove') && product['remove'] == true) {
      cart.removeWhere((item) => item['id'] == productId);
      addedProductIds.remove(productId);
    } else if (index >= 0) {
      // When increasing quantity, keep the existing GST per unit value
      cart[index]['quantity'] = currentQty + 1;
      // GST per unit remains the same, don't recalculate
    } else {
      // When adding new item, calculate and store GST per unit
      final productWithGst = Map<String, dynamic>.from(product);
      productWithGst['quantity'] = 1;
      productWithGst['gst'] = gstPerUnit;
      cart.add(productWithGst);
      addedProductIds.add(productId);
    }
  });

  // Update displayed stock in ProductPage
  productPageKey.currentState?.updateQuantities(cart);

  print('shopcode: ${widget.shopCode}');
  print("🛒 Current cart: ${jsonEncode(cart)}");
}

  Future<void> selectCustomer() async {

  final result = await Navigator.push(
    context,
    MaterialPageRoute(builder: (context) => CustomerPage(
       posId: widget.posId,
        sessionState: widget.sessionState,
    )),
  );

  if (result != null && result is Map<String, dynamic>) {
    setState(() {
      selectedCustomer = result;
    });

    // Also update customer info in CartPage if needed
    // This depends on how CartPage receives customer info; ensure it uses selectedCustomer map
  }
}

  bool _isHoldPaused = false;

  void _onHoldPressed() async {
    if (_isHoldPaused) {
      // If hold is paused, do nothing or show a message
      showCustomSnackBar(
        context: context,
        title: '',
        message: 'This order is already in the holdlist. Please clear or load another order.',
        type: SnackBarType.warning,
        icon: Icons.pause_circle_filled,
      );
      return;
    }

    if (cart.isEmpty) {
      showCustomSnackBar(
        context: context,
        title: 'Empty Order',
        message: 'Orders are empty',
        type: SnackBarType.error,
        icon: Icons.error_outline,
        isError: true,
      );
      return;
    }

    print('Hold button pressed - store data only');

    // Calculate totals
    double subtotal = 0.0;
    double totalGst = 0.0;
    for (var item in cart) {
      final quantity = (item['quantity'] as num?)?.toDouble() ?? 0.0;
      final price = (item['list_price'] as num?)?.toDouble() ?? 0.0;
      final gst = (item['gst'] as num?)?.toDouble() ?? 0.0;
      subtotal += quantity * price;
      totalGst += quantity * gst;
    }
    final totalAmount = subtotal + totalGst;

    // Get remote_id for customer if available
    int? customerIdToSave = selectedCustomer?['id'];
    if (customerIdToSave != null) {
      final customerDb = Customersqlitehelper.instance;
      await customerDb.init();
      final customers = await customerDb.getAllCustomers();
      Customer? customer;
      try {
        customer = customers.firstWhere((c) => c.id == customerIdToSave);
      } catch (e) {
        customer = null;
      }
      if (customer != null && customer.remoteId != null) {
        customerIdToSave = customer.remoteId;
      }
    }

    // Save current order details to local storage (HeldOrderSQLiteHelper)
    final heldOrderHelper = HeldOrderSQLiteHelper.instance;
    await heldOrderHelper.init();

    final holdId = DateTime.now().millisecondsSinceEpoch.toString();

    await heldOrderHelper.saveHeldOrder(
      holdId: holdId,
      customerId: customerIdToSave,
      customerName: selectedCustomer?['name'] ?? 'Guest',
      customerPhone: selectedCustomer?['phone'] ?? '',
      totalAmount: totalAmount,
      cart: cart,
    );

    // Clear current cart and customer selection
    setState(() {
      cart.clear();
      addedProductIds.clear();
      selectedCustomer = null;
      _isDiscountApplied = false;
      _minAmountForDiscount = 0.0;
      _discountPercent = 0.0;
      _isHoldPaused = true;
    });

    // Update product quantities
    productPageKey.currentState?.updateQuantities([]);

    showCustomSnackBar(
      context: context,
      title: '',
      message: 'Order placed on hold',
      type: SnackBarType.success,
      icon: Icons.check_circle,
    );
  }

  Future<void> _onHeldOrdersPressed() async {
    // if (_isHoldPaused) {
    //   showCustomSnackBar(
    //     context: context,
    //     title: '',
    //     message: 'This order is already in the holdlist. Please clear or load another order.',
    //     type: SnackBarType.warning,
    //     icon: Icons.pause_circle_filled,
    //   );
    //   return;
    // }

    final selectedOrder = await Navigator.of(context).push(
      MaterialPageRoute(builder: (context) => const HoldListPage()),
    );

    if (selectedOrder != null && selectedOrder is Map<String, dynamic>) {
      // Check stock availability before loading
      List<Map<String, dynamic>> adjustedCart = [];
      List<String> stockIssues = [];

      if (selectedOrder['cart'] != null && selectedOrder['cart'] is List) {
        final List<dynamic> cartList = selectedOrder['cart'];

        for (var item in cartList) {
          final productId = item['id'];
          final heldQty = item['quantity'] ?? 0;
          final productName = item['name'] ?? 'Unknown Product';

          // Get current stock from productPageKey state or fallback
          final currentStock = productPageKey.currentState?.originalQuantities[productId] ?? 0;

          if (currentStock >= heldQty) {
            // Full quantity available
            adjustedCart.add(item.cast<String, dynamic>());
          } else if (currentStock > 0) {
            // Partial stock available
            stockIssues.add('$productName stock is only $currentStock (requested: $heldQty)');
            // Add with available quantity
            final adjustedItem = Map<String, dynamic>.from(item);
            adjustedItem['quantity'] = currentStock;
            adjustedCart.add(adjustedItem);
          } else {
            // No stock available
            stockIssues.add('$productName is out of stock (requested: $heldQty)');
          }
        }
      }

      // Show dialog if there are stock issues
      if (stockIssues.isNotEmpty) {
        final shouldProceed = await showDialog<bool>(
          context: context,
          builder: (BuildContext context) {
            return AlertDialog(
              title: const Text('Stock Issues'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Some products have insufficient stock:'),
                  const SizedBox(height: 8),
                  ...stockIssues.map((issue) => Text('• $issue')),
                  const SizedBox(height: 16),
                  const Text('Products with available stock will be adjusted to maximum available quantity. Do you want to proceed?'),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(false),
                  child: const Text('Cancel'),
                ),
              ],
            );
          },
        );

        if (shouldProceed != true) {
          // User cancelled, don't load the order
          return;
        }
      }

      // Populate the homepage with the selected held order data
      setState(() {
        // Clear existing cart and customer
        cart.clear();
        addedProductIds.clear();
        selectedCustomer = null;

        // Load adjusted cart
        cart.addAll(adjustedCart);
        addedProductIds.addAll(adjustedCart.map((item) => item['id'] as int));

        // Load customer from held order with fallback to nested customer object
        if (selectedOrder['customer_name'] != null && selectedOrder['customer_name'].toString().isNotEmpty && selectedOrder['customer_name'] != 'Guest') {
          selectedCustomer = {
            'id': selectedOrder['customer_id'],
            'name': selectedOrder['customer_name'],
            'phone': selectedOrder['customer_phone'] ?? '',
          };
        } else if (selectedOrder['customer'] != null && selectedOrder['customer'] is Map<String, dynamic>) {
          final customer = selectedOrder['customer'] as Map<String, dynamic>;
          selectedCustomer = {
            'id': customer['id'],
            'name': customer['name'] ?? 'Guest',
            'phone': customer['phone'] ?? '',
          };
        } else {
          selectedCustomer = {
            'id': selectedOrder['customer_id'],
            'name': 'Guest',
            'phone': '',
          };
        }

        // Store the hold ID for later use
        _currentHoldId = selectedOrder['hold_id'];

        // Also update customer info in CartPage if needed
        // This depends on how CartPage receives customer info; ensure it uses selectedCustomer map

        // Load discount information if any
        _isDiscountApplied = false;
        _minAmountForDiscount = 0.0;
        _discountPercent = 0.0;
        _isHoldPaused = true;
      });

      // Update product quantities in ProductPage
      productPageKey.currentState?.updateQuantities(cart);

      // Show success message
      showCustomSnackBar(
        context: context,
        title: '',
        message: 'Held order loaded successfully',
        type: SnackBarType.success,
        icon: Icons.check_circle,
      );
    }
  }



  void _onClearOrdersPressed() {
    setState(() {
      cart.clear();
      addedProductIds.clear();
      selectedCustomer = null;
      _isDiscountApplied = false;
      _minAmountForDiscount = 0.0;
      _discountPercent = 0.0;
      _isHoldPaused = false; // Reset hold pause state
      _currentHoldId = null; // Clear hold ID for new orders
    });

    // Update product quantities
    productPageKey.currentState?.updateQuantities([]);

    showCustomSnackBar(
      context: context,
      title: '',
      message: 'Orders cleared',
      type: SnackBarType.success,
      icon: Icons.check_circle,
    );
  }

  Future<void> _onItemTapped(int index) async {
  setState(() => _selectedIndex = index);

  if (index == 1) {
    // Navigate to OrdersPage
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const OrderListPage()),
    );
  } else if (index == 2) {
final updatedCart = await Navigator.push(
  context,
  MaterialPageRoute(
    builder: (_) => Productstablepage(
    ),
  ),
);

// Update cart if returned
if (updatedCart != null && updatedCart is List<Map<String, dynamic>>) {
  setState(() {
    cart.clear();
    cart.addAll(updatedCart);
    addedProductIds.clear();
    addedProductIds.addAll(updatedCart.map((item) => item['id'] as int));
  });

  // Update product quantities
  productPageKey.currentState?.updateQuantities(updatedCart);
}

    if (updatedCart != null && updatedCart is List<Map<String, dynamic>>) {
      setState(() {
        cart.clear();
        cart.addAll(updatedCart);
        addedProductIds.clear();
        addedProductIds.addAll(updatedCart.map((item) => item['id'] as int));
      });
    }
  }  else if (index == 3) {
    // Await the result from the CartPage
    final updatedCart = await Navigator.push(
      context,



      MaterialPageRoute(
        builder: (_) => CartPage(
          discountApplied: _isDiscountApplied,
          minAmountForDiscount: _minAmountForDiscount,
          discountPercent: _discountPercent,
          shopSessionId: widget.shopSessionId ?? '',
          shopCode: widget.shopCode ?? '',
          shopOwnerId: widget.shopOwnerId,
          productId: widget.productId ?? 0,
          posId: widget.posId ?? 0,
          sessionState: widget.sessionState ?? false,
          cart: cart,
          posConfig: widget.posConfig ?? {},
          customerName: selectedCustomer?['name'],
          customerPhone: selectedCustomer?['phone'],
          customerId: selectedCustomer?['id'],
          holdId: _currentHoldId,
        ),
      ),
    );

    // If a non-null result is received, update the cart and the addedProductIds set
    if (updatedCart != null && updatedCart is List<Map<String, dynamic>>) {
      if (updatedCart.isEmpty) {
        // Cart was cleared (e.g., after hold)
        setState(() {
          cart.clear();
          addedProductIds.clear();
        });
        productPageKey.currentState?.updateQuantities([]);
      } else {
        setState(() {
          cart.clear();
          cart.addAll(updatedCart); // Update the cart with the new list
          addedProductIds.clear();
          addedProductIds.addAll(updatedCart.map((item) => item['id'] as int)); // Rebuild the set
        });

        // Update product quantities
        if (productPageKey.currentState != null) {
          final state = productPageKey.currentState!;
          for (var product in state.products) {
            final productId = product['id'];
            final originalQty = state.originalQuantities[productId] ?? 0;
        final cartItem = cart.firstWhere(
    (item) => item['id'] == productId,
    orElse: () => <String, int>{'quantity': 0}, // Explicit int map
  );


            final cartQty = cartItem.isNotEmpty ? (cartItem['quantity'] ?? 0) : 0;
            final newQtyAvailable = originalQty - cartQty;
            product['qty_available'] = newQtyAvailable >= 0 ? newQtyAvailable : 0;
          }
          state.setState(() {});
        }
      }
    }
  }
}



  @override
  Widget build(BuildContext context) {
    final isDesktop = MediaQuery.of(context).size.width >= 900;
    final isMobile = MediaQuery.of(context).size.width < 600;

    bool? actualShowOnlyInStock;
    if (_filterMode == 'in_stock') {
      actualShowOnlyInStock = true;
    } else if (_filterMode == 'out_of_stock') {
      actualShowOnlyInStock = false;
    }
    // If _filterMode is 'all', actualShowOnlyInStock remains null.


    return Scaffold(
      key: _scaffoldKey,
appBar: PreferredSize(
  preferredSize: const Size.fromHeight(70), // Adjust height as needed
  child: Container(
    decoration: const BoxDecoration(
      gradient: LinearGradient(
        colors: [
              Color.fromARGB(255, 88, 115, 233),
              Color(0xFF764ba2),
            ],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ),
    ),
    child: SafeArea(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 0, vertical: 8),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween, // ✅ Pushes left & right apart
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            // --- LEFT: Menu + Logo + Title ---
            Row(
              children: [
                IconButton(
                  icon: const Icon(Icons.menu, color: Colors.white),
                  onPressed: () => _scaffoldKey.currentState?.openDrawer(),
                  tooltip: 'Open Menu',
                ),
                Container(
                  padding: const EdgeInsets.all(0),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(25),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withOpacity(0.1),
                        blurRadius: 6,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Image.asset(
                    'assets/rcslogo.png',
                    height: 32,
                    width: 32,
                    fit: BoxFit.contain,
                  ),
                ),
                const SizedBox(width: 8),
                const Text(
                  'RCS POS',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 20,
                    fontFamily: 'Arial',
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),

            // --- RIGHT: Hold + Held Orders + Cart + More ---
            Row(
              children: [
                // Hold button
                TextButton.icon(
                  onPressed: _onHoldPressed,
                  icon: Icon(
                    _isHoldPaused ? Icons.play_arrow : Icons.pause,
                    color: Colors.white,
                  ),
                  label: const Text(
                    'Hold',
                    style: TextStyle(color: Colors.white, fontWeight: FontWeight.w500),
                  ),
                  style: TextButton.styleFrom(
                    backgroundColor: _isHoldPaused ? Colors.red[700] : Colors.orange[700],
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    elevation: 2,
                  ),
                ),
                const SizedBox(width: 8),
                // Held Orders button
                IconButton(
                  icon: const Icon(Icons.list, color: Colors.white),
                  tooltip: 'Held Orders',
                  onPressed: _onHeldOrdersPressed,
                ),
                const SizedBox(width: 8),
                // Clear Orders button
                IconButton(
                  icon: const Icon(Icons.clear, color: Colors.white),
                  tooltip: 'Clear Orders',
                  onPressed: _onClearOrdersPressed,
                ),
                const SizedBox(width: 8),
                // Cart with badge
                Stack(
                  alignment: Alignment.center,
                  children: [
                    IconButton(
                      icon: const Icon(Icons.shopping_cart,
                          color: Color.fromARGB(255, 222, 223, 221), size: 28),
                      onPressed: () async {
                        print('shopcode: ${widget.shopCode}');
                        if (isMobile) {
                          final updatedCart = await Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => CartPage(
                                 discountApplied: _isDiscountApplied,
                                minAmountForDiscount: _minAmountForDiscount,
                                discountPercent: _discountPercent,
                                shopSessionId: widget.shopSessionId ?? '',
                                shopCode: widget.shopCode ?? '',
                                shopOwnerId: widget.shopOwnerId,
                                productId: widget.productId ?? 0,
                                posId: widget.posId ?? 0,
                                sessionState: widget.sessionState ?? false,
                                cart: cart,
                                posConfig: widget.posConfig ?? {},
                                customerName: selectedCustomer?['name'],
                                customerPhone: selectedCustomer?['phone'],
                                customerId: selectedCustomer?['id'],
                                holdId: _currentHoldId,
                              ),
                            ),
                          );
    if (updatedCart != null &&
        updatedCart is List<Map<String, dynamic>>) {
      if (updatedCart.isEmpty) {
        // Cart was cleared (e.g., after hold)
        setState(() {
          cart.clear();
          addedProductIds.clear();
        });
        productPageKey.currentState?.updateQuantities([]);
      } else {
        setState(() {
          cart.clear();
          cart.addAll(updatedCart);
          addedProductIds.clear();
          addedProductIds.addAll(updatedCart
              .map((item) => item['id'] as int));
        });

        // Update product quantities
        if (productPageKey.currentState != null) {
          final state = productPageKey.currentState!;
          for (var product in state.products) {
            final productId = product['id'];
            final originalQty = state.originalQuantities[productId] ?? 0;
           final cartItem = cart.firstWhere(
  (item) => item['id'] == productId,
  orElse: () => <String, int>{'quantity': 0}, // Explicit int map
  );

            final cartQty = cartItem.isNotEmpty ? (cartItem['quantity'] ?? 0) : 0;
            final newQtyAvailable = originalQty - cartQty;
            product['qty_available'] = newQtyAvailable >= 0 ? newQtyAvailable : 0;
          }
          state.setState(() {});
        }
      }
    }
                        } else {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text(
                                  "Cart is visible in side panel on desktop"),
                            ),
                          );
                        }
                      },
                    ),
                    if (cart.isNotEmpty)
                      Positioned(
                        top: 8,
                        right: 6,
                        child: Container(
                          padding: const EdgeInsets.all(0),
                          decoration: const BoxDecoration(
                            color: Colors.red,
                            shape: BoxShape.circle,
                          ),
                          constraints: const BoxConstraints(
                            minWidth: 14,
                            minHeight: 14,
                          ),
                          child: Text(
                            cart.length.toString(),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                              fontFamily: 'Arial',
                            ),
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ),
                  ],
                ),
                 
Theme(
  data: Theme.of(context).copyWith(
    popupMenuTheme: const PopupMenuThemeData(
      color: Color.fromARGB(255, 4, 141, 9),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(8)),
      ),
    ),
  ),
child: PopupMenuButton<String>(
  child: const Icon(
    Icons.local_offer,
    color: Color.fromARGB(255, 255, 196, 0),
    size: 28,
  ),
  tooltip: 'Available Discounts',
  offset: const Offset(0, 40),
  itemBuilder: (context) {
    if (_offers.isNotEmpty) {
      // ✅ Add dividers between offers
      final List<PopupMenuEntry<String>> items = [];

      for (int i = 0; i < _offers.length; i++) {
        final offer = _offers[i];

        items.add(
          PopupMenuItem<String>(
            value: offer.id.toString(),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        offer.name,
                        style: Theme.of(context)
                            .textTheme
                            .titleMedium
                            ?.copyWith(
                              fontWeight: FontWeight.bold,
                              color: Colors.white,
                            ),
                      ),
                      const SizedBox(height: 0),
                      Text(
                        'Get ${offer.discount.toStringAsFixed(0)}% off on ₹${offer.minAmount.toStringAsFixed(0)}+ purchases',
                        style: const TextStyle(color: Colors.white),
                      ),
                    ],
                  ),
                ),
                Switch(
                  value: _isDiscountApplied &&
                      _discountPercent == offer.discount,
                  onChanged: (bool newValue) {
                    double subtotal = 0.0;
                    for (var item in cart) {
                      subtotal +=
                          (item['quantity'] ?? 0) * (item['list_price'] ?? 0);
                    }

                    if (newValue && subtotal < offer.minAmount) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                              'Discount cannot be applied. Minimum is ₹${offer.minAmount.toStringAsFixed(0)}'),
                          backgroundColor: Colors.red,
                        ),
                      );
                    } else {
                      setState(() {
                        _isDiscountApplied = newValue;
                        _discountPercent = offer.discount;
                        _minAmountForDiscount = offer.minAmount;
                      });
                      Navigator.of(context).pop();
                    }
                  },
                ),
              ],
            ),
          ),
        );

        // ✅ Add divider except after the last item
        if (i < _offers.length - 1) {
          items.add(const PopupMenuDivider(height: 1));
        }
      }

      return items;
    } else {
      return const [
        PopupMenuItem<String>(
          value: 'no_discount',
          child: Text(
            'No discounts available at this moment.',
            style: TextStyle(color: Colors.white),
          ),
        ),
      ];
    }
  },
),

),


//  IconButton(
//                   icon: const Icon(Icons.price_change, color: Colors.yellow, size: 28),
//                   tooltip: 'Set Local Price',
//                   onPressed: () {
//                     Navigator.push(
//                       context,
//                       MaterialPageRoute(
//                         builder: (context) =>
//                             LocalShopPricePage(posId: widget.posId ?? 0),
//                       ),
//                     );
//                   },
//                 ),
// IconButton(
//   icon: const Icon(Icons.note_add, color: Colors.white, size: 28),
//   tooltip: 'New Billing',
//   onPressed: () {
//     _startNewCustomerSession(); // Your method to start a new session
//   },
// ),


                // More Options
PopupMenuButton<String>(
  icon: const Icon(Icons.more_vert, color: Colors.white),
  onSelected: (value) async {
    if (value == 'close') {
      final result = await showDialog<bool>(
        context: context,
        builder: (context) => CloseSessionDialog(
          shop_owner_name: widget.posConfig?['shop_owner_name'] ?? '',
          sessionId: widget.posConfig?['session_id'] ?? '',
          posId: widget.posId ?? 0,
          sessionState: widget.sessionState ?? false,
        ),
      );

      if (result == true) {
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(builder: (context) => const POSConfigPage()),
        );
      }
    }
  },
  itemBuilder: (context) => const [
    PopupMenuItem(
      value: 'close',
      child: Text('Close Session'),
    ),
  ],
),
              ],
            ),
          ],
        ),
      ),
    ),
  ),
),
   drawer: AppDrawer(
      posConfig: widget.posConfig ?? {},
      posId: widget.posId ?? 0,
       sessionState: widget.sessionState ?? false,
      ),
 
body: Container(
  color: const Color.fromARGB(33, 219, 219, 219), // Set your desired background color here
      child: Row(
        children: [
          Expanded(
            flex: 3,
            child: ProductPage(
              key: productPageKey, // ✅ Forces rebuild
              categoryId: widget.categoryId,
              categoryName: widget.categoryName,
              onAddToCart: handleAddToCart,
              addedProductIds: addedProductIds,
              searchQuery: _searchQuery,
              showOnlyInStock: actualShowOnlyInStock,
              onTotalProductsChanged: (count) {
                    setState(() {
                      totalProducts = count;
                    });
                    print('Total Products: $count'); // for debugging
                  },
              onProductsFetched: () {
                productPageKey.currentState?.updateQuantities(cart);
              },
            ),
          ),
          if (isDesktop) const VerticalDivider(width: 1),
          if (isDesktop)
            Expanded(
              flex: 6,
              child: CartPage(
       discountApplied: _isDiscountApplied,
                minAmountForDiscount: _minAmountForDiscount,
       discountPercent: _discountPercent,
      shopSessionId: widget.shopSessionId ?? '',
      shopCode: widget.shopCode ?? '',
      shopOwnerId: widget.shopOwnerId,
      productId: widget.productId ?? 0,
      posId: widget.posId ?? 0,
      sessionState: widget.sessionState ?? false,
      posConfig: widget.posConfig ?? {},
      cart: cart,
      customerName: selectedCustomer?['name'],
      customerPhone: selectedCustomer?['phone'],
      customerId: selectedCustomer?['id'],
      holdId: _currentHoldId,
     onCartChanged: (updatedCart) {
        setState(() {
          cart.clear();
          cart.addAll(updatedCart);
          addedProductIds.clear();
          addedProductIds.addAll(updatedCart.map((item) => item['id'] as int));
        });

        // Update product quantities
        productPageKey.currentState?.updateQuantities(updatedCart);
      },
      onCustomerChanged: _onCustomerChanged,
    ),

        ),
    ],
  ),
),
     bottomNavigationBar: CustomBottomNav(
        selectedIndex: _selectedIndex,
        onTap: (index) => _onItemTapped(index),

      ),
    );
  }
  
}