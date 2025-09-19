import 'package:flutter/material.dart';
import 'package:rcspos/screens/customerpage.dart';
import 'package:rcspos/screens/paymentpage.dart';

class CartPage extends StatefulWidget {
  final int productId;
  final String shopSessionId;
  final String shopCode;
  final List<Map<String, dynamic>> cart;
  final bool sessionState;
  final int posId;
  final bool showAppBar;
  final double minAmountForDiscount;
  final double discountPercent;
  final String? customerName;
  final String? customerPhone;
  final int? customerId;
  final String? shopOwnerId;
  final Map<String, dynamic> posConfig;
  final ValueChanged<List<Map<String, dynamic>>>? onCartChanged;
  final ValueChanged<Map<String, dynamic>?>? onCustomerChanged;
  final bool discountApplied;
  final String? holdId;

  const CartPage({
    super.key,
    required this.cart,
    required this.productId,
    this.customerId,
    required this.discountPercent,
    required this.minAmountForDiscount,
    required this.discountApplied,
    required this.shopSessionId,
    required this.shopCode,
    this.customerName,
    this.customerPhone,
    this.shopOwnerId,
    this.onCartChanged,
    this.onCustomerChanged,
    required this.posId,
    required this.sessionState,
    required this.posConfig,
    this.showAppBar = true,
    this.holdId,
  });

  @override
  State<CartPage> createState() => _CartPageState();
}

class _CartPageState extends State<CartPage> {
  int? selectedIndex;
  String? _customerPhone;
  String inputBuffer = '';
  String editingField = ''; // 'qty' or 'price'
  bool isFreshEdit = true;
  final TextEditingController inputController = TextEditingController();
  final FocusNode inputFocusNode = FocusNode();

  String? _customerName;
  int? _customerId;

  int parseStock(dynamic rawStock) {
    if (rawStock == null) return 0;
    if (rawStock is int) return rawStock;
    if (rawStock is double) return rawStock.toInt();
    if (rawStock is String) return int.tryParse(rawStock) ?? 0;
    return 0;
  }

  void removeCartItem(int index) {
    setState(() {
      widget.cart.removeAt(index);

      if (selectedIndex == index) {
        selectedIndex = null;
        editingField = '';
        inputBuffer = '';
      } else if (selectedIndex != null && index < selectedIndex!) {
        selectedIndex = selectedIndex! - 1;
      }
    });
    widget.onCartChanged?.call(List<Map<String, dynamic>>.from(widget.cart));
  }

  void onNumberPressed(String number) {
    if (selectedIndex == null) return;

    final item = widget.cart[selectedIndex!];
    final int stock = parseStock(item['qty_available']);

    String newValue = inputController.text + number;
    final int? parsed = int.tryParse(newValue);

    if (editingField == 'qty' && parsed != null && parsed > stock) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Max available stock is $stock'),
          backgroundColor: Colors.red,
          duration: const Duration(seconds: 2),
        ),
      );
      return;
    }

    setState(() {
      inputController.text = newValue;
      inputController.selection = TextSelection.fromPosition(
        TextPosition(offset: inputController.text.length),
      );
      inputBuffer = newValue;
      applyValueToItem();
    });
  }

  void onDelPressed() {
    setState(() {
      if (inputController.text.isNotEmpty) {
        inputController.text =
            inputController.text.substring(0, inputController.text.length - 1);
        inputBuffer = inputController.text;
      } else {
        isFreshEdit = true;
      }
      inputController.selection = TextSelection.fromPosition(
        TextPosition(offset: inputController.text.length),
      );
      inputBuffer = inputController.text;
      applyValueToItem();
    });
  }

void applyValueToItem() {
  if (selectedIndex == null || editingField.isEmpty) return;

  final item = widget.cart[selectedIndex!];

  if (editingField == 'qty') {
    final int? parsedQty = int.tryParse(inputBuffer);
    final int stock = parseStock(item['qty_available']); // original stock

    if (parsedQty != null) {
      // Ensure quantity doesn’t exceed stock
      if (parsedQty > stock + (item['quantity'] ?? 0)) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Quantity exceeds available stock ($stock)!'),
            backgroundColor: Colors.red,
            duration: const Duration(seconds: 2),
          ),
        );
        item['quantity'] = stock;
        inputController.text = stock.toString();
      } else {
        // Update cart quantity
        int oldQty = item['quantity'] ?? 0;
        item['quantity'] = parsedQty;

        // Reduce stock in product list
        int stockChange = parsedQty - oldQty;
        item['qty_available'] = stock - stockChange;
      }
    } else if (inputBuffer.isEmpty) {
      item['quantity'] = 1;
    }
  }

  // Recalculate GST or other values if needed
  final price = (item['list_price'] ?? 0.0).toDouble();
  double gstRate = 0.0;
  final taxes = item['taxes_id'];
  if (taxes is List && taxes.isNotEmpty) {
    final tax = taxes.first;
    if (tax is Map && tax.containsKey('amount')) {
      gstRate = (tax['amount']).toDouble();
    }
  }
  item['gst'] = price * gstRate / 100;

  widget.onCartChanged?.call(List<Map<String, dynamic>>.from(widget.cart));
}

  void onCustomerPressed() async {
    final result = await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => CustomerPage(
          posId: widget.posId,
          sessionState: widget.sessionState,
        ),
      ),
    );

    if (result != null && result is Map<String, dynamic>) {
      setState(() {
        _customerId = result['id'] is int
            ? result['id']
            : int.tryParse(result['id'].toString());
        _customerName = result['name'] ?? '';
        _customerPhone = result['phone'] ?? '';
      });

      // Notify parent about customer change
      widget.onCustomerChanged?.call({
        'id': _customerId,
        'name': _customerName,
        'phone': _customerPhone,
      });
    }
  }

  @override
  void initState() {
    super.initState();
    _customerName = widget.customerName;
    _customerPhone = widget.customerPhone;
    _customerId = widget.customerId;
    _calculateInitialGst();
  }

  @override
  void didUpdateWidget(CartPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Update internal state when customer props change
    if (widget.customerName != oldWidget.customerName ||
        widget.customerId != oldWidget.customerId ||
        widget.customerPhone != oldWidget.customerPhone) {
      setState(() {
        _customerName = widget.customerName;
        _customerId = widget.customerId;
        _customerPhone = widget.customerPhone;
      });
    }
  }

  void _calculateInitialGst() {
    for (var item in widget.cart) {
      if ((item['gst'] ?? 0.0) == 0.0) {
        double gstRate = 0.0;
        final taxes = item['taxes_id'];
        if (taxes is List && taxes.isNotEmpty) {
          final tax = taxes.first;
          if (tax is Map && tax.containsKey('name')) {
            final match = RegExp(r'(\d+(\.\d+)?)%').firstMatch(tax['name']);
            if (match != null) {
              gstRate = double.tryParse(match.group(1) ?? '0') ?? 0.0;
            }
          }
        }

        final price = (item['list_price'] ?? 0.0).toDouble();
        item['gst'] = price * gstRate / 100;
      }
    }
  }

  void onDiscPressed() {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Discount key pressed!')),
    );
  }

  void onPaymentPressed() async {
    double subtotal = widget.cart.fold(
      0.0,
      (sum, item) => sum + (item['list_price'] ?? 0) * (item['quantity'] ?? 0),
    );

    double totalGst = widget.cart.fold(0.0, (sum, item) {
      return sum + ((item['gst'] ?? 0.0).toDouble() * (item['quantity'] ?? 1));
    });

    double discountAmount = 0.0;
    if (widget.discountApplied &&
        widget.discountPercent > 0 &&
        subtotal >= widget.minAmountForDiscount) {
      discountAmount = subtotal * (widget.discountPercent / 100);
    }

    double totalWithDiscountAndGst = subtotal - discountAmount + totalGst;

    final result = await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => PaymentPage(
          shopSessionId: widget.shopSessionId,
          shopOwnerId: widget.shopOwnerId,
          subtotal: subtotal,
          customerId: _customerId,
          shopCode: widget.shopCode,
          productId: widget.productId,
          cart: widget.cart,
          posId: widget.posId,
          sessionState: widget.sessionState,
          posConfig: widget.posConfig,
          totalAmount: totalWithDiscountAndGst,
          totalGst: totalGst,
          customerName: _customerName,
          customerPhone: _customerPhone,
          heldOrder: widget.holdId != null ? {'hold_id': widget.holdId} : null,
        ),
      ),
    );

    if (result != null && result is List && result.isEmpty) {
      setState(() {
        widget.cart.clear();
        _customerName = null;
        _customerId = null;
      });
      widget.onCartChanged?.call([]);
    }
  }

  void onQtyPressed() {
    if (selectedIndex == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please select an item first to set quantity.')),
      );
      return;
    }

    final item = widget.cart[selectedIndex!];

    setState(() {
      editingField = 'qty';

      if (inputBuffer.isEmpty) {
        inputBuffer = item['quantity'].toString();
        inputController.text = inputBuffer;
        inputController.selection = TextSelection.fromPosition(
          TextPosition(offset: inputBuffer.length),
        );
      }
      isFreshEdit = false;
      FocusScope.of(context).requestFocus(inputFocusNode);
    });
  }

  void onPricePressed() {
    if (selectedIndex == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please select an item first to set price.')),
      );
      return;
    }

    setState(() {
      editingField = 'price';
      final item = widget.cart[selectedIndex!];
      inputController.text = item['list_price'].toStringAsFixed(2);
      inputBuffer = item['list_price'].toStringAsFixed(2);
      isFreshEdit = true;
      FocusScope.of(context).requestFocus(inputFocusNode);
    });
  }

  @override
  Widget build(BuildContext context) {
    final screenSize = MediaQuery.of(context).size;
    final isTablet = screenSize.width >= 768;
    final isMobile = screenSize.width < 600;

    // Calculate totals
    for (var item in widget.cart) {
      if ((item['gst'] ?? 0.0) == 0.0) {
        double gstRate = 0.0;
        final taxes = item['taxes_id'];
        if (taxes is List && taxes.isNotEmpty) {
          final tax = taxes.first;
          if (tax is Map && tax.containsKey('name')) {
            final match = RegExp(r'(\d+(\.\d+)?)%').firstMatch(tax['name']);
            if (match != null) {
              gstRate = double.tryParse(match.group(1) ?? '0') ?? 0.0;
            }
          }
        }

        final price = (item['list_price'] ?? 0).toDouble();
        final quantity = (item['quantity'] ?? 1).toInt();
        item['gst'] = (price * gstRate / 100) * quantity;
      }
    }

    double subtotal = widget.cart.fold(
      0.0,
      (sum, item) => sum + (item['list_price'] ?? 0) * (item['quantity'] ?? 0),
    );

    double discountAmount = 0.0;
    if (widget.discountApplied &&
        widget.discountPercent > 0 &&
        subtotal >= widget.minAmountForDiscount) {
      discountAmount = subtotal * (widget.discountPercent / 100);
    }

double totalWithGst = widget.cart.fold(0.0, (sum, item) {
  double price = (item['list_price'] ?? 0.0).toDouble();
  int quantity = (item['quantity'] ?? 1).toInt();
  double gst = (item['gst'] ?? 0.0).toDouble();

  return sum + (price * quantity) + (gst * quantity);
});


    return Scaffold(
      appBar: isMobile
          ? AppBar(
              title: const Text(
                'Cart Items',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w500,
                  fontSize: 18,
                ),
              ),
              leading: IconButton(
                icon: const Icon(Icons.arrow_back, color: Colors.white),
                onPressed: () => Navigator.pop(context),
              ),
              backgroundColor: Colors.transparent,
              elevation: 0,
              automaticallyImplyLeading: false,
              flexibleSpace: Container(
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    colors: [Color.fromARGB(255, 44, 145, 113), Color(0xFF185A9D)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                ),
              ),
            )
          : null,
      body: Container(
        color: Colors.white,
        child: Column(
          children: [
            // Header Row
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  colors: [Color(0xFF6A0DAD), Color(0xFF8A2BE2)],
                  begin: Alignment.centerLeft,
                  end: Alignment.centerRight,
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    flex: isTablet ? 4 : 3,
                    child: const Text(
                      'ITEM NAME',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                        fontSize: 14,
                      ),
                    ),
                  ),
                  Expanded(
                    flex: isTablet ? 2 : 1,
                    child: const Text(
                      'QTY',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                        fontSize: 14,
                      ),
                    ),
                  ),
                  Expanded(
                    flex: isTablet ? 2 : 2,
                    child: const Text(
                      'PRICE',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                        fontSize: 14,
                      ),
                    ),
                  ),
                  Expanded(
                    flex: isTablet ? 2 : 2,
                    child: const Text(
                      'TOTAL',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                        fontSize: 14,
                      ),
                    ),
                  ),
                  Expanded(
                    flex: 1,
                    child: const Text(
                      'ACTION',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                        fontSize: 14,
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // Cart Items List
            Expanded(
              child: ListView.builder(
                itemCount: widget.cart.length,
                itemBuilder: (context, index) {
                  final reversedIndex = widget.cart.length - 1 - index;
                  final item = widget.cart[reversedIndex];
                  final isSelected = reversedIndex == selectedIndex;

                  return GestureDetector(
                    onTap: () => setState(() {
                      selectedIndex = reversedIndex;
                      inputBuffer = '';
                      editingField = '';
                    }),
                    child: Container(
                      decoration: BoxDecoration(
                        border: Border(
                          bottom: BorderSide(color: Colors.grey.shade300, width: 0.8),
                        ),
                        color: isSelected
                            ? Colors.tealAccent.withOpacity(0.2)
                            : Colors.white,
                      ),
                      padding: const EdgeInsets.symmetric(vertical: 0),
                      child: Row(
                        children: [
                          _buildTableCell(
                            item['name'] ?? '',
                            flex: isTablet ? 4 : 3,
                            style: TextStyle(
                              fontSize: isTablet ? 16 : 14,
                              color: const Color.fromARGB(255, 1, 104, 5),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
_buildTableCellWidget(
  Row(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      // Decrease button with rectangular border
      Container(
        decoration: BoxDecoration(
          border: Border.all(
            color: Colors.grey.shade400, // Border color
            width: 0.5, // Border width
          ),
          borderRadius: BorderRadius.circular(4), // Slightly rounded corners for the rectangle
        ),
        child: IconButton(
          icon: Icon(Icons.remove, color: const Color.fromARGB(255, 212, 46, 17), size: isTablet ? 18 : 18),
          onPressed: () {
            if ((item['quantity'] ?? 1) > 1) {
              setState(() {
                item['quantity'] = (item['quantity'] ?? 1) - 1;
                applyValueToItem();
              });
              widget.onCartChanged?.call(List<Map<String, dynamic>>.from(widget.cart));
            }
          },
          tooltip: 'Decrease quantity',
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(),
        ),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: Text(
          '${item['quantity']}',
          style: TextStyle(
            fontSize: isTablet ? 14 : 12,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      // Increase button with rectangular border
      Container(
        decoration: BoxDecoration(
          border: Border.all(
            color: Colors.grey.shade400, // Border color
            width: 1.0, // Border width
          ),
          borderRadius: BorderRadius.circular(4), // Slightly rounded corners for the rectangle
        ),
        child: 
        IconButton(
          icon: Icon(Icons.add, color: const Color.fromARGB(255, 16, 196, 16), size: isTablet ? 18 : 18),
          onPressed: () {
           final int stock = parseStock(item['qty_available']);
if ((item['quantity'] ?? 1) <= stock) {
  setState(() {
    item['quantity'] = (item['quantity'] ?? 1) + 1;
    applyValueToItem();
    widget.onCartChanged?.call([...widget.cart]);
  });
} else {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text('Max available stock is $stock'), backgroundColor: const Color.fromARGB(255, 131, 130, 130), duration: const Duration(seconds: 2)),
  );
}

            // if ((item['quantity'] ?? 1) < stock) {
            //   setState(() {
            //     item['quantity'] = (item['quantity'] ?? 1) + 1;
            //     applyValueToItem();
            //   });
            //   widget.onCartChanged?.call(List<Map<String, dynamic>>.from(widget.cart));
            // } else {
            //   ScaffoldMessenger.of(context).showSnackBar(
            //     SnackBar(
            //       content: Text('Max available stock is $stock'),
            //       backgroundColor: const Color.fromARGB(255, 131, 130, 130),
            //       duration: const Duration(seconds: 2),
            //     ),
            //   );
            // }
          },
          tooltip: 'Increase quantity',
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(),
        ),
      ),
    ],
  ),
  flex: isTablet ? 2 : 1,
),
                    _buildTableCell(
                            '₹${(item['list_price'] as num? ?? 0.0).toStringAsFixed(2)}',
                            flex: isTablet ? 2 : 2,
                            style: TextStyle(
                              fontSize: isTablet ? 15 : 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          _buildTableCell(
                            '₹${((item['quantity'] as num? ?? 0.0) * (item['list_price'] as num? ?? 0.0)).toStringAsFixed(2)}',
                            flex: isTablet ? 2 : 2,
                            style: TextStyle(
                              fontSize: isTablet ? 16 : 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          _buildTableCellWidget(
                            IconButton(
                              icon: Icon(Icons.close, color: Colors.red, size: isTablet ? 24 : 20),
                              onPressed: () => removeCartItem(reversedIndex),
                              tooltip: 'Remove item',
                            ),
                            flex: 1,
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),

            // Bottom Section - Calculator and Total
            _buildBottomSection(
              context,
              subtotal,
              totalWithGst,
              discountAmount,
              isTablet,
              isMobile,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBottomSection(
    BuildContext context,
    double subtotal,
    double totalWithGst,
    double discountAmount,
    bool isTablet,
    bool isMobile,
  ) {
    if (isMobile) {
      return _buildMobileLayout(subtotal, totalWithGst, discountAmount);
    } else if (isTablet) {
      return _buildTabletLayout(subtotal, totalWithGst, discountAmount);
    } else {
      return _buildDesktopLayout(subtotal, totalWithGst, discountAmount);
    }
  }

  Widget _buildMobileLayout(double subtotal, double totalWithGst, double discountAmount) {
    return Container(
      height: 300,
      child: Column(
        children: [
          
          // Input field
          Container(
            height: 25,
            margin: const EdgeInsets.all(0),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: Colors.grey.shade400),
            ),
            child: TextField(
              controller: inputController,
              focusNode: inputFocusNode,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                border: InputBorder.none,
                contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                hintText: '',
              ),
              textAlign: TextAlign.right,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w500),
              onChanged: (value) {
                inputBuffer = value;
                applyValueToItem();
              },
            ),
          ),

          // Calculator and Total Section
          Expanded(
            child: Column(
              children: [
                // Calculator Section
                Expanded(
                  flex: 2,
                  child: _buildMobileCalculatorSection(isMobile: true),
                ),
                const SizedBox(height: 0),
                // Total Section
                  Expanded(
                  flex: 2,
                  child: _buildMobileTotalSection(subtotal, totalWithGst, discountAmount, isMobile: true),
                ),
              
              ],
            ),
          ),
        ],
      ),
    );
  }
  Widget _buildMobileCalculatorSection({required bool isMobile}) {
    return Padding(
      padding: EdgeInsets.all(isMobile ? 2 : 2),
      child: Row(
        children: [
          // Customer and Payment buttons
          Expanded(
            flex: 1,
            child: Column(
              children: [
                Expanded(
                  child: _buildCustomerButton(isMobile),
                ),
                SizedBox(height: isMobile ? 4 : 8),
                Expanded(
                  child: _buildKey(
                    'Payment',
                    onTap: onPaymentPressed,
                    icon: Icons.payment,
                    isActionKey: true,
                    isMobile: isMobile,
                  ),
                ),
              ],
            ),
          ),
          SizedBox(width: isMobile ? 4 : 8),
          // Number pad
          Expanded(
            flex: 2,
            child: Column(
              children: [
                _buildNumberRow(['1', '2', '3', 'Qty'], isMobile),
                SizedBox(height: isMobile ? 2 : 4),
                _buildNumberRow(['4', '5', '6', 'Disc'], isMobile),
                SizedBox(height: isMobile ? 2 : 4),
                _buildNumberRow(['7', '8', '9', 'Price'], isMobile),
                SizedBox(height: isMobile ? 2 : 4),
                _buildNumberRow(['', '0', '', 'Del'], isMobile),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTabletLayout(double subtotal, double totalWithGst, double discountAmount) {
    return Container(
      height: 220,
      child: Column(
        children: [
          // Input field
          Container(
            height: 40,
            margin: const EdgeInsets.all(0),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: Colors.grey.shade400),
            ),
            child: TextField(
              controller: inputController,
              focusNode: inputFocusNode,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                border: InputBorder.none,
              contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                hintText: '',
              ),
              textAlign: TextAlign.right,
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w500),
              onChanged: (value) {
                inputBuffer = value;
                applyValueToItem();
              },
            ),
          ),

          // Calculator and Total Section
          Expanded(
            child: Row(
              children: [
                // Calculator Section
                Expanded(
                  flex: 3,
                  child: _buildCalculatorSection(isMobile: false),
                ),
                const SizedBox(width: 0),
                // Total Section
                Expanded(
                  flex: 3,
                  child: _buildTotalSection(subtotal, totalWithGst, discountAmount, isMobile: false),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDesktopLayout(double subtotal, double totalWithGst, double discountAmount) {
    return Container(
      height: 220,
      child: Row(
        children: [
          // Calculator Section
          Expanded(
            flex: 2,
            child: Column(
              children: [
                // Input field
                Container(
                  height: 40,
                  margin: const EdgeInsets.all(0),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.grey.shade400),
                  ),
                  child: TextField(
                    controller: inputController,
                    focusNode: inputFocusNode,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      border: InputBorder.none,
                      contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                      hintText: '',
                    ),
                    textAlign: TextAlign.right,
                    style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w500),
                    onChanged: (value) {
                      inputBuffer = value;
                      applyValueToItem();
                    },
                  ),
                ),
                Expanded(child: _buildCalculatorSection(isMobile: false)),
              ],
            ),
          ),
          const SizedBox(width: 2),
          // Total Section
          Expanded(
            flex: 1,
            child: _buildTotalSection(subtotal, totalWithGst, discountAmount, isMobile: false),
          ),
        ],
      ),
    );
  }

  Widget _buildCalculatorSection({required bool isMobile}) {
    return Padding(
      padding: EdgeInsets.all(isMobile ? 2 : 2),
      child: Row(
        children: [
          // Customer and Payment buttons
          Expanded(
            flex: 1,
            child: Column(
              children: [
                Expanded(
                  child: _buildCustomerButton(isMobile),
                ),
                SizedBox(height: isMobile ? 4 : 8),
                Expanded(
                  child: _buildKey(
                    'Payment',
                    onTap: onPaymentPressed,
                    icon: Icons.payment,
                    isActionKey: true,
                    isMobile: isMobile,
                  ),
                ),
              ],
            ),
          ),
          SizedBox(width: isMobile ? 4 : 8),
          // Number pad
          Expanded(
            flex: 2,
            child: Column(
              children: [
                _buildNumberRow(['1', '2', '3', 'Qty'], isMobile),
                SizedBox(height: isMobile ? 2 : 4),
                _buildNumberRow(['4', '5', '6', 'Disc'], isMobile),
                SizedBox(height: isMobile ? 2 : 4),
                _buildNumberRow(['7', '8', '9', 'Price'], isMobile),
                SizedBox(height: isMobile ? 2 : 4),
                _buildNumberRow(['', '0', '', 'Del'], isMobile),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildNumberRow(List<String> keys, bool isMobile) {
    return Expanded(
      child: Row(
        children: keys.asMap().entries.map((entry) {
          int index = entry.key;
          String key = entry.value;
          
          return Expanded(
            child: Row(
              children: [
                if (index > 0) SizedBox(width: isMobile ? 2 : 4),
                Expanded(
                  child: _buildNumberKey(key, isMobile),
                ),
              ],
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildNumberKey(String key, bool isMobile) {
    if (key.isEmpty) {
      return Container(); // Empty space
    }

    VoidCallback? onTap;
    bool isActionKey = false;
    bool isDeleteKey = false;

    switch (key) {
      case 'Qty':
        onTap = onQtyPressed;
        isActionKey = true;
        break;
      case 'Disc':
        onTap = onDiscPressed;
        isActionKey = true;
        break;
      case 'Price':
        onTap = onPricePressed;
        isActionKey = true;
        break;
      case 'Del':
        onTap = onDelPressed;
        isDeleteKey = true;
        break;
      default:
        onTap = () => onNumberPressed(key);
        break;
    }

    return _buildKey(
      key,
      onTap: onTap,
      isActionKey: isActionKey,
      isDeleteKey: isDeleteKey,
      isMobile: isMobile,
    );
  }

  Widget _buildCustomerButton(bool isMobile) {
    return InkWell(
      onTap: onCustomerPressed,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: Colors.grey.shade300),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.05),
              offset: const Offset(1, 1),
              blurRadius: 2,
            ),
          ],
        ),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.person,
                size: isMobile ? 20 : 24,
                color: const Color.fromARGB(255, 71, 1, 1),
              ),
              const SizedBox(height: 2),
              if (_customerName?.isNotEmpty ?? false)
                Text(
                  _customerName!,
                  style: TextStyle(
                    fontSize: isMobile ? 12 : 14,
                    fontWeight: FontWeight.w500,
                    color: const Color.fromARGB(255, 71, 1, 1),
                  ),
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                )
              else
                Text(
                  'Customer',
                  style: TextStyle(
                    fontSize: isMobile ? 12 : 14,
                    fontWeight: FontWeight.w600,
                    color: const Color.fromARGB(255, 71, 1, 1),
                  ),
                ),
              if (_customerPhone?.isNotEmpty ?? false)
                Text(
                  _customerPhone!,
                  style: TextStyle(
                    fontSize: isMobile ? 10 : 12,
                    color: Colors.black54,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildKey(
    String label, {
    VoidCallback? onTap,
    IconData? icon,
    bool isActionKey = false,
    bool isDeleteKey = false,
    required bool isMobile,
  }) {
    Color bgColor = Colors.white;
    Color fgColor = const Color.fromARGB(255, 71, 1, 1);

    if (isActionKey) {
      bgColor = const Color(0xFF0592A5);
      fgColor = Colors.white;
    } else if (isDeleteKey) {
      bgColor = Colors.red.shade600;
      fgColor = Colors.white;
    }

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: Colors.grey.shade300),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.05),
              offset: const Offset(1, 1),
              blurRadius: 2,
            ),
          ],
        ),
        child: Center(
          child: icon != null
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(icon, size: isMobile ? 16 : 20, color: fgColor),
                    if (label.isNotEmpty) const SizedBox(height: 2),
                    if (label.isNotEmpty)
                      Text(
                        label,
                        style: TextStyle(
                          fontSize: isMobile ? 10 : 12,
                          fontWeight: FontWeight.w600,
                          color: fgColor,
                        ),
                      ),
                  ],
                )
              : Text(
                  label,
                  style: TextStyle(
                    fontSize: isMobile ? 14 : 16,
                    fontWeight: FontWeight.w600,
                    color: fgColor,
                  ),
                ),
        ),
      ),
    );
  }

Widget _buildTotalSection(
    double subtotal, double totalWithGst, double discountAmount,
    {required bool isMobile}) {
  // ✅ Correct GST calculation (use gst from item × quantity)
  double totalGst = widget.cart.fold(0.0, (sum, item) {
    double gst = (item['gst'] ?? 0.0).toDouble();
    int quantity = (item['quantity'] ?? 1).toInt();
    return sum + (gst * quantity);
  });

  // ✅ Net total = subtotal - discount + GST
  final netTotal =
      (subtotal + totalGst - discountAmount).toStringAsFixed(2);

  return Container(
    margin: EdgeInsets.all(isMobile ? 2 : 2),
    decoration: BoxDecoration(
      gradient: const LinearGradient(
        colors: [
          Color.fromARGB(255, 66, 97, 235),
          Color.fromARGB(255, 122, 56, 187),
        ],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ),
      borderRadius: BorderRadius.circular(16),
      boxShadow: [
        BoxShadow(
          color: Colors.black.withOpacity(0.3),
          blurRadius: 8,
          offset: const Offset(0, 4),
        ),
      ],
    ),
    child: Padding(
      padding: EdgeInsets.all(isMobile ? 11 : 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header
          Row(
            children: [
              Icon(
                Icons.receipt_long,
                color: Colors.white,
                size: isMobile ? 18 : 20,
              ),
              const SizedBox(width: 8),
              Text(
                'Order Summary',
                style: TextStyle(
                  fontSize: isMobile ? 16 : 16,
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                ),
              ),
            ],
          ),
          Container(
            height: 1,
            color: Colors.white.withOpacity(0.3),
          ),

          // Items count
          _buildTotalRow(
            '🛒 Items',
            '${widget.cart.length}',
            isMobile: isMobile,
            isHighlight: false,
          ),

          // Subtotal
          _buildTotalRow(
            'Subtotal',
            '₹${subtotal.toStringAsFixed(2)}',
            isMobile: isMobile,
            isHighlight: false,
          ),

          // Discount (if applicable)
          if (discountAmount > 0) ...[
            _buildTotalRow(
              'Discount (${widget.discountPercent.toStringAsFixed(0)}%)',
              '-₹${discountAmount.toStringAsFixed(2)}',
              isMobile: isMobile,
              isHighlight: false,
              color: const Color(0xFFFFD700),
            ),
          ],

          // GST
          _buildTotalRow(
            'Tax (GST)',
            '₹${totalGst.toStringAsFixed(2)}',
            isMobile: isMobile,
            isHighlight: false,
            color: const Color.fromARGB(255, 117, 223, 245),
          ),

          // Divider
          Container(
            height: 1,
            color: Colors.white.withOpacity(0.3),
          ),
          const SizedBox(height: 2),

          // Total Amount - Highlighted
          Container(
            width: double.infinity,
            padding: EdgeInsets.symmetric(
              horizontal: isMobile ? 12 : 16,
              vertical: isMobile ? 3 : 3,
            ),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [
                  Color(0xFFFFD700),
                  Color(0xFFFFC107),
                  Color(0xFFFFB300),
                ],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(12),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.2),
                  blurRadius: 6,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Total Amount',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: isMobile ? 16 : 18,
                    color: Colors.black87,
                  ),
                ),
                Text(
                  '₹$netTotal',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: isMobile ? 18 : 22,
                    color: Colors.black87,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}


Widget _buildMobileTotalSection(
  double subtotal,
  double totalWithGst,
  double discountAmount, {
  required bool isMobile,
}) {
double totalGst = widget.cart.fold(0.0, (sum, item) {
  double price = (item['price'] ?? 0.0).toDouble();
  double gstRate = (item['gstRate'] ?? 0.0).toDouble();
  int quantity = (item['quantity'] ?? 1).toInt();

  return sum + (price * gstRate / 100) * quantity;
});
  final netTotal =
      (subtotal + totalGst - discountAmount).toStringAsFixed(2);

  return Container(
    // 👈 fixed height
    margin: const EdgeInsets.all(2),
    decoration: BoxDecoration(
      gradient: const LinearGradient(
           colors: [
              Color.fromARGB(255, 88, 115, 233),
              Color(0xFF764ba2),
            ],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ),
      borderRadius: BorderRadius.circular(16),
      boxShadow: [
        BoxShadow(
          color: Colors.black.withOpacity(0.3),
          blurRadius: 8,
          offset: const Offset(0, 4),
        ),
      ],
    ),
    child: Padding(
      padding: const EdgeInsets.all(8),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.spaceBetween, // 👈 pushes Total down
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 🔹 Top Section (Header + Details)
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header
            
            
              // Items count
              _buildTotalRow(
                '🛒 Items',
                '${widget.cart.length}',
                isMobile: isMobile,
                isHighlight: false,
              ),
        

              // Subtotal
              _buildTotalRow(
                'Subtotal',
                '₹${subtotal.toStringAsFixed(2)}',
                isMobile: isMobile,
                isHighlight: false,
              ),

              // Discount
              if (discountAmount > 0) ...[
               
                _buildTotalRow(
                  'Discount (${widget.discountPercent.toStringAsFixed(0)}%)',
                  '-₹${discountAmount.toStringAsFixed(2)}',
                  isMobile: isMobile,
                  isHighlight: false,
                  color: const Color(0xFFFFD700),
                ),
              ],

             

              // GST
              _buildTotalRow(
                'Tax (GST)',
                '₹${totalGst.toStringAsFixed(2)}',
                isMobile: isMobile,
                isHighlight: false,
                color: const Color.fromARGB(255, 117, 223, 245),
              ),
            ],
          ),
   Container(
              height: 1,
              color: Colors.white.withOpacity(0.3),
            ),
          // 🔹 Bottom Section (Total Highlighted)
          Container(
            width: double.infinity,
            padding: EdgeInsets.symmetric(
              horizontal: isMobile ? 12 : 16,
              vertical: isMobile ? 2 : 2,
            ),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [
                  Color(0xFFFFD700),
                  Color(0xFFFFC107),
                  Color(0xFFFFB300),
                ],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(12),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.2),
                  blurRadius: 6,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Total Amount',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: isMobile ? 15 : 15,
                    color: Colors.black87,
                  ),
                ),
                Text(
                  '₹$netTotal',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: isMobile ? 16 : 16,
                    color: Colors.black87,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

  Widget _buildTotalRow(
    String label,
    String value, {
    required bool isMobile,
    required bool isHighlight,
    Color? color,
  }) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: isMobile ? 13 : 15,
            color: color ?? Colors.white,
            fontWeight: isHighlight ? FontWeight.bold : FontWeight.normal,
          ),
        ),
        Text(
          value,
          style: TextStyle(
            fontWeight: FontWeight.w600,
            fontSize: isMobile ? 14 : 16,
            color: color ?? Colors.white,
          ),
        ),
      ],
    );
  }

  Widget _buildTableCell(
    String text, {
    required int flex,
    TextStyle? style,
  }) {
    return Expanded(
      flex: flex,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          border: Border(
            right: BorderSide(color: Colors.grey.shade300, width: 0.5),
          ),
        ),
        child: Text(
          text,
          style: style ??
              const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w500,
                fontFamily: "Arial",
              ),
          overflow: TextOverflow.ellipsis,
        ),
      ),
    );
  }

  Widget _buildTableCellWidget(
    Widget child, {
    required int flex,
  }) {
    return Expanded(
      flex: flex,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          border: Border(
            right: BorderSide(color: Colors.grey.shade300, width: 0.5),
          ),
        ),
        child: Center(child: child),
      ),
    );
  }
}