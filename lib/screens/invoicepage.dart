import 'dart:convert';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:hive/hive.dart';
import 'package:http/http.dart' as http;
import 'package:dotted_line/dotted_line.dart';
import 'package:intl/intl.dart';
import 'dart:io';
import 'package:rcspos/localdb/HeldOrderSQLiteHelper.dart';
import 'package:rcspos/localdb/orders_sqlite_helper.dart';
import 'package:rcspos/localdb/purchaseDbHelper.dart';
import 'package:rcspos/screens/home.dart';
import 'package:rcspos/services/posconfig_service.dart';
import 'package:rcspos/utils/urls.dart';
const double A4_WIDTH_IN_INCHES = 4.5;
const double DPI = 72.0;


class InvoicePage extends StatefulWidget {
  final List<Map<String, dynamic>> cart;
  final int productId;
  final double total;
  final double paidCash;
  final double paidCard;
  final double paidBank;
  final double paidCustomerAccount;
  final double sgstAmount;
  final double cgstAmount;
  final String shopSessionId;
  
  final double totalTaxAmount;
  final String paymentMode;
  final String customerName;
  final String customerPhone;
  final Map<String, dynamic> posConfig;
  final int posId;
  final double totalGst;
  final String orderId;
  final int customerId;
  final String sequenceNumber;
  final dynamic sessionState;
  final int paymentOptionId;
  final int journalId;
  final String? shopOwnerId;
  final String? holdId;  // New optional holdId parameter

  const InvoicePage({
    super.key,
    required this.cart,
    required this.total,
    this.shopOwnerId,
    required this.paymentOptionId,
    required this.journalId,
    required this.productId,
    required this.paidCash,
    required this.paidCard,
    required this.paidCustomerAccount,
    required this.totalGst,
    required this.shopSessionId,
    required this.paidBank,
    required this.sgstAmount,
     required this.cgstAmount,
    required this.totalTaxAmount,
    required this.paymentMode,
    required this.customerName,
    required this.customerId,
    required this.customerPhone,
    required this.posConfig,
    required this.posId,
    required this.sequenceNumber,
    required this.orderId,
    required this.sessionState,
    this.holdId,
  });


  @override
  _InvoicePageState createState() => _InvoicePageState();

}

class _InvoicePageState extends State<InvoicePage> {
 
 String servedByName = 'Loading...';
  final _posConfigService = POSConfigService();

@override
void initState() {
  super.initState();
  print("owner: ${widget.shopOwnerId}");
  print('InvoicePage holdId: ${widget.holdId}');
  initializeSession(); // async logic goes here
   _loadShopOwnerName();
}

Future<void> initializeSession() async {
  final box = await Hive.openBox('login');
  final rawSession = box.get('session_id');

  // Validate session presence
  if (rawSession == null || (rawSession as String).trim().isEmpty) {
    debugPrint("❌ No session ID available for posting order.");
    return;
  }

  final sessionId = rawSession.startsWith('session_id=')
      ? rawSession
      : 'session_id=$rawSession';

  if (sessionId.isNotEmpty) {
    debugPrint("✅ Session ID: $sessionId");
    syncUnsyncedOrders(); // Call your sync logic
    listenToConnectivityChanges(); // Monitor connectivity
  } else {
    debugPrint("❌ Error: session_id is null or empty");
  }
}

 Future<void> _loadShopOwnerName() async {
    try {
      final name = await _posConfigService.getShopOwnerName();
      setState(() {
        servedByName = name;
      });
    } catch (e) {
      setState(() {
        servedByName = 'Unknown';
      });
    }
  }


void listenToConnectivityChanges() {
  Connectivity().onConnectivityChanged.listen((result) {
   if (result != ConnectivityResult.none) {
  syncUnsyncedOrders(); // ✅ Pass the sessionId here too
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

  // Ensure proper cookie format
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
          // Group lots by productId
          lotMap.putIfAbsent(productId, () => []);
          if (!lotMap[productId]!.contains(name)) {
            lotMap[productId]!.add(name);
          }
        }
      }

      debugPrint("✅ Lot Map fetched: $lotMap");
      return lotMap;
    } else {
      throw Exception(
          "Server returned ${response.statusCode}: ${response.reasonPhrase}");
    }
  } catch (e, stackTrace) {
    debugPrint("❌ Error fetching lot numbers: $e");
    debugPrint(stackTrace.toString());
    return {};
  }
}


Future<void> syncUnsyncedOrders() async {
  final dbHelper = PurchaseDBHelper();
  final unsyncedOrders = await dbHelper.getUnsyncedPurchases();

  final box = await Hive.openBox('login');
  final rawSession = box.get('session_id');

  // Validate session presence
  if (rawSession == null || (rawSession as String).trim().isEmpty) {
    debugPrint("❌ No session ID available for posting order.");
    return;
  }

  final sessionId = rawSession.startsWith('session_id=')
      ? rawSession
      : 'session_id=$rawSession';

  print("🟡 Unsynced Purchases:");
  for (var order in unsyncedOrders) {
    print(order);
  }

  for (var order in unsyncedOrders) {
  try {
    final response = await http.post(
      Uri.parse('$baseurl/web/dataset/call_kw/pos.order/create_from_ui'),
      headers: {
        'Content-Type': 'application/json',
        'Accept': 'application/json',
        HttpHeaders.cookieHeader: sessionId,
        'Cookie': sessionId,
      },
      body: jsonEncode({'params': order}),
    );

    if (response.statusCode == 200) {
      await dbHelper.markPurchaseAsSynced(order['order_id'].toString());
      print("✅ Order ${order['order_id']} synced");
    } else {
      print("❌ Failed to sync order ${order['order_id']}: ${response.statusCode} - ${response.body}");
    }
  } catch (e, stack) {
    print("❌ Exception syncing order ${order['order_id']}: $e\n$stack");
  }
}

}

  Future<bool> isOnline() async {
  var connectivityResult = await Connectivity().checkConnectivity();
  return connectivityResult != ConnectivityResult.none;
}



Future<bool> postOrderToServer(Map<String, dynamic> order) async {
 final subtotal = widget.cart.fold(0.0, (sum, item) => sum + (item['list_price'] * item['quantity']));
 // Replace with your config
  final url = '$baseurl/web/dataset/call_kw/pos.order/create_from_ui';

  try {
    // Open Hive box for session retrieval
    final box = await Hive.openBox('login');
    final rawSession = box.get('session_id');

    // Validate session presence
    if (rawSession == null || (rawSession as String).trim().isEmpty) {
      debugPrint("No session ID available for posting order.");
      return false;
    }

    final sessionId = (rawSession as String).startsWith('session_id=')
        ? rawSession
        : 'session_id=${rawSession.toString()}';
   final lotNumberMap = await fetchProductLotMap();
    // Transform the order data as per Odoo API expectations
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
            "name": widget.orderId,
            "uid": "abc123xyz",
            "amount_total": double.parse((subtotal + widget.totalGst).toStringAsFixed(2)),
            "amount_tax": double.parse(widget.totalGst.toStringAsFixed(2)),
            "amount_paid": double.parse((subtotal + widget.totalGst).toStringAsFixed(2)), // match total
            "amount_return": 0.0,
            "sequence_number": widget.sequenceNumber,
            "date_order": DateFormat('yyyy-MM-dd HH:mm:ss').format(DateTime.now()),
            "statement_ids": [
              [0, 0, {
                "journal_id": widget.journalId,
                "amount": double.parse((subtotal + widget.totalGst).toStringAsFixed(2)), // must equal amount_total
                "payment_method_id": widget.paymentOptionId,
                "name": DateFormat('yyyy-MM-dd HH:mm:ss').format(DateTime.now()),
              }]
            ],
            "partner_id": widget.customerId,
            "pos_shop_id": widget.posId,
            "pricelist_id": 1,
            "user_id": widget.shopOwnerId,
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


  int _getPaymentMethodId(String? paymentMethod) {
    switch (paymentMethod?.toLowerCase()) {
      case 'cash':
        return 1;
      case 'card':
        return 2;
      case 'bank':
        return 3;
      default:
        return 1;
    }
  }
 Future<void> storeOrderLocally(Map<String, dynamic> order, {bool synced = false}) async {
  final db = PurchaseDBHelper();

  final purchaseData = {
    'purchase_id': 'PUR-${DateTime.now().millisecondsSinceEpoch}',
    'purchase_date': DateFormat('yyyy-MM-dd HH:mm:ss').format(DateTime.now()),
    'order_id': order['order_id'] as String,
    'supplier_name': order['customer_name'] ?? '',
    'supplier_phone': order['customer_phone'] ?? '',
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
    'product_name': item['product_name'] ,
    'quantity': item['quantity'] as int,
    'price_per_unit': (item['unit_price'] as num?)?.toDouble() ?? 0.0,
    'item_total': (item['item_total'] as num?)?.toDouble() ?? 0.0,
  }).toList() ?? [];

  await db.insertPurchase(purchaseData, items);
}


void syncPendingOrders() async {
  final online = await isOnline();
  if (!online) return;

  final db = PurchaseDBHelper();
  final pendingOrders = await db.getUnsyncedPurchases(); // Implement this method

  for (final order in pendingOrders) {
    final success = await postOrderToServer(order);
    if (success) {
      await db.markPurchaseAsSynced(order['order_id']); // Update 'status' to 'synced'
    }
  }
}


  @override
  Widget build(BuildContext context) {
         final invoiceNumber = 'INV${DateTime.now().millisecondsSinceEpoch.toString().substring(5)}';
    final invoiceDate = DateFormat('dd-MM-yyyy – hh:mm a').format(DateTime.now());
    final subtotal = widget.cart.fold(0.0, (sum, item) => sum + (item['list_price'] * item['quantity']));
    final sgstRate = 0.05;
    final cgstRate = 0.05;
    final sgstAmount = subtotal * sgstRate;
    final cgstAmount = subtotal * cgstRate;
    final totalTaxAmount = sgstAmount + cgstAmount;
    final total = subtotal + totalTaxAmount;
   
    final pagePixelWidth = A4_WIDTH_IN_INCHES * DPI;


final totalItems = widget.cart.fold<int>(0, (sum, item) => sum + (item['quantity'] as int));
final subtotalFromCart = widget.cart.fold(0.0, (sum, item) => sum + (item['list_price'] * item['quantity']));

// Calculate discount amount if any
final discountAmount = (subtotalFromCart - (widget.total - (widget.totalGst ?? 0))).clamp(0.0, double.infinity);

// For GST %, use passed values safely
double gstPercentage = 0.0;
if (subtotalFromCart > 0) {
  gstPercentage = ((widget.totalGst ?? 0) / subtotalFromCart) * 100;
}

    return Scaffold(
            appBar: AppBar(
        title: const Text(
          'Invoice',
          style: TextStyle(
            fontFamily: 'Arial',
            color: Colors.white,
            fontWeight: FontWeight.bold,
          ),
        ),
        flexibleSpace: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              colors: [Color.fromARGB(255, 44, 145, 113), Color(0xFF185A9D)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
          ),
        ),
        backgroundColor: Colors.transparent,
        iconTheme: const IconThemeData(color: Colors.white),
        actions: [
          IconButton(
            icon: const Icon(Icons.shopping_bag),
            tooltip: 'New Order',
            onPressed: () async {
  final orderData = {
    "order_id": widget.orderId,
    "customer_name": widget.customerName,
    "customer_phone": widget.customerPhone,
    "total": total,
    "sgst_amount": sgstAmount,
    "cgst_amount": cgstAmount,
    "total_tax_amount": totalTaxAmount,
    "payment_method": widget.paymentMode,
    "paid_cash": widget.paidCash,
    "paid_card": widget.paidCard,
    "paid_bank": widget.paidBank,
    "items": widget.cart.map((item) => {
      "product_id": item["id"],
      "product_name": item["display_name"],
      "quantity": item["quantity"],
      "unit_price": item["list_price"],
      "item_total": (item["list_price"] ?? 0.0) * (item["quantity"] ?? 0),
    }).toList(),
    "pos_config_name": widget.posConfig['name'],
    "pos_config_address": widget.posConfig['shop_addrs'],
    "pos_config_phone": widget.posConfig['shop_phone_no'],
    "recorded_by": (widget.posConfig['shop_owner_id'] is Map)
        ? widget.posConfig['shop_owner_id']['name']
        : widget.posConfig['shop_owner_id'].toString()
  };

    print("Payment Method: ${widget.paymentMode}");
  print("Cash Paid: ${widget.paidCash}");
  print("Bank Paid: ${widget.paidBank}");
  print("Card Paid: ${widget.paidCard}");
  print("Customer Account Paid: ${widget.paidCustomerAccount}");


  final online = await isOnline();

  bool posted = false;
  if (online) {
    posted = await postOrderToServer(orderData);
  }

  await storeOrderLocally(orderData, synced: posted);
 const JsonEncoder encoder = JsonEncoder.withIndent('  ');
 print(encoder.convert(orderData));

  if (posted && widget.holdId != null) {
    try {
      final heldOrderHelper = HeldOrderSQLiteHelper.instance;
      await heldOrderHelper.init();
      await heldOrderHelper.deleteHeldOrder(widget.holdId!);
      print("Held order ${widget.holdId} deleted after order placement.");
    } catch (e) {
      print("Error deleting held order ${widget.holdId}: $e");
    }
  }

  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(
        posted
            ? "✅ Order posted to server and saved locally"
            : "📴 Offline: Order saved locally",
      ),
    ),
  );

  // Navigate back to home
  Navigator.pushReplacement(
    context,
    MaterialPageRoute(
      builder: (context) => HomePage(
        shopCode: widget.posConfig['shop_code'] ?? '',
        posConfig: widget.posConfig,
        posId: widget.posId,
        sessionState: widget.sessionState,
      ),
    ),
  );
},
          )
        ],
          ),
body: Center(
  child: Column(
    children: [
      const SizedBox(height: 40),
      Expanded(
        child: SingleChildScrollView(
          child: SizedBox(
            width: pagePixelWidth,
            child: Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: Colors.white,
                // border: Border.all(color: Colors.grey.shade400),
                boxShadow: [BoxShadow(color: Colors.grey.withOpacity(0.4), blurRadius: 6)],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Header section
                  Center(
                    child: Column(
                      children: [
                        // Logo
                        Image.asset(
                          'assets/rcslogo.png',
                          height: 60,
                          width: 60,
                        ),
                        const SizedBox(height: 10),
                        Text(
                          widget.posConfig['name'] ?? 'Shop Name',
                          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                        ),
                        if (widget.posConfig['shop_phone_no'] != null)
                          Text(
                            widget.posConfig['shop_phone_no'].toString(),
                            style: const TextStyle(fontSize: 11),
                          ),
                        if (widget.posConfig['shop_addrs'] != null)
                          Text(
                            widget.posConfig['shop_addrs'],
                            style: const TextStyle(fontSize: 11),
                          ),
                        const SizedBox(height: 2),
                      ],
                    ),
                  ),
                    Center(
                    child:       Text(
                        "----------------------------",
                        style: const TextStyle(fontSize: 12),
                      ),
                  ),
                  
                  // // Served by and Order ID section
                  // Row(
                  //   mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  //   children: [
                  //     Text(
                  //       "Served by $servedByName",
                  //       style: const TextStyle(fontSize: 12),
                  //     ),
                  //     Text(
                  //       "Order ID: $invoiceNumber", // or use orderId if you have that variable
                  //       style: const TextStyle(fontSize: 12),
                  //     ),
                  //   ],
                  // ),
                  
                  const SizedBox(height: 0),
                  
                  // Invoice number centered
                  Center(
                    child:       Text(
                        "Served by $servedByName",
                        style: const TextStyle(fontSize: 12),
                      ),
                  ),
                  
                  const SizedBox(height: 5),
                  
                  // Items list
                  ...widget.cart.map((item) {
                    final name = item['display_name'] ?? 'Item';
                    final qty = item['quantity'] ?? 0;
                    final price = item['list_price'] ?? 0.0;
                    final total = price * qty;
                    
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Text(
                                  name,
                                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                                ),
                              ),
                              Text(
                                '₹ ${total.toStringAsFixed(2)}',
                                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
                              ),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${qty.toStringAsFixed(2)} Units x ₹ ${price.toStringAsFixed(2)} / Units',
                            style: const TextStyle(fontSize: 11, color: Colors.grey),
                          ),
                        ],
                      ),
                    );
                  }).toList(),
                  
                  const SizedBox(height: 10),
                  
                  // Divider line
                  Container(
                    height: 1,
                    color: Colors.black,
                  ),
                  
                  const SizedBox(height: 10),
                  
                  // Total section
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'TOTAL',
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                      ),
                      Text(
                        '₹ ${widget.total.toStringAsFixed(2)}',
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                  
                  const SizedBox(height: 10),
                  
                  // Cash payment section
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Cash', style: TextStyle(fontSize: 12)),
                      Text('${widget.total.toStringAsFixed(2)}', style: const TextStyle(fontSize: 12)),
                    ],
                  ),
                  
                  const SizedBox(height: 15),
                  
                  // Change section
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('CHANGE', style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
                      Text('₹ 0.00', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
                    ],
                  ),
                  
                  const SizedBox(height: 15),
                  
                  // Tax table
                        
                  // Tax table
if (widget.totalGst != null && widget.totalGst! > 0) ...[
  SizedBox(
    width: double.infinity, // Take the full width of the page
    child: Table(
      // Make all four columns take up equal width
      columnWidths: const {
        0: FlexColumnWidth(),
        1: FlexColumnWidth(),
        2: FlexColumnWidth(),
        3: FlexColumnWidth(),
      },
      children: [
        // Header row
        TableRow(
          children: [
            _buildCell('Tax', isHeader: true),
            _buildCell('Amount', isHeader: true),
            _buildCell('Base', isHeader: true),
            _buildCell('Total', isHeader: true),
          ],
        ),
        // Values row
        TableRow(
          children: [
            _buildCell('${gstPercentage.toStringAsFixed(0)}%'),
            _buildCell('${(widget.totalGst ?? 0).toStringAsFixed(2)}'),
            _buildCell(subtotalFromCart.toStringAsFixed(2)),
            _buildCell(widget.total.toStringAsFixed(2)),
          ],
        ),
      ],
    ),
  ),
],
           
                  
                  const SizedBox(height: 10),
                  
                  const SizedBox(height: 30),
                  
                  // Footer section
                  Center(
                    child: Column(
                      children: [
                        const Text(
                          'powered by RCS',
                          style: TextStyle(fontSize: 10, fontStyle: FontStyle.italic),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          'Order $invoiceNumber',
                          style: const TextStyle(fontSize: 10),
                        ),
                        Text(
                          invoiceDate,
                          style: const TextStyle(fontSize: 10),
                        ),
                        const SizedBox(height: 10,),
                        const Text(
                          'Note: Thank you for your business!',
                          style: TextStyle(fontSize: 10, fontStyle: FontStyle.italic),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ],
  ),
),
    );


    
  }

   TableRow _buildTaxTableRow(List<String> cells, {bool isHeader = false, bool isTotalRow = false}) {
    return TableRow(
      decoration: BoxDecoration(color: isTotalRow ? Colors.grey[200] : null),
      children: cells.map((cell) {
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 4.0, horizontal: 4),
          child: Text(
            cell,
            style: TextStyle(
              fontWeight: isHeader || isTotalRow ? FontWeight.bold : FontWeight.normal,
              fontFamily: 'Courier',
              fontSize: isTotalRow ? 13 : 12,
            ),
            textAlign: TextAlign.right,
          ),
        );
      }).toList(),
    );
   }

     TableRow _buildTableRow(List<String> cells, {bool isHeader = false}) {
    return TableRow(
      decoration: BoxDecoration(color: isHeader ? Colors.grey[300] : null),
      children: cells.map((cell) {
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 6.0, horizontal: 4),
          child: Text(
            cell,
            style: TextStyle(
              fontWeight: isHeader ? FontWeight.bold : FontWeight.normal,
              fontFamily: 'Courier',
              fontSize: 12,
            ),
            textAlign: TextAlign.center,
          ),
        );
      }).toList(),
    );
  }

Widget _buildCell(String text, {bool isHeader = false}) {
  return Padding(
    padding: const EdgeInsets.symmetric(vertical: 6.0), // tighter spacing
    child: Text(
      text,
      textAlign: TextAlign.center,
      style: TextStyle(
        fontSize: 12,
        fontWeight: isHeader ? FontWeight.bold : FontWeight.normal,
      ),
    ),
  );
}

}

