import 'dart:convert';
import 'dart:io';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:hive/hive.dart';
import 'package:intl/intl.dart';
import 'package:rcspos/localdb/OpenSessionSQLiteHelper.dart';
import 'package:rcspos/localdb/PaymentMethodSQLiteHelper.dart';
import 'package:rcspos/localdb/orders_sqlite_helper.dart';
import 'package:rcspos/localdb/posconfigsqlitehelper.dart';
import 'package:rcspos/localdb/product_sqlite_helper.dart';
import 'package:rcspos/main.dart';
import 'package:rcspos/screens/RazorpayPaymentPage.dart';
import 'package:rcspos/screens/invoicepage.dart';
import 'package:rcspos/screens/payment_option_tile.dart';
import 'package:http/http.dart' as http;
import 'package:rcspos/utils/razorpay_web_launcher.dart';
import 'package:rcspos/utils/urls.dart';
import 'package:workmanager/workmanager.dart';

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
  }) : super(key: key);

  @override
  State<PaymentPage> createState() => _PaymentPageState();
}

class _PaymentPageState extends State<PaymentPage> {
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

  double get returnAmount => totalPaid - widget.totalAmount;

  bool get isPaymentReady {
    if (selectedPaymentOption == null && !isCardChecked) return false;
    return totalPaid >= widget.totalAmount;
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
    _initLocalDB();
    loadPaymentOptions();
    _syncTimer = Timer.periodic(Duration(minutes: 1), (_) => loadPaymentOptions());
  }

  @override
  void dispose() {
    _syncTimer?.cancel();
    super.dispose();
  }

  void callbackDispatcher() {
    Workmanager().executeTask((task, inputData) async {
      if (task == backgroundTaskName) {
        try {
          await PaymentMethodSQLiteHelper.instance.init();
          const apiUrl = "$baseurl/api/pos.payment.method?query={id,name,journal_id,company_id,config_ids}";
          final response = await http.get(Uri.parse(apiUrl));
          if (response.statusCode == 200) {
            final data = jsonDecode(response.body);
            if (data['result'] is List) {
              await PaymentMethodSQLiteHelper.instance.upsertPaymentMethods(List<Map<String, dynamic>>.from(data['result']));
            }
          }
        } catch (e) {
          print("Background sync failed: $e");
        }
      }
      return Future.value(true);
    });
  }

  void _initLocalDB() async {
    await PaymentMethodSQLiteHelper.instance.init();
  }

  void loadPaymentOptions() async {
    List<Map<String, dynamic>> options = [];
    try {
      options = await fetchPaymentOptions(widget.posId);
      if (options.isNotEmpty) {
        await PaymentMethodSQLiteHelper.instance.upsertPaymentMethods(options);
      } else {
        options = PaymentMethodSQLiteHelper.instance.fetchPaymentMethodsForConfig(widget.posId);
      }
    } catch (e) {
      options = PaymentMethodSQLiteHelper.instance.fetchPaymentMethodsForConfig(widget.posId);
    }
    setState(() {
      paymentOptions = options;
    });
  }

  Future<List<Map<String, dynamic>>> fetchPaymentOptions(int posConfigId) async {
    const String url = "$baseurl/api/pos.payment.method?query={id,name,journal_id,company_id,config_ids}";
    final box = await Hive.openBox('login');
    final rawSession = box.get('session_id');
    if (rawSession == null || (rawSession as String).trim().isEmpty) return [];

    final sessionId = rawSession.startsWith('session_id=')
        ? rawSession
        : 'session_id=$rawSession';

    try {
      final response = await http.get(
        Uri.parse(url),
        headers: {
          HttpHeaders.cookieHeader: sessionId,
          HttpHeaders.contentTypeHeader: 'application/json',
        },
      );

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data['result'] is List) {
          List result = data['result'];
          final filtered = result.where((item) {
            final configIds = List<int>.from(item['config_ids'] ?? []);
            return configIds.contains(posConfigId);
          }).toList();
          return List<Map<String, dynamic>>.from(filtered);
        }
      }
      return [];
    } catch (e) {
      print("Error fetching payment methods: $e");
      return [];
    }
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

  void _handlePayment() async {
    await OrderSQLiteHelper().init();
    final orderId = await generateNextOrderId();
    final sequenceNumber = getOrderSequenceNumber(orderId);
    double paidAmountCombined = cashAmount + bankAmount + cardAmount + customerAccountAmount;

    final config = await posConfigSQLiteHelper.instance.getConfigById(widget.posId);
    final sessionId = config?['session_id'] ?? '';

    await OrderSQLiteHelper().insertOrderFromFields(
      orderId: orderId,
      total: widget.totalAmount - (widget.totalGst ?? 0.0),
      tax: widget.totalGst ?? 0.0,
      customerName: widget.customerName ?? 'Guest',
      customerPhone: widget.customerPhone ?? '',
      paymentMethod: _getSelectedPaymentMethod(),
      paidAmount: paidAmountCombined,
      changeAmount: returnAmount > 0 ? returnAmount : 0.0,
      discount: 0.0,
      date: DateTime.now().toIso8601String(),
      sessionId: sessionId,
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
                'Your payment has been successfully completed.',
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
              },
              icon: const Icon(Icons.check_circle_outline),
              label: const Text('OK'),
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
    
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (context) => InvoicePage(
          total: widget.totalAmount,
          totalTaxAmount: widget.totalTaxAmount ?? 0.0,
          shopSessionId: widget.shopSessionId,
          productId: widget.productId,
          shopOwnerId: widget.shopOwnerId,
          posId: widget.posId,
          sessionState: widget.sessionState,
          orderId: orderId,
          sequenceNumber: sequenceNumber,
          totalGst: widget.totalGst ?? 0.0,
          paymentOptionId: (selectedPaymentOption?['id'] is int)
            ? selectedPaymentOption!['id'] as int
            : 0,
          journalId: (selectedPaymentOption?['journal_id'] is int)
            ? selectedPaymentOption!['journal_id'] as int
            : 0,
          customerId: widget.customerId ?? 0,
          customerName: widget.customerName ?? 'Guest',
          customerPhone: widget.customerPhone ?? '',
          paymentMode: _getSelectedPaymentMethod(),
          paidCash: cashAmount,
          paidBank: bankAmount,
          paidCard: cardAmount,
          paidCustomerAccount: customerAccountAmount,
          cart: widget.cart,
          posConfig: widget.posConfig,
          sgstAmount: widget.sgstAmount ?? 0.0,
          cgstAmount: widget.cgstAmount ?? 0.0,
        ),
      ),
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
        onPressed: () => Navigator.pop(context),
      ),
      actions: [
        IconButton(
          icon: const Icon(Icons.close, color: Colors.white),
          onPressed: () => Navigator.of(context).popUntil((route) => route.isFirst),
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
                '₹${widget.totalAmount.toStringAsFixed(2)}',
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
                  ...widget.cart.map((item) => _buildMobileCartItem(item)).toList(),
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
          _buildSummaryRow("Subtotal:", "₹${(widget.totalAmount - (widget.totalGst ?? 0)).toStringAsFixed(2)}"),
          const SizedBox(height: 6),
          _buildSummaryRow("Tax:", "₹${(widget.totalGst ?? 0).toStringAsFixed(2)}"),
          const SizedBox(height: 6),
          _buildSummaryRow("Discount:", "₹0.00"),
          const Divider(height: 16),
          _buildSummaryRow("Total:", "₹${widget.totalAmount.toStringAsFixed(2)}", bold: true, large: true),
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
                      totalAmount: widget.totalAmount,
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
                                  cardAmount = widget.totalAmount;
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
                  widget.customerName ?? 'Customer',
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF1E293B),
                  ),
                ),
                if (widget.customerPhone?.isNotEmpty ?? false)
                  Text(
                    widget.customerPhone!,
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
                  '₹${widget.totalAmount.toStringAsFixed(2)}',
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
                    '₹${widget.totalAmount.toStringAsFixed(2)}',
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
                  ...widget.cart.map((item) {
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
                    "₹${(widget.totalAmount - (widget.totalGst ?? 0)).toStringAsFixed(2)}",
                  ),
                  const SizedBox(height: 3),
                  _buildSummaryRow(
                    "Tax:",
                    "₹${(widget.totalGst ?? 0).toStringAsFixed(2)}",
                  ),
                  // const SizedBox(height: 3),
                  // _buildSummaryRow("Discount:", "₹0.00"),
                  const Divider(height: 20),
                  _buildSummaryRow(
                    "Total:",
                    "₹${widget.totalAmount.toStringAsFixed(2)}",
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
                totalAmount: widget.totalAmount,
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