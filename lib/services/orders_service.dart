// order_service.dart

import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:hive/hive.dart';
import 'package:intl/intl.dart';
import '../localdb/purchaseDbHelper.dart';
import '../localdb/customersqlitehelper.dart';
import '../models/customer_model.dart';
import '../utils/urls.dart';

class OrderService {
  final PurchaseDBHelper dbHelper = PurchaseDBHelper();

  // Returns true if online, false if no connectivity
  Future<bool> isOnline() async {
    var connectivityResult = await Connectivity().checkConnectivity();
    return connectivityResult != ConnectivityResult.none;
  }

  // Helper to fetch sessionId from Hive
  Future<String?> getSessionId() async {
    final box = await Hive.openBox('login');
    final rawSession = box.get('session_id');
    if (rawSession == null || (rawSession as String).trim().isEmpty) {
      return null;
    }
    return rawSession.startsWith('session_id=')
        ? rawSession
        : 'session_id=$rawSession';
  }

  // Fetches lot numbers for given products
  Future<Map<int, List<String>>> fetchProductLotMap() async {
    final sessionId = await getSessionId();
    if (sessionId == null) {
      return {};
    }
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
          return {};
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
        return lotMap;
      }
      return {};
    } catch (e) {
      return {};
    }
  }

  // Post a single order to the server (Odoo API style)
  Future<bool> postOrderToServer(
    Map<String, dynamic> order, {
    required Map<String, dynamic> posConfig,
    required int posId,
    required String orderId,
    required int paymentOptionId,
    required int journalId,
    required double totalGst,
    required double total,
    required double subtotal,
    required String sequenceNumber,
    required int customerId,
    required dynamic shopOwnerId,
  }) async {
    final sessionId = await getSessionId();
    if (sessionId == null) return false;

    // Get remote_id for customer if available
    int? partnerId = customerId;
    if (partnerId != null) {
      final customerDb = Customersqlitehelper.instance;
      await customerDb.init();
      final customers = await customerDb.getAllCustomers();
      Customer? customer;
      try {
        customer = customers.firstWhere((c) => c.id == partnerId);
      } catch (e) {
        customer = null;
      }
      if (customer != null && customer.remoteId != null) {
        partnerId = customer.remoteId;
      }
    }

    final lotNumberMap = await fetchProductLotMap();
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
                "amount_total": double.parse((subtotal + totalGst).toStringAsFixed(2)),
                "amount_tax": double.parse(totalGst.toStringAsFixed(2)),
                "amount_paid": double.parse((subtotal + totalGst).toStringAsFixed(2)),
                "amount_return": 0.0,
                "sequence_number": sequenceNumber,
                "date_order": DateFormat('yyyy-MM-dd HH:mm:ss').format(DateTime.now()),
                "statement_ids": [
                  [0, 0, {
                    "journal_id": journalId,
                    "amount": double.parse((subtotal + totalGst).toStringAsFixed(2)),
                    "payment_method_id": paymentOptionId,
                    "name": DateFormat('yyyy-MM-dd HH:mm:ss').format(DateTime.now()),
                  }]
                ],
                "partner_id": partnerId,
                "pos_shop_id": posId,
                "pricelist_id": 1,
                "user_id": shopOwnerId,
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
                }).toList() ?? [],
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

    final response = await http.post(
      Uri.parse('$baseurl/web/dataset/call_kw/pos.order/create_from_ui'),
      headers: {
        'Content-Type': 'application/json',
        'Accept': 'application/json',
        HttpHeaders.cookieHeader: sessionId,
      },
      body: jsonEncode(odooOrder),
    );

    if (response.statusCode == 200) {
      final responseData = jsonDecode(response.body);
      return responseData['result'] != null;
    }
    return false;
  }

  // Store order locally. If already synced, mark "synced", else "pending"
  Future<void> storeOrderLocally(Map<String, dynamic> order, {bool synced = false}) async {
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
      'product_name': item['product_name'],
      'quantity': item['quantity'] as int,
      'price_per_unit': (item['unit_price'] as num?)?.toDouble() ?? 0.0,
      'item_total': (item['item_total'] as num?)?.toDouble() ?? 0.0,
    }).toList() ?? [];
    await dbHelper.insertPurchase(purchaseData, items);
  }

  // Syncs all pending orders to the server if online
  Future<void> syncPendingOrders({
    required Map<String, dynamic> posConfig,
    required int posId,
    required int paymentOptionId,
    required int journalId,
    required double totalGst,
    required String sequenceNumber,
    required dynamic shopOwnerId,
  }) async {
    if (!(await isOnline())) return;
    final sessionId = await getSessionId();
    if (sessionId == null) return;
    final lotMap = await fetchProductLotMap();
    final pendingOrders = await dbHelper.getUnsyncedPurchases();
    for (final order in pendingOrders) {
      bool posted = await postOrderToServer(
        order,
        posConfig: posConfig,
        posId: posId,
        orderId: order['order_id'],
        paymentOptionId: paymentOptionId,
        journalId: journalId,
        totalGst: totalGst,
        total: order['total'],
        subtotal: order['total'] - (order['totalGst'] ?? 0.0),
        sequenceNumber: sequenceNumber,
        customerId: order['customer_id'],
        shopOwnerId: shopOwnerId,
      );
      if (posted) {
        await dbHelper.markPurchaseAsSynced(order['order_id']);
      }
    }
  }
}
