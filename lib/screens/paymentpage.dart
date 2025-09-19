import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:hive/hive.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'package:rcspos/components/snackbar_helper.dart';
import 'package:rcspos/localdb/orders_sqlite_helper.dart';
import 'package:rcspos/localdb/posconfigsqlitehelper.dart';
import 'package:rcspos/localdb/product_sqlite_helper.dart';
import 'package:rcspos/localdb/HeldOrderSQLiteHelper.dart';
import 'package:rcspos/localdb/purchaseDbHelper.dart';
import 'package:rcspos/localdb/customersqlitehelper.dart';
import 'package:rcspos/models/customer_model.dart';
import 'package:rcspos/screens/home.dart';
import 'package:rcspos/screens/invoicepage.dart';
import 'package:rcspos/screens/payment_option_tile.dart';
import 'package:rcspos/screens/holdlistpage.dart';
import 'package:rcspos/services/payment_service.dart';
import 'package:rcspos/utils/razorpay_web_launcher.dart';
import 'package:rcspos/screens/cartpage.dart' as cartpage;
import 'package:rcspos/utils/urls.dart';

class PaymentPage extends StatefulWidget {
  final int productId;
  final double totalAmount;
  final bool sessionState;
  final String shopSessionId;
  final int? customerId;
  final int posId;
  final String shopCode;
  final String? customerName;
  final String? customerPhone;
  final double? totalGst;
  final Map<String, dynamic> posConfig;
  final List<Map<String, dynamic>> cart;
  final double? sgstAmount;
  final double? cgstAmount;
  final double? totalTaxAmount;
  final String? shopOwnerId;
  final double subtotal;
  final Map<String, dynamic>? heldOrder; // New parameter for held order

  const PaymentPage({
    Key? key,
    required this.posId,
    this.shopOwnerId,
    required this.shopCode,
    required this.customerId,
    required this.subtotal,
    required this.productId,
    required this.sessionState,
    required this.totalAmount,
    required this.cart,
    this.totalGst,
    required this.shopSessionId,
    required this.posConfig,
    this.customerName,
    this.customerPhone,
    this.sgstAmount,
    this.cgstAmount,
    this.totalTaxAmount,
    this.heldOrder,
  }) : super(key: key);

  @override
  State<PaymentPage> createState() => _PaymentPageState();
}

class _PaymentPageState extends State<PaymentPage> {
  final paymentService = PaymentService();

  // Current state values, initialized from widget or held order
  late List<Map<String, dynamic>> currentCart;
  late String? currentCustomerName;
  late String? currentCustomerPhone;
  late double currentSubtotal;
  late double? currentTotalGst;
  late double currentTotalAmount;
  late double? currentSgstAmount;
  late double? currentCgstAmount;
  late double? currentTotalTaxAmount;
  late Map<String, dynamic> currentPosConfig;
  late String? currentShopOwnerId;
  late int currentPosId;
  late String currentShopCode;
  late String currentShopSessionId;
  late bool currentSessionState;
  late int? currentCustomerId;
  String? holdId; // For held order deletion after payment

  double cashAmount = 0.0;
  double bankAmount = 0.0;
  double cardAmount = 0.0;
  double customerAccountAmount = 0.0;

  List<Map<String, dynamic>> paymentOptions = [];
  bool isCashChecked = false;
  bool isBankChecked = false;
  bool isCardChecked = false;
  Map<String, dynamic>? selectedPaymentOption;
  String backgroundTaskName = "paymentMethodBackgroundSync";

  double get returnAmount => totalPaid - currentTotalAmount;

  bool get isPaymentReady {
    if (selectedPaymentOption == null && !isCardChecked) return false;
    return totalPaid >= currentTotalAmount;
  }

  Map<String, double> paidAmounts = {
    'Cash': 0.0,
    'Bank': 0.0,
    'Card': 0.0,
    'Customer Account': 0.0,
  };

  Timer? _syncTimer;

  @override
  void initState() {
    super.initState();
    paymentService.initLocalDB();
    _loadPaymentOptions();

    // Initialize current state from widget
    currentCart = List.from(widget.cart);
    currentCustomerName = widget.customerName;
    currentCustomerPhone = widget.customerPhone;
    currentSubtotal = widget.subtotal;
    currentTotalGst = widget.totalGst;
    currentTotalAmount = widget.totalAmount;
    currentSgstAmount = widget.sgstAmount;
    currentCgstAmount = widget.cgstAmount;
    currentTotalTaxAmount = widget.totalTaxAmount;
    currentPosConfig = Map.from(widget.posConfig);
    currentShopOwnerId = widget.shopOwnerId;
    currentPosId = widget.posId;
    currentShopCode = widget.shopCode;
    currentShopSessionId = widget.shopSessionId;
    currentSessionState = widget.sessionState;
    currentCustomerId = widget.customerId;

    // Preload data if held order is provided
    if (widget.heldOrder != null) {
      _preloadHeldOrder();
    }
    }

  void _preloadHeldOrder() {
    final held = widget.heldOrder!;
    holdId = held['hold_id'] as String?; // Set holdId for deletion after payment
    print("Preloading held order with holdId: $holdId");
    setState(() {
      // Preload cart
      if (held['cart'] != null && held['cart'] is List) {
        final List<dynamic> cartList = held['cart'];
        currentCart = cartList.cast<Map<String, dynamic>>();
      }
      // Preload customer info
      currentCustomerName = held['customer_name'] as String?;
      currentCustomerPhone = held['customer_phone'] as String?;

      // Fix: If customerName or customerPhone is null or empty, try to get from heldOrder customer object
      if ((currentCustomerName == null || currentCustomerName!.isEmpty || currentCustomerName == 'Guest') && held['customer'] != null) {
        final customer = held['customer'];
        if (customer is Map<String, dynamic>) {
          currentCustomerName = customer['name'] as String? ?? currentCustomerName;
          currentCustomerPhone = customer['phone'] as String? ?? currentCustomerPhone;
        }
      }

      // Preload amounts with fallback calculation if zero
      currentSubtotal = (held['subtotal'] as num?)?.toDouble() ?? 0.0;
      if (currentSubtotal == 0.0 && currentCart.isNotEmpty) {
        currentSubtotal = currentCart.fold(0.0, (sum, item) => sum + ((item['list_price'] ?? 0) * (item['quantity'] ?? 0)));
      }
      currentTotalGst = (held['total_gst'] as num?)?.toDouble();
      if ((currentTotalGst ?? 0.0) == 0.0 && currentSubtotal > 0) {
        currentTotalGst = currentSubtotal * 0.15; // Assuming 15% GST if not provided
      }
      currentTotalAmount = (held['total_amount'] as num?)?.toDouble() ?? 0.0;
      if (currentTotalAmount == 0.0 && currentSubtotal > 0 && currentTotalGst != null) {
        currentTotalAmount = currentSubtotal + currentTotalGst!;
      }
      currentSgstAmount = (held['sgst_amount'] as num?)?.toDouble();
      currentCgstAmount = (held['cgst_amount'] as num?)?.toDouble();
      currentTotalTaxAmount = (held['total_tax_amount'] as num?)?.toDouble();
      // Preload POS config - keep widget.posConfig if held doesn't have it
      if (held['pos_config'] != null && held['pos_config'] is Map<String, dynamic>) {
        currentPosConfig = Map<String, dynamic>.from(held['pos_config']);
      } // else keep currentPosConfig from widget
      // Preload other fields - use current session values for posId and shopOwnerId to match normal order behavior
      // For customerId, use held order's if available, else current session's
      currentShopOwnerId = widget.shopOwnerId;
      currentPosId = widget.posId;
      currentShopCode = held['shop_code'] as String? ?? '';
      currentShopSessionId = held['shop_session_id'] as String? ?? '';
      currentSessionState = held['session_state'] as bool? ?? false;
      currentCustomerId = held['customer_id'] as int? ?? widget.customerId;
    });
  }

 void _loadPaymentOptions() async {
  final options = await paymentService.fetchPaymentOptions(widget.posId);
  setState(() {
    paymentOptions = options;
  });
}


  @override
  void dispose() {
    _syncTimer?.cancel();
    super.dispose();
  }

Future<bool> isOnline() async {
  var connectivityResult = await Connectivity().checkConnectivity();
  return connectivityResult != ConnectivityResult.none;
}
  Future<int> getLastOrderNumber() async {
    final box = await Hive.openBox('order_data');
    return box.get('last_order_number', defaultValue: 0) as int;
  }

  Future<void> setLastOrderNumber(int number) async {
    final box = await Hive.openBox('order_data');
    await box.put('last_order_number', number);
  }

  String getOrderSequenceNumber(String orderId) {
    final parts = orderId.split('_');
    if (parts.isEmpty) return '0';
    final lastPart = parts.last.replaceFirst(RegExp(r'^0+'), '');
    return lastPart.isEmpty ? '0' : lastPart;
  }

  Future<String> generateNextOrderId() async {
    int lastNumber = await getLastOrderNumber();
    int newNumber = lastNumber + 1;
    final year = DateFormat('yyyy').format(DateTime.now());
    final sequenceStr = newNumber.toString().padLeft(8, '0');
    final orderId = '${widget.shopCode}_${year}_$sequenceStr';
    await setLastOrderNumber(newNumber);
    return orderId;
  }

  void _onPaymentChanged(String method, double amount) {
    setState(() {
      paidAmounts[method] = amount;
      switch (method.toLowerCase()) {
        case 'cash':
          cashAmount = amount;
          break;
        case 'bank':
          bankAmount = amount;
          break;
        case 'card':
          cardAmount = amount;
          break;
        case 'customer account':
          customerAccountAmount = amount;
          break;
      }
    });
  }

  double get totalPaid => paidAmounts.values.fold(0.0, (a, b) => a + b) + cardAmount;

  void _onCheckboxChanged(String method, bool checked, Map<String, dynamic>? option) {
    setState(() {
      if (checked) {
        selectedPaymentOption = option;
        cashAmount = 0.0;
        bankAmount = 0.0;
        cardAmount = 0.0;
        customerAccountAmount = 0.0;
        isCardChecked = false;
        _onPaymentChanged(method, widget.totalAmount);
      } else if (selectedPaymentOption?['name'] == method) {
        selectedPaymentOption = null;
      }
    });
  }


Future<Map<int, List<String>>> fetchProductLotMap() async {
  final box = await Hive.openBox('login');
  final rawSession = box.get('session_id');

  if (rawSession == null) {
    debugPrint('⚠️ Session not found. Sync with server aborted.');
    return {};
  }

  final sessionId = rawSession.contains('session_id=')
      ? rawSession
      : 'session_id=$rawSession';

  try {
    final response = await http.get(
      Uri.parse("$baseurl/api/stock.lot?query={product_id,name}"),
      headers: {
        HttpHeaders.cookieHeader: sessionId,
        HttpHeaders.contentTypeHeader: 'application/json',
      },
    ).timeout(const Duration(seconds: 15));

    if (response.statusCode == 200) {
      final data = json.decode(response.body);

      if (data is! Map || !data.containsKey('result')) {
        throw Exception("Invalid API response structure");
      }

      final List result = data['result'];
      Map<int, List<String>> lotMap = {};

      for (var lot in result) {
        int? productId = lot['product_id'];
        String? name = lot['name'];

        if (productId != null && name != null) {
          lotMap.putIfAbsent(productId, () => []);
          if (!lotMap[productId]!.contains(name)) {
            lotMap[productId]!.add(name);
          }
        }
      }

      debugPrint("✅ Lot Map fetched: $lotMap");
      return lotMap;
    } else {
      throw Exception("Server returned ${response.statusCode}: ${response.reasonPhrase}");
    }
  } catch (e, stackTrace) {
    debugPrint("❌ Error fetching lot numbers: $e");
    debugPrint(stackTrace.toString());
    return {};
  }
}

//orders posted in the server
Future<bool> postOrderToServer(Map<String, dynamic> order) async {
  final subtotal = currentCart.fold(0.0, (sum, item) => sum + (item['list_price'] * item['quantity']));
  final url = '$baseurl/web/dataset/call_kw/pos.order/create_from_ui';

  try {
    final box = await Hive.openBox('login');
    final rawSession = box.get('session_id');

    if (rawSession == null || (rawSession as String).trim().isEmpty) {
      debugPrint("No session ID available for posting order.");
      return false;
    }

    final sessionId = (rawSession as String).startsWith('session_id=')
        ? rawSession
        : 'session_id=${rawSession.toString()}';

    // Get remote_id for customer if available
    int? partnerId = currentCustomerId;
    if (partnerId != null) {
      final customerDb = Customersqlitehelper.instance;
      await customerDb.init();
      final customers = await customerDb.getAllCustomers();
      Customer? customer;
      try {
        customer = customers.firstWhere((c) => c.remoteId == partnerId || c.id == partnerId);
      } catch (e) {
        customer = null;
      }
      if (customer != null && customer.remoteId != null) {
        partnerId = customer.remoteId;
      }
    }

    final lotNumberMap = await fetchProductLotMap();
    final orderId = await generateNextOrderId();
    final sequenceNumber = getOrderSequenceNumber(orderId);

    final odooOrder = {
      "jsonrpc": "2.0",
      "method": "call",
      "params": {
        "model": "pos.order",
        "method": "create_from_ui",
        "args": [
          [
            {
              "to_invoice": true,
              "create_picking": true,
              "data": {
                "name": orderId,
                "uid": "abc123xyz",
                "amount_total": double.parse((subtotal + (currentTotalGst ?? 0)).toStringAsFixed(2)),
                "amount_tax": double.parse((currentTotalGst ?? 0).toStringAsFixed(2)),
                "amount_paid": double.parse((subtotal + (currentTotalGst ?? 0)).toStringAsFixed(2)),
                "amount_return": 0.0,
                "sequence_number": sequenceNumber,
                "date_order": DateFormat('yyyy-MM-dd HH:mm:ss').format(DateTime.now()),
                "statement_ids": [
                  [0, 0, {
                    "journal_id": (selectedPaymentOption?['journal_id'] is int)
                        ? selectedPaymentOption!['journal_id'] as int
                        : 0,
                    "amount": double.parse((subtotal + (currentTotalGst ?? 0)).toStringAsFixed(2)),
                    "payment_method_id": (selectedPaymentOption?['id'] is int)
                        ? selectedPaymentOption!['id'] as int
                        : 0,
                    "name": DateFormat('yyyy-MM-dd HH:mm:ss').format(DateTime.now()),
                  }]
                ],
                "partner_id": partnerId ?? 0,
                "pos_shop_id": currentPosId,
                "pricelist_id": 1,
                "user_id": currentShopOwnerId,
                "company_id": 1,
                "fiscal_position_id": null,
                "location_id": 8,
                "picking_type_id": 11,
                "lines": order['items']?.map((item) {
                  List<String>? lots = lotNumberMap[item['product_id']];
                  String? selectedLot;
                  if (lots != null && lots.isNotEmpty) {
                    selectedLot = lots.first;
                  }
                  return [
                    0,
                    0,
                    {
                      "product_id": item['product_id'],
                      "full_product_name": item['product_name'] ?? "Product",
                      "qty": item['quantity']?.toDouble() ?? 1,
                      "price_unit": item['unit_price']?.toDouble() ?? 0.0,
                      "discount": 0,
                      "price_subtotal": item['item_total']?.toDouble() ?? 0.0,
                      "price_subtotal_incl": item['item_total']?.toDouble() ?? 0.0,
                      "pack_lot_ids": (selectedLot != null && selectedLot.isNotEmpty)
                          ? [[0, 0, {"lot_name": selectedLot}]]
                          : []
                    }
                  ];
                }).toList() ?? []
              }
            }
          ]
        ],
        "kwargs": {
          "context": {
            "confirm_order": true,
            "allow_stock_update": true,
            "disable_cancel_done": true
          }
        }
      },
      "id": 1
    };

    print('Odoo Order Payload: ${jsonEncode(odooOrder)}');

    final response = await http.post(
      Uri.parse(url),
      headers: {
        'Content-Type': 'application/json',
        'Accept': 'application/json',
        HttpHeaders.cookieHeader: sessionId,
      },
      body: jsonEncode(odooOrder),
    );

    if (response.statusCode == 200) {
      final responseData = jsonDecode(response.body);
      if (responseData['result'] != null) {
        print('✅ Order posted successfully: ${response.body}');
        return true;
      } else if (responseData['error'] != null) {
        print('❌ Odoo Error: ${responseData['error']}');
        return false;
      }
      return true;
    } else {
      print('❌ HTTP Error ${response.statusCode}: ${response.body}');
      return false;
    }
  } catch (e) {
    print('❌ Exception posting order: $e');
    return false;
  }
}


//orders stored in the local
  Future<void> storeOrderLocally(Map<String, dynamic> order, {bool synced = false}) async {
    final db = PurchaseDBHelper();

    // Fix: If customer_name is 'Guest' or empty, try to get from nested customer object
    String customerName = order['customer_name'] ?? '';
    String customerPhone = order['customer_phone'] ?? '';
    if ((customerName.isEmpty || customerName == 'Guest') && order['customer'] != null) {
      final customer = order['customer'];
      if (customer is Map<String, dynamic>) {
        customerName = customer['name'] ?? customerName;
        customerPhone = customer['phone'] ?? customerPhone;
      }
    }

    final purchaseData = {
      'purchase_id': 'PUR-${DateTime.now().millisecondsSinceEpoch}',
      'purchase_date': DateFormat('yyyy-MM-dd HH:mm:ss').format(DateTime.now()),
      'order_id': order['order_id'] as String,
      'supplier_name': customerName,
      'supplier_phone': customerPhone,
      'total_amount': (order['total'] as num?)?.toDouble() ?? 0.0,
      'total_items_qty': order['items']?.length ?? 0,
      'sgst_amount': (order['sgst_amount'] as num?)?.toDouble() ?? 0.0,
      'cgst_amount': (order['cgst_amount'] as num?)?.toDouble() ?? 0.0,
      'total_tax_amount': (order['total_tax_amount'] as num?)?.toDouble() ?? 0.0,
      'status': synced ? 'synced' : 'pending',
      'pos_config_name': order['pos_config_name'] ?? '',
      'pos_config_address': order['pos_config_address'] ?? '',
      'pos_config_phone': order['pos_config_phone'] ?? '',
      'recorded_by': order['recorded_by'] ?? '',
      'payment_method': order['payment_method'] ?? 'Cash',
      'discount_amount': (order['discount_amount'] as num?)?.toDouble() ?? 0.0,
      'notes': 'Order completed via POS',
    };

    final items = (order['items'] as List<dynamic>?)?.map((item) => {
      'product_id': item['product_id'] as int?,
      'product_name': item['product_name'],
      'quantity': item['quantity'] as int,
      'price_per_unit': (item['unit_price'] as num?)?.toDouble() ?? 0.0,
      'item_total': (item['item_total'] as num?)?.toDouble() ?? 0.0,
    }).toList() ?? [];

    await db.insertPurchase(purchaseData, items);
  }


void _handlePayment() async {
  await OrderSQLiteHelper().init();
  final orderId = await generateNextOrderId();
  final sequenceNumber = getOrderSequenceNumber(orderId);
  double paidAmountCombined = cashAmount + bankAmount + cardAmount + customerAccountAmount;

  final config = await posConfigSQLiteHelper.instance.getConfigById(currentPosId);
  final sessionId = config?['session_id'] ?? '';

  // Fetch customer details if customerId is set
  if (currentCustomerId != null) {
    final customerDb = Customersqlitehelper.instance;
    await customerDb.init();
    final customers = await customerDb.getAllCustomers();
    Customer? customer;
    try {
      customer = customers.firstWhere((c) => c.remoteId == currentCustomerId || c.id == currentCustomerId);
    } catch (e) {
      customer = null;
    }
    if (customer != null) {
      currentCustomerName = customer.name;
      currentCustomerPhone = customer.phone;
    }
  }

  // Calculate amounts
  final subtotal = currentCart.fold(0.0, (sum, item) => sum + (item['list_price'] * item['quantity']));
  final sgstRate = 0.05;
  final cgstRate = 0.05;
  final sgstAmount = subtotal * sgstRate;
  final cgstAmount = subtotal * cgstRate;
  final totalTaxAmount = sgstAmount + cgstAmount;
  final total = subtotal + totalTaxAmount;

  // Create order data for server and local storage
  final orderData = {
    "order_id": orderId,
    "customer_name": currentCustomerName ?? 'Guest',
    "customer_phone": currentCustomerPhone ?? '',
    "total": total,
    "sgst_amount": sgstAmount,
    "cgst_amount": cgstAmount,
    "total_tax_amount": totalTaxAmount,
    "payment_method": _getSelectedPaymentMethod(),
    "paid_cash": cashAmount,
    "paid_card": cardAmount,
    "paid_bank": bankAmount,
    "items": currentCart.map((item) => {
      "product_id": item["id"],
      "product_name": item["display_name"],
      "quantity": item["quantity"],
      "unit_price": item["list_price"],
      "item_total": (item["list_price"] ?? 0.0) * (item["quantity"] ?? 0),
    }).toList(),
    "pos_config_name": currentPosConfig['name'] ?? '',
    "pos_config_address": currentPosConfig['shop_addrs'] ?? '',
    "pos_config_phone": currentPosConfig['shop_phone_no'] ?? '',
    "recorded_by": currentShopOwnerId ?? 'Unknown'
  };

  print("Payment Method: ${_getSelectedPaymentMethod()}");
  print("Cash Paid: $cashAmount");
  print("Bank Paid: $bankAmount");
  print("Card Paid: $cardAmount");
  print("Customer Account Paid: $customerAccountAmount");

  // Check online status and post to server
  final online = await isOnline();
  bool posted = false;
  if (online) {
    posted = await postOrderToServer(orderData);
  }

  // Store locally regardless of online status
  await storeOrderLocally(orderData, synced: posted);
  
  const JsonEncoder encoder = JsonEncoder.withIndent('  ');
  print(encoder.convert(orderData));

  // Delete held order if this was a held order payment
  if (posted && holdId != null) {
    try {
      final heldOrderHelper = HeldOrderSQLiteHelper.instance;
      await heldOrderHelper.init();
      await heldOrderHelper.deleteHeldOrder(holdId!);
      print("Held order $holdId deleted after order placement.");
    } catch (e) {
      print("Error deleting held order $holdId: $e");
    }
  }

  // Insert order into local orders table
  await OrderSQLiteHelper().insertOrderFromFields(
    orderId: orderId,
    total: currentTotalAmount - (currentTotalGst ?? 0.0),
    tax: currentTotalGst ?? 0.0,
    customerName: currentCustomerName ?? 'Guest',
    customerPhone: currentCustomerPhone ?? '',
    paymentMethod: _getSelectedPaymentMethod(),
    paidAmount: paidAmountCombined,
    changeAmount: returnAmount > 0 ? returnAmount : 0.0,
    discount: 0.0,
    date: DateTime.now().toIso8601String(),
    sessionId: sessionId,
  );

  // Notify listeners or refresh UI after inserting order
  if (mounted) {
    setState(() {
      // Trigger UI refresh if needed
    });
  }

  // Reduce stock locally after order placement
  final productHelper = ProductSQLiteHelper();
  await productHelper.init();
  for (var item in currentCart) {
    final productId = item['id'] as int;
    final quantity = (item['quantity'] as num).toDouble();
    await productHelper.reduceStock(productId, quantity);
  }
  productHelper.close();

  // Delete held order if payment was for a held order
  if (holdId != null) {
    final heldOrderHelper = HeldOrderSQLiteHelper.instance;
    await heldOrderHelper.init();
    heldOrderHelper.deleteHeldOrder(holdId!);
  }

  // Show success message
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(
        posted
            ? "✅ Order posted to server and saved locally"
            : "📴 Offline: Order saved locally",
      ),
    ),
  );

  await showDialog(
    context: context,
    barrierDismissible: false,
    builder: (BuildContext dialogContext) {
      return AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        contentPadding: const EdgeInsets.all(24),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Image.asset(
              'assets/paymentsuccesslogo.gif',
              width: 120,
              height: 120,
              fit: BoxFit.contain,
            ),
            const SizedBox(height: 16),
            const Text(
              'Payment Successful!',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: Color.fromARGB(255, 0, 150, 12),
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Your order has been successfully posted to server and saved locally.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 14),
            ),
          ],
        ),
        actionsAlignment: MainAxisAlignment.center,
        actions: [
          ElevatedButton.icon(
            onPressed: () {
              Navigator.of(dialogContext).pop();
              // Navigate to InvoicePage
              Navigator.of(context).pushReplacement(
                MaterialPageRoute(
                  builder: (context) => InvoicePage(
                    total: currentTotalAmount,
                    totalTaxAmount: currentTotalTaxAmount ?? 0.0,
                    shopSessionId: currentShopSessionId,
                    productId: widget.productId,
                    shopOwnerId: currentShopOwnerId,
                    posId: currentPosId,
                    sessionState: currentSessionState,
                    orderId: orderId,
                    sequenceNumber: sequenceNumber,
                    totalGst: currentTotalGst ?? 0.0,
                    paymentOptionId: (selectedPaymentOption?['id'] is int)
                        ? selectedPaymentOption!['id'] as int
                        : 0,
                    journalId: (selectedPaymentOption?['journal_id'] is int)
                        ? selectedPaymentOption!['journal_id'] as int
                        : 0,
                    customerId: currentCustomerId ?? 0,
                    customerName: currentCustomerName ?? 'Guest',
                    customerPhone: currentCustomerPhone ?? '',
                    paymentMode: _getSelectedPaymentMethod(),
                    paidCash: cashAmount,
                    paidBank: bankAmount,
                    paidCard: cardAmount,
                    paidCustomerAccount: customerAccountAmount,
                    cart: currentCart,
                    posConfig: currentPosConfig,
                    sgstAmount: sgstAmount,
                    cgstAmount: cgstAmount,
                    holdId: holdId,
                  ),
                ),
              );
            },
            icon: const Icon(Icons.receipt_long),
            label: const Text('View Invoice'),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.teal,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
        ],
      );
    },
  );
}

void _onHoldPressed() async {
 if (currentCart == null || currentCart.isEmpty) {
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

  // Save current order details to local storage (HeldOrderSQLiteHelper)
  final heldOrderHelper = HeldOrderSQLiteHelper.instance;
  await heldOrderHelper.init();

  final holdId = DateTime.now().millisecondsSinceEpoch.toString();

  await heldOrderHelper.saveHeldOrder(
    holdId: holdId,
    customerId: currentCustomerId,
    customerName: currentCustomerName ?? 'Guest',
    customerPhone: currentCustomerPhone ?? '',
    totalAmount: currentTotalAmount,
    cart: currentCart,
  );

  // Clear current payment selections and input fields (reset state)
  setState(() {
    currentCart = [];
    currentCustomerName = null;
    currentCustomerPhone = null;
    currentSubtotal = 0.0;
    currentTotalGst = 0.0;
    currentTotalAmount = 0.0;
    currentSgstAmount = 0.0;
    currentCgstAmount = 0.0;
    currentTotalTaxAmount = 0.0;
    currentPosConfig = {};
    currentShopOwnerId = null;
    currentPosId = 0;
    currentShopCode = '';
    currentShopSessionId = '';
    currentSessionState = false;
    currentCustomerId = null;

    cashAmount = 0.0;
    bankAmount = 0.0;
    cardAmount = 0.0;
    customerAccountAmount = 0.0;
    isCashChecked = false;
    isBankChecked = false;
    isCardChecked = false;
    selectedPaymentOption = null;
  });
  _loadPaymentOptions();

 showCustomSnackBar(
  context: context,
  title: '',
  message: 'Order placed on hold',
  type: SnackBarType.success,
  icon: Icons.check_circle,
);


  // Pop back to CartPage with empty cart to refresh cart and product page
  Navigator.of(context).pop([]);

  setState(() {
    currentCart = [];
    currentCustomerName = null;
    currentCustomerPhone = null;
    currentSubtotal = 0.0;
    currentTotalGst = 0.0;
    currentTotalAmount = 0.0;
    currentSgstAmount = 0.0;
    currentCgstAmount = 0.0;
    currentTotalTaxAmount = 0.0;
    currentPosConfig = {};
    currentShopOwnerId = null;
    currentPosId = 0;
    currentShopCode = '';
    currentShopSessionId = '';
    currentSessionState = false;
    currentCustomerId = null;

    cashAmount = 0.0;
    bankAmount = 0.0;
    cardAmount = 0.0;
    customerAccountAmount = 0.0;
    isCashChecked = false;
    isBankChecked = false;
    isCardChecked = false;
    selectedPaymentOption = null;
  });

  // Navigate back to HomePage
  // Removed pushAndRemoveUntil to avoid clearing navigation stack
  // Instead, just pop back to previous page
  // if (mounted) {
  // Navigator.of(context).pushAndRemoveUntil(
  // MaterialPageRoute(builder: (context) => HomePage()),
  // (route) => false,
  // );
  // }

  // Optionally, reload payment options if needed here
  _loadPaymentOptions();
}

void _onHeldOrdersPressed() {
  Navigator.of(context).push(
    MaterialPageRoute(builder: (context) => const HoldListPage()),
  );
}

  String _getSelectedPaymentMethod() {
    if (isCardChecked) return 'Card Payment';
    return selectedPaymentOption?['name'] ?? 'Unknown';
  }

  void _startRazorpayPayment() {
    launchRazorpayCheckout(
      amount: widget.totalAmount,
      key: widget.posConfig['razorpay_api_key'] ?? 'rzp_test_AqRRFQaXY603FG',
      name: widget.customerName ?? 'Guest',
      phone: widget.customerPhone ?? '',
      email: '', 
    );

    Future.delayed(const Duration(seconds: 2), () {
      setState(() {
        isCardChecked = true;
        isCashChecked = false;
        isBankChecked = false;
        cashAmount = 0.0;       
        bankAmount = 0.0;
        cardAmount = widget.totalAmount;  
      });
      _handlePayment();
    });
  }

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.of(context).size.width;
    final screenHeight = MediaQuery.of(context).size.height;
    final isTablet = screenWidth > 900;
    final isMobile = screenWidth < 900;
    
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: _buildAppBar(context, isMobile),
      body: isMobile ? _buildMobileLayout() : _buildDesktopLayout(isTablet),
    );
  }

PreferredSizeWidget _buildAppBar(BuildContext context, bool isMobile) {
  return AppBar(
    title: Text(
      'Payment',
      style: TextStyle(
        color: Colors.white,
        fontSize: isMobile ? 18 : 20,
        fontWeight: FontWeight.w600,
      ),
    ),
    backgroundColor: Colors.transparent,
    elevation: 0,
    leading: IconButton(
      icon: const Icon(Icons.arrow_back, color: Colors.white),
      onPressed: () =>  Navigator.of(context).pop(
  MaterialPageRoute(builder: (context) => HomePage()))
    ),
    actions: [
      IconButton(
        icon: const Icon(Icons.close, color: Colors.white),
        onPressed: () => Navigator.of(context).pop(
  MaterialPageRoute(builder: (context) => HomePage())),
      ),
      const SizedBox(width: 10),
    ],
    flexibleSpace: Container(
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
    ),
  );
}

  Widget _buildMobileLayout() {
    return Column(
      children: [
        // Order Summary Card (Collapsible)
        _buildMobileOrderSummary(),
        
        // Payment Section (Main content)
        Expanded(
          child: SingleChildScrollView(
            child: Column(
              children: [
                _buildMobilePaymentSection(),
                _buildMobileCustomerInfo(),
                _buildMobilePaymentSummary(),
              ],
            ),
          ),
        ),
        
        // Bottom Payment Bar
        _buildMobileBottomBar(),
      ],
    );
  }

  Widget _buildDesktopLayout(bool isTablet) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          flex: 3,
          child: _buildOrderSummaryCard(isTablet),
        ),
        Expanded(
          flex: 2,
          child: _buildPaymentCard(isTablet),
        ),
      ],
    );
  }

  Widget _buildMobileOrderSummary() {
    return Container(
      margin: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.08),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: ExpansionTile(
        initiallyExpanded: false,
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(5),
              decoration: BoxDecoration(
                color: const Color(0xFF3B82F6).withOpacity(0.1),
                borderRadius: BorderRadius.circular(6),
              ),
              child: const Icon(
                Icons.receipt_long,
                color: Color(0xFF3B82F6),
                size: 18,
              ),
            ),
            const SizedBox(width: 12),
            const Expanded(
              child: Text(
                "Order Summary",
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF1E293B),
                ),
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              decoration: BoxDecoration(
                color: const Color(0xFF059669),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                '₹${currentTotalAmount.toStringAsFixed(2)}',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
        children: [
          Container(
            constraints: const BoxConstraints(maxHeight: 250),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  ...currentCart.map((item) => _buildMobileCartItem(item)).toList(),
                  const SizedBox(height: 12),
                  _buildMobileTotalsSection(),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMobileCartItem(Map<String, dynamic> item) {
    return Container(
      margin: const EdgeInsets.only(bottom: 5),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item['display_name'] ?? "Unnamed Item",
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF1E293B),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  "Qty: ${item['quantity']} × ₹${item['list_price'].toStringAsFixed(2)}",
                  style: TextStyle(
                    fontSize: 12,
                    color: Colors.grey[600],
                  ),
                ),
              ],
            ),
          ),
          Text(
            "₹${(item['quantity'] * item['list_price']).toStringAsFixed(2)}",
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: Color(0xFF059669),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMobileTotalsSection() {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF1F5F9),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFCBD5E1)),
      ),
      child: Column(
        children: [
          _buildSummaryRow("Subtotal:", "₹${(currentTotalAmount - (currentTotalGst ?? 0)).toStringAsFixed(2)}"),
          const SizedBox(height: 6),
          _buildSummaryRow("Tax:", "₹${(currentTotalGst ?? 0).toStringAsFixed(2)}"),
          const SizedBox(height: 6),
          _buildSummaryRow("Discount:", "₹0.00"),
          const Divider(height: 16),
          _buildSummaryRow("Total:", "₹${currentTotalAmount.toStringAsFixed(2)}", bold: true, large: true),
        ],
      ),
    );
  }

  Widget _buildMobilePaymentSection() {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.08),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: const BoxDecoration(
              color: Color.fromARGB(255, 1, 71, 4),
              borderRadius: BorderRadius.only(
                topLeft: Radius.circular(12),
                topRight: Radius.circular(12),
              ),
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: const Color(0xFF10B981).withOpacity(0.2),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: const Icon(
                    Icons.payment,
                    color: Colors.white,
                    size: 18,
                  ),
                ),
                const SizedBox(width: 12),
                const Text(
                  'Payment Methods',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: Colors.white,
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Dynamic payment options from API
                ...paymentOptions.map((option) {
                  final title = option['name'] ?? 'Unknown';
                  final isSelected = selectedPaymentOption?['name'] == title;
                  
                  return Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    decoration: BoxDecoration(
                      border: Border.all(
                        color: isSelected ? const Color(0xFF3B82F6) : const Color(0xFFE2E8F0),
                        width: isSelected ? 2 : 1,
                      ),
                      borderRadius: BorderRadius.circular(8),
                      color: isSelected ? const Color(0xFF3B82F6).withOpacity(0.05) : null,
                    ),
                    child: PaymentOptionTile(
                      title: title,
                      totalAmount: currentTotalAmount,
                      onAmountChanged: (amount) => _onPaymentChanged(title, amount),
                      onCheckboxChanged: (checked) => _onCheckboxChanged(title, checked, option),
                    ),
                  );
                }).toList(),

                const SizedBox(height: 0),
                
                // Card Payment Option with Razorpay
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    border: Border.all(
                      color: isCardChecked ? const Color(0xFF3B82F6) : const Color(0xFFE2E8F0),
                      width: isCardChecked ? 2 : 1,
                    ),
                    borderRadius: BorderRadius.circular(8),
                    color: isCardChecked ? const Color(0xFF3B82F6).withOpacity(0.05) : null,
                  ),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Checkbox(
                            value: isCardChecked,
                            onChanged: (checked) {
                              setState(() {
                                isCardChecked = checked ?? false;
                              if (checked ?? false) {
                                isCashChecked = false;
                                isBankChecked = false;
                                cashAmount = 0.0;
                                bankAmount = 0.0;
                                cardAmount = currentTotalAmount;
                                selectedPaymentOption = null;
                              } else {
                                cardAmount = 0.0;
                              }
                              });
                            },
                            activeColor: const Color(0xFF3B82F6),
                          ),
                          // const SizedBox(width: 8),
                          // Icon(
                          //   Icons.credit_card,
                          //   color: isCardChecked ? const Color(0xFF3B82F6) : const Color(0xFF64748B),
                          //   size: 18,
                          // ),
                          // const SizedBox(width: 8),
                          const Expanded(
                            child: Text(
                              "Card Payment",
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w500,
                                color: Color(0xFF1E293B),
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (isCardChecked)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: SizedBox(
                            width: double.infinity,
                            child: ElevatedButton.icon(
                              onPressed: _startRazorpayPayment,
                              icon: const Icon(Icons.payment, size: 16),
                              label: const Text("Pay Now"),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF3B82F6),
                                foregroundColor: Colors.white,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                padding: const EdgeInsets.symmetric(vertical: 12),
                                elevation: 0,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMobileCustomerInfo() {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.08),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: const Color(0xFF8B5CF6).withOpacity(0.1),
              borderRadius: BorderRadius.circular(6),
            ),
            child: const Icon(
              Icons.person,
              color: Color(0xFF8B5CF6),
              size: 18,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  currentCustomerName ?? 'Customer',
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF1E293B),
                  ),
                ),
                if (currentCustomerPhone?.isNotEmpty ?? false)
                  Text(
                    currentCustomerPhone!,
                    style: TextStyle(
                      color: Colors.grey[600],
                      fontSize: 12,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMobilePaymentSummary() {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.08),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Payment Summary',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: Color(0xFF374151),
            ),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFF1F5F9),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFCBD5E1)),
            ),
            child: Column(
              children: [
                _buildPaymentDetailRow(
                  'Amount to pay',
                  '₹${currentTotalAmount.toStringAsFixed(2)}',
                ),
                const SizedBox(height: 8),
                _buildPaymentDetailRow(
                  'Amount paid',
                  '₹${totalPaid.toStringAsFixed(2)}',
                  color: const Color(0xFF059669),
                ),
                const SizedBox(height: 8),
                _buildPaymentDetailRow(
                  returnAmount < 0 ? 'Remaining' : 'Return',
                  '₹${returnAmount.abs().toStringAsFixed(2)}',
                  color: returnAmount < 0 ? const Color(0xFFEF4444) : const Color(0xFF3B82F6),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMobileBottomBar() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(
          top: BorderSide(color: Color(0xFFE2E8F0), width: 1),
        ),
      ),
      child: SafeArea(
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Total Amount',
                    style: TextStyle(
                      fontSize: 12,
                      color: Colors.grey[600],
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '₹${currentTotalAmount.toStringAsFixed(2)}',
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF1E293B),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              flex: 3,
              child: ElevatedButton.icon(
                onPressed: isPaymentReady ? _handlePayment : null,
                icon: const Icon(Icons.payment, size: 18),
                label: const Text(
                  'Make Payment',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: isPaymentReady 
                      ? const Color(0xFF059669) 
                      : const Color(0xFFE2E8F0),
                  foregroundColor: isPaymentReady 
                      ? Colors.white 
                      : const Color(0xFF94A3B8),
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                  elevation: isPaymentReady ? 2 : 0,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildOrderSummaryCard(bool isTablet) {
    return Container(
      margin: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.04),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: const BoxDecoration(
              color: Color.fromARGB(255, 81, 136, 238),
              borderRadius: BorderRadius.only(
                topLeft: Radius.circular(16),
                topRight: Radius.circular(16),
              ),
              border: Border(
                bottom: BorderSide(color: Color.fromARGB(255, 36, 128, 247), width: 1),
              ),
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(5),
                  decoration: BoxDecoration(
                    color: const Color(0xFF3B82F6).withOpacity(0.1),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(
                    Icons.receipt_long,
                    color: Color.fromARGB(255, 220, 224, 230),
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                const Text(
                  "Order Summary",
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                    color: Color.fromARGB(255, 240, 242, 245),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(10),
              child: Column(
                children: [
                  ...currentCart.map((item) {
                    return Container(
                      margin: const EdgeInsets.only(bottom: 5),
                      padding: const EdgeInsets.all(5),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: const Color(0xFFE2E8F0),
                          width: 1,
                        ),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  item['display_name'] ?? "Unnamed Item",
                                  style: const TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                    color: Color(0xFF1E293B),
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  "Qty: ${item['quantity']} × ₹${item['list_price'].toStringAsFixed(2)}",
                                  style: TextStyle(
                                    fontSize: 14,
                                    color: Colors.grey[600],
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Text(
                            "₹${(item['quantity'] * item['list_price']).toStringAsFixed(2)}",
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF059669),
                            ),
                          ),
                        ],
                      ),
                    );
                  }).toList(),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(12.0),
            child: Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: const Color(0xFFF1F5F9),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: const Color(0xFFCBD5E1),
                  width: 1,
                ),
              ),
              child: Column(
                children: [
                  _buildSummaryRow(
                    "Subtotal:",
                    "₹${(currentTotalAmount - (currentTotalGst ?? 0)).toStringAsFixed(2)}",
                  ),
                  const SizedBox(height: 3),
                  _buildSummaryRow(
                    "Tax:",
                    "₹${(currentTotalGst ?? 0).toStringAsFixed(2)}",
                  ),
                  // const SizedBox(height: 3),
                  // _buildSummaryRow("Discount:", "₹0.00"),
                  const Divider(height: 20),
                  _buildSummaryRow(
                    "Total:",
                    "₹${currentTotalAmount.toStringAsFixed(2)}",
                    bold: true,
                    large: true,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPaymentCard(bool isTablet) {
    return Container(
      margin: const EdgeInsets.only(top: 6, right: 16, bottom: 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.04),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        children: [
          Expanded(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildHeader(),
                  const Divider(height: 1, color: Color(0xFFE2E8F0)),
                  _buildPaymentOptions(),
                  const Divider(height: 1, color: Color(0xFFE2E8F0)),
                  _buildCustomerInfo(),
                  const Divider(height: 1, color: Color(0xFFE2E8F0)),
                  _buildSummary(),
                ],
              ),
            ),
          ),
          _buildBottomBar(),
        ],
      ),
    );
  }

  Widget _buildSummaryRow(String label, String value, {bool bold = false, bool large = false}) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: large ? 18 : 16,
          ),
        ),
        Text(
          value,
          style: TextStyle(
            fontSize: large ? 20 : 16,
            fontWeight: bold ? FontWeight.w600 : FontWeight.w500,
            color: bold ? const Color.fromARGB(255, 5, 150, 24) : const Color(0xFF1E293B),
          ),
        ),
      ],
    );
  }

  Widget _buildHeader() {
    return Container(
      decoration: BoxDecoration(
        color: Color.fromARGB(255, 1, 71, 4),
        borderRadius: const BorderRadius.only(
          topLeft: Radius.circular(16),
          topRight: Radius.circular(16),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: const Color(0xFF10B981).withOpacity(0.1),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Icon(
                Icons.payment,
                color: Color(0xFF10B981),
                size: 20,
              ),
            ),
            const SizedBox(width: 12),
            const Text(
              'Payment Summary',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w600,
                color: Color.fromARGB(255, 244, 247, 250),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPaymentOptions() {
    return Padding(
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Payment Methods',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: Color(0xFF374151),
            ),
          ),
          const SizedBox(height: 5),
          
          ...paymentOptions.map((option) {
            final title = option['name'] ?? 'Unknown';
            final isSelected = selectedPaymentOption?['name'] == title;
            
            return Container(
              margin: const EdgeInsets.only(bottom: 8),
              decoration: BoxDecoration(
                border: Border.all(
                  color: isSelected ? const Color(0xFF3B82F6) : const Color(0xFFE2E8F0),
                  width: isSelected ? 2 : 1,
                ),
                borderRadius: BorderRadius.circular(12),
                color: isSelected ? const Color(0xFF3B82F6).withOpacity(0.05) : null,
              ),
              child: PaymentOptionTile(
                title: title,
                totalAmount: currentTotalAmount,
                onAmountChanged: (amount) => _onPaymentChanged(title, amount),
                onCheckboxChanged: (checked) => _onCheckboxChanged(title, checked, option),
              ),
            );
          }).toList(),

          const SizedBox(height: 0),
          
          Container(
            padding: const EdgeInsets.all(0),
            decoration: BoxDecoration(
              border: Border.all(
                color: isCardChecked ? const Color(0xFF3B82F6) : const Color(0xFFE2E8F0),
                width: isCardChecked ? 2 : 1,
              ),
              borderRadius: BorderRadius.circular(12),
              color: isCardChecked ? const Color(0xFF3B82F6).withOpacity(0.05) : null,
            ),
            child: Row(
              children: [
                Checkbox(
                  value: isCardChecked,
                  onChanged: (checked) {
                    setState(() {
                      isCardChecked = checked ?? false;
                      if (checked ?? false) {
                        isCashChecked = false;
                        isBankChecked = false;
                        cashAmount = 0.0;
                        bankAmount = 0.0;
                        cardAmount = widget.totalAmount;
                        selectedPaymentOption = null;
                      } else {
                        cardAmount = 0.0;
                      }
                    });
                  },
                  activeColor: const Color(0xFF3B82F6),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
                // const SizedBox(width: 12),
                // Icon(
                //   Icons.credit_card,
                //   color: isCardChecked ? const Color(0xFF3B82F6) : const Color(0xFF64748B),
                //   size: 20,
                // ),
                // const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    "Card Payment",
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w500,
                      color: Color(0xFF1E293B),
                    ),
                  ),
                ),
                ElevatedButton.icon(
                  onPressed: isCardChecked ? _startRazorpayPayment : null,
                  icon: const Icon(Icons.payment, size: 18),
                  label: const Text("Pay Now"),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF3B82F6),
                    foregroundColor: Colors.white,
                    disabledBackgroundColor: const Color(0xFFE2E8F0),
                    disabledForegroundColor: const Color(0xFF94A3B8),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    elevation: 0,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCustomerInfo() {
    return Padding(
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Customer Information',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: Color(0xFF374151),
            ),
          ),
          const SizedBox(height: 5),
          Container(
            padding: const EdgeInsets.all(5),
            decoration: BoxDecoration(
              color: const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFF8B5CF6).withOpacity(0.1),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(
                    Icons.person,
                    color: Color(0xFF8B5CF6),
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.customerName ?? 'Customer',
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF1E293B),
                        ),
                      ),
                      if (widget.customerPhone?.isNotEmpty ?? false)
                        Text(
                          widget.customerPhone!,
                          style: TextStyle(
                            color: Colors.grey[600],
                            fontSize: 14,
                          ),
                        ),
                    ],
                  ),
                ),
                TextButton.icon(
                  onPressed: () {},
                  icon: const Icon(Icons.edit, size: 16),
                  label: const Text('Change'),
                  style: TextButton.styleFrom(
                    foregroundColor: const Color(0xFF3B82F6),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSummary() {
    return Padding(
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Payment Summary',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: Color(0xFF374151),
            ),
          ),
          const SizedBox(height: 5),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFFF1F5F9),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFCBD5E1)),
            ),
            child: Column(
              children: [
                _buildPaymentDetailRow(
                  'Total amount to be paid',
                  '₹${widget.totalAmount.toStringAsFixed(2)}',
                ),
                const SizedBox(height: 2),
                _buildPaymentDetailRow(
                  'Amount paid by Customer',
                  '₹${totalPaid.toStringAsFixed(2)}',
                  color: const Color(0xFF059669),
                ),
                const SizedBox(height: 2),
                _buildPaymentDetailRow(
                  returnAmount < 0 ? 'Remaining Amount' : 'Return Amount',
                  '₹${returnAmount.abs().toStringAsFixed(2)}',
                  color: returnAmount < 0 ? const Color(0xFFEF4444) : const Color(0xFF3B82F6),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBottomBar() {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: const BoxDecoration(
        color: Color(0xFFF8FAFC),
        border: Border(
          top: BorderSide(color: Color(0xFFE2E8F0), width: 1),
        ),
        borderRadius: BorderRadius.only(
          bottomLeft: Radius.circular(16),
          bottomRight: Radius.circular(16),
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Amount to be paid',
                style: TextStyle(
                  fontSize: 14,
                  color: Colors.grey[600],
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '₹${widget.totalAmount.toStringAsFixed(2)}',
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF1E293B),
                ),
              ),
            ],
          ),
          ElevatedButton.icon(
            onPressed: isPaymentReady ? _handlePayment : null,
            icon: const Icon(Icons.payment, size: 20),
            label: const Text(
              'Make Payment',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: isPaymentReady 
                  ? const Color(0xFF059669) 
                  : const Color(0xFFE2E8F0),
              foregroundColor: isPaymentReady 
                  ? Colors.white 
                  : const Color(0xFF94A3B8),
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              elevation: isPaymentReady ? 2 : 0,
              shadowColor: isPaymentReady 
                  ? const Color(0xFF059669).withOpacity(0.3) 
                  : null,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPaymentDetailRow(String label, String value, {Color? color}) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 14,
            color: Color(0xFF64748B),
            fontWeight: FontWeight.w500,
          ),
        ),
        Text(
          value,
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            color: color ?? const Color(0xFF1E293B),
          ),
        ),
      ],
    );
  }
}