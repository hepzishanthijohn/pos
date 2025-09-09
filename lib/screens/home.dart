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
import 'package:rcspos/models/loyalityoffer.dart';
import 'package:rcspos/screens/cartpage.dart';
import 'package:rcspos/screens/closeSession.dart';
import 'package:rcspos/screens/customerpage.dart';
import 'package:rcspos/screens/localshopprice.dart';
import 'package:rcspos/screens/orderslistpage.dart';
import 'package:rcspos/screens/posconfigpage.dart';
import 'dart:async';
import 'package:rcspos/screens/productpage.dart';
import 'package:rcspos/screens/productstablepage.dart';
import 'package:rcspos/utils/urls.dart';

class HomePage extends StatefulWidget {
  final int? productId;
  final Map<String, dynamic> posConfig;
  final String? categoryName;
  final int? categoryId;
  final String? shopCode;
  final String? shopSessionId;
  final bool sessionState; 
  final int posId; 
  final String? sessionId;
  final String? shopOwnerId;
  

  const HomePage({
    Key? key,
    required this.posConfig,
    this.categoryName,
    this.shopCode,
    this.sessionId,
    this.shopSessionId,
    this.productId,
    this.categoryId,
    this.shopOwnerId,
    required this.posId, // Required POS ID for the specific POS config
     required this.sessionState,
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

  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  final GlobalKey<ProductPageState> productPageKey = GlobalKey<ProductPageState>();
  final Set<int> addedProductIds = {};
  final List<Map<String, dynamic>> cart = [];
  Map<String, dynamic>? selectedCustomer;
bool _isDiscountApplied = false;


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
    final int newQty = product['quantity'] ?? 1;

    double gstRate = 0.0;
    final dynamic taxesId = product['taxes_id'];

    if (taxesId is List && taxesId.isNotEmpty) {
      final dynamic firstTax = taxesId.first;

      if (firstTax is Map<String, dynamic> && firstTax.containsKey('amount')) {
        gstRate = (firstTax['amount'] ?? 0).toDouble();
      }
    }

    final price = (product['list_price'] ?? 0).toDouble();
    final gstAmount = price * (gstRate / 100);

    final productWithGst = Map<String, dynamic>.from(product);
    productWithGst['gst'] = gstAmount;

    setState(() {
      if (product.containsKey('remove') && product['remove'] == true) {
        cart.removeWhere((item) => item['id'] == productId);
        addedProductIds.remove(productId);

        // Restore original quantity in product list
        final originalQty = productPageKey.currentState?.originalQuantities[productId] ?? 0;
        final productIndex = productPageKey.currentState?.products.indexWhere((p) => p['id'] == productId) ?? -1;
        if (productIndex >= 0) {
          productPageKey.currentState?.setState(() {
            productPageKey.currentState?.products[productIndex]['qty_available'] = originalQty;
          });
        }
      } else {
        final index = cart.indexWhere((item) => item['id'] == productId);
        if (index >= 0) {
          cart[index]['quantity'] = newQty;
          cart[index]['gst'] = gstAmount;
        } else {
          cart.add(productWithGst);
          addedProductIds.add(productId);
        }

        // Update quantity in product list
        final productIndex = productPageKey.currentState?.products.indexWhere((p) => p['id'] == productId) ?? -1;
        if (productIndex >= 0) {
          final originalQty = productPageKey.currentState?.originalQuantities[productId] ?? 0;
          final newQtyAvailable = originalQty - newQty;
          productPageKey.currentState?.setState(() {
            productPageKey.currentState?.products[productIndex]['qty_available'] = newQtyAvailable >= 0 ? newQtyAvailable : 0;
          });
        }
      }
    print('shopcode: ${widget.shopCode}');
      print("🛒 Current cart: ${jsonEncode(cart)}");
    });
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
  }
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
    builder: (_) => CartPage(
       discountApplied: _isDiscountApplied, 
      minAmountForDiscount: _minAmountForDiscount,
   discountPercent: _discountPercent,
      shopSessionId: widget.shopSessionId ?? '',
      shopCode: widget.shopCode ?? '',
      productId: widget.productId ?? 0,
      posId: widget.posId,
      shopOwnerId: widget.shopOwnerId,
      sessionState: widget.sessionState,
      posConfig: widget.posConfig,
      cart: cart,
      customerName: selectedCustomer?['name'],
      customerId: selectedCustomer?['id'],
      onCartChanged: (updatedCart) {
        setState(() {
          cart.clear();
          cart.addAll(updatedCart);
          addedProductIds.clear();
          addedProductIds.addAll(updatedCart.map((item) => item['id'] as int));
        });

        // Update product quantities in productpage
        if (productPageKey.currentState != null) {
          final state = productPageKey.currentState!;
          for (var product in state.products) {
            final productId = product['id'];
            final originalQty = state.originalQuantities[productId] ?? 0;
            final cartItem = updatedCart.firstWhere((item) => item['id'] == productId, orElse: () => {});
            final cartQty = cartItem.isNotEmpty ? (cartItem['quantity'] ?? 0) : 0;
            final newQtyAvailable = originalQty - cartQty;
            product['qty_available'] = newQtyAvailable >= 0 ? newQtyAvailable : 0;
          }
          state.setState(() {});
        }
      },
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
  if (productPageKey.currentState != null) {
    final state = productPageKey.currentState!;
    for (var product in state.products) {
      final productId = product['id'];
      final originalQty = state.originalQuantities[productId] ?? 0;
      final cartItem = updatedCart.firstWhere((item) => item['id'] == productId, orElse: () => {});
      final cartQty = cartItem.isNotEmpty ? (cartItem['quantity'] ?? 0) : 0;
      final newQtyAvailable = originalQty - cartQty;
      product['qty_available'] = newQtyAvailable >= 0 ? newQtyAvailable : 0;
    }
    state.setState(() {});
  }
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
          posId: widget.posId,
          sessionState: widget.sessionState,
          cart: cart, // Pass the current cart to CartPage
          posConfig: widget.posConfig,
        ),
      ),
    );

    // If a non-null result is received, update the cart and the addedProductIds set
    if (updatedCart != null && updatedCart is List<Map<String, dynamic>>) {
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
          final cartItem = updatedCart.firstWhere((item) => item['id'] == productId, orElse: () => {});
          final cartQty = cartItem.isNotEmpty ? (cartItem['quantity'] ?? 0) : 0;
          final newQtyAvailable = originalQty - cartQty;
          product['qty_available'] = newQtyAvailable >= 0 ? newQtyAvailable : 0;
        }
        state.setState(() {});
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

            // --- RIGHT: Cart + More ---
            Row(
              children: [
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
                                posId: widget.posId,
                                sessionState: widget.sessionState,
                                cart: cart,
                                posConfig: widget.posConfig,
                              ),
                            ),
                          );
                          if (updatedCart != null &&
                              updatedCart is List<Map<String, dynamic>>) {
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
                                final cartItem = updatedCart.firstWhere((item) => item['id'] == productId, orElse: () => {});
                                final cartQty = cartItem.isNotEmpty ? (cartItem['quantity'] ?? 0) : 0;
                                final newQtyAvailable = originalQty - cartQty;
                                product['qty_available'] = newQtyAvailable >= 0 ? newQtyAvailable : 0;
                              }
                              state.setState(() {});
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

                // More Options
                PopupMenuButton<String>(
                  icon: const Icon(Icons.more_vert, color: Colors.white),
                  onSelected: (value) async {
                    if (value == 'close') {
                      final result = await showDialog<bool>(
                        context: context,
                        builder: (context) => CloseSessionDialog(
                          shop_owner_name: widget.posConfig['shop_owner_name'] ?? '',
                          sessionId: widget.posConfig['session_id'] ?? '',
                          posId: widget.posId,
                          sessionState: widget.sessionState,
                        ),
                      );

                      if (result == true) {
                        Navigator.pushReplacement(
                          context,
                          MaterialPageRoute(
                              builder: (context) => const POSConfigPage()),
                        );
                      }
                    } else if (value == 'set_local_price') {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (context) =>
                              LocalShopPricePage(posId: widget.posId),
                        ),
                      );
                    }
                  },
                  itemBuilder: (context) => const [
                    PopupMenuItem(
                      value: 'close',
                      child: Text('Close Session'),
                    ),
                    PopupMenuItem(
                      value: 'set_local_price',
                      child: Text('Set Local Price'),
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
      posConfig: widget.posConfig,
      posId: widget.posId,
       sessionState: widget.sessionState,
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
  posId: widget.posId,
  sessionState: widget.sessionState,
  posConfig: widget.posConfig,
  cart: cart,
  customerName: selectedCustomer?['name'],
  customerId: selectedCustomer?['id'],
 onCartChanged: (updatedCart) {
    setState(() {
      cart.clear();
      cart.addAll(updatedCart);
      addedProductIds.clear();
      addedProductIds.addAll(updatedCart.map((item) => item['id'] as int));
    });
  },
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