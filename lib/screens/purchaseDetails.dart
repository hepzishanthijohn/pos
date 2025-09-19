import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:rcspos/localdb/purchaseDbHelper.dart';

// Enhanced styling constants
const sectionStyle = TextStyle(
  fontSize: 18, 
  fontWeight: FontWeight.w600, 
  color: Color(0xFF1B4332),
  letterSpacing: 0.5
);

const labelStyle = TextStyle(
  fontSize: 12, 
  color: Color(0xFF6C757D), 
  fontWeight: FontWeight.w500,
  letterSpacing: 0.3
);

const valueStyle = TextStyle(
  fontSize: 14, 
  color: Color(0xFF212529),
  fontWeight: FontWeight.w500
);

const summaryLabelStyle = TextStyle(
  fontSize: 15, 
  color: Color(0xFF495057),
  fontWeight: FontWeight.w500
);

const summaryValueStyle = TextStyle(
  fontSize: 15, 
  color: Color(0xFF212529), 
  fontWeight: FontWeight.w600
);

const grandTotalLabelStyle = TextStyle(
  fontSize: 20, 
  color: Color(0xFF1B4332), 
  fontWeight: FontWeight.bold,
  letterSpacing: 0.5
);

const grandTotalValueStyle = TextStyle(
  fontSize: 22, 
  color: Color(0xFF1B4332), 
  fontWeight: FontWeight.bold,
  letterSpacing: 0.5
);

// Enhanced table styling
Widget _tableHeader(String text) => Container(
  padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
  decoration: BoxDecoration(
    color: const Color(0xFFF8F9FA),
    border: Border(
      bottom: BorderSide(color: Colors.grey[300]!, width: 1),
    ),
  ),
  child: Align(
    alignment: Alignment.centerLeft, // left align header text
    child: Text(
      text, 
      style: const TextStyle(
        fontWeight: FontWeight.w600, 
        color: Color(0xFF495057),
        fontSize: 13,
        letterSpacing: 0.3,
      ),
    ),
  ),
);

Widget _tableCell(String text) => Container(
  padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
  decoration: BoxDecoration(
    border: Border(
      bottom: BorderSide(color: Colors.grey[200]!, width: 0.5),
    ),
  ),
  child: Align(
    alignment: Alignment.centerLeft, // everything left-aligned
    child: Text(
      text,
      style: const TextStyle(
        fontSize: 13,
        color: Color(0xFF212529),
        fontWeight: FontWeight.w400,
      ),
    ),
  ),
);

class PurchaseDetailsPage extends StatefulWidget {
  final String orderId;
  const PurchaseDetailsPage({Key? key, required this.orderId}) : super(key: key);

  @override
  State<PurchaseDetailsPage> createState() => _PurchaseDetailsPageState();
}

class _PurchaseDetailsPageState extends State<PurchaseDetailsPage> {
  Map<String, dynamic>? purchase;
  List<Map<String, dynamic>> items = [];

  @override
  void initState() {
    super.initState();
    _loadPurchaseData();
  }

  Future<void> _loadPurchaseData() async {
    final dbHelper = PurchaseDBHelper();
    final result = await dbHelper.getPurchaseByOrderId(widget.orderId);
    if (result != null) {
      setState(() {
        purchase = result['purchase'];
        items = List<Map<String, dynamic>>.from(result['items']);
      });
    } else {
      debugPrint("❌ No purchase found for Order ID: ${widget.orderId}");
    }
  }

  String _format(dynamic value) {
    try {
      return (value ?? 0.0).toStringAsFixed(2);
    } catch (_) {
      return "0.00";
    }
  }

  Widget _buildPurchaseSummaryCard() {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [Colors.white, const Color(0xFFF8F9FA)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.08),
            blurRadius: 20,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFF1B4332), Color(0xFF2D6A4F)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(12),
              ),
              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 24),
              child: Row(
                children: [
                  const Icon(Icons.receipt_long, color: Colors.white, size: 20),
                  const SizedBox(width: 8),
                  const Text(
                    "Purchase Summary",
                    style: TextStyle(
                      fontSize: 18, 
                      fontWeight: FontWeight.w600, 
                      color: Colors.white,
                      letterSpacing: 0.3
                    ),
                  ),
                  const Spacer(),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.2),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      "#${widget.orderId}",
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w500
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            
            // Responsive row layout for order info
            LayoutBuilder(
              builder: (context, constraints) {
                if (constraints.maxWidth > 600) {
                  // Desktop: 3 columns
                  return Row(
                    children: [
                      Expanded(child: _buildInfoColumn("Order ID", purchase!['order_id'] ?? "--")),
                      Expanded(child: _buildInfoColumn("Date & Time", DateFormat('dd MMM yyyy, hh:mm a').format(DateTime.parse(purchase!['purchase_date'])))),
                      Expanded(child: _buildStatusColumn()),
                    ],
                  );
                } else if (constraints.maxWidth > 400) {
                  // Tablet: 2 rows with 2 columns each
                  return Column(
                    children: [
                      Row(
                        children: [
                          Expanded(child: _buildInfoColumn("Order ID", purchase!['order_id'] ?? "--")),
                          Expanded(child: _buildInfoColumn("Date & Time", DateFormat('dd MMM yyyy, hh:mm a').format(DateTime.parse(purchase!['purchase_date'])))),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(child: _buildStatusColumn()),
                          const Expanded(child: SizedBox()), // Empty space for alignment
                        ],
                      ),
                    ],
                  );
                } else {
                  // Mobile: Stack vertically
                  return Column(
                    children: [
                      _buildInfoColumn("Order ID", purchase!['order_id'] ?? "--"),
                      const SizedBox(height: 16),
                      _buildInfoColumn("Date & Time", DateFormat('dd MMM yyyy, hh:mm a').format(DateTime.parse(purchase!['purchase_date']))),
                      const SizedBox(height: 16),
                      _buildStatusColumn(),
                    ],
                  );
                }
              },
            ),
            
            const SizedBox(height:0),
            const Divider(color: Color(0xFFE9ECEF)),
            const SizedBox(height: 1),
            
            Text("Customer Information", style: sectionStyle.copyWith(fontSize: 16)),
            const SizedBox(height: 5),
            
            // Responsive supplier info
            LayoutBuilder(
              builder: (context, constraints) {
                if (constraints.maxWidth > 500) {
                  return Row(
                    children: [
                      Expanded(child: _buildInfoColumn("Customer Name", purchase!['supplier_name'] ?? '--')),
                      Expanded(child: _buildInfoColumn("Contact Number", purchase!['supplier_phone'] ?? "Not provided")),
                    ],
                  );
                } else {
                  return Column(
                    children: [
                      _buildInfoColumn("Supplier Name", purchase!['supplier_name'] ?? '--'),
                      const SizedBox(height: 16),
                      _buildInfoColumn("Contact Number", purchase!['supplier_phone'] ?? "Not provided"),
                    ],
                  );
                }
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildInfoColumn(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: labelStyle),
        const SizedBox(height: 4),
        Text(value, style: valueStyle),
      ],
    );
  }

  Widget _buildStatusColumn() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text("Status", style: labelStyle),
        const SizedBox(height: 4),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 0),
          decoration: BoxDecoration(
            color: purchase!['status'] == 'completed' 
                ? const Color(0xFF28A745) 
                : const Color(0xFFFFC107),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Text(
            purchase!['status'].toString().toUpperCase(),
            style: const TextStyle(
              color: Colors.white, 
              fontWeight: FontWeight.w600,
              fontSize: 12,
              letterSpacing: 0.5
            ),
          ),
        ),
      ],
    );
  }



  Widget _buildItemsCard() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.08),
            blurRadius: 20,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [Color(0xFF1B4332), Color(0xFF2D6A4F)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
            ),
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 24),
            child: Row(
              children: [
                const Icon(Icons.inventory_2, color: Colors.white, size: 20),
                const SizedBox(width: 8),
                const Text(
                  "Purchase Items",
                  style: TextStyle(
                    fontSize: 18, 
                    fontWeight: FontWeight.w600, 
                    color: Colors.white,
                    letterSpacing: 0.3
                  ),
                ),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(0.2),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    "${items.length} items",
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w500
                    ),
                  ),
                ),
              ],
            ),
          ),
          
          // Table layout for items
          Padding(
            padding: const EdgeInsets.all(2.0),
            child: Table(
              border: TableBorder(
                horizontalInside: BorderSide(color: Colors.grey[200]!, width: 1),
              ),
              columnWidths: const {
                0: FlexColumnWidth(1),
                1: FlexColumnWidth(4),
                2: FlexColumnWidth(2),
                3: FlexColumnWidth(2.5),
                4: FlexColumnWidth(2.5),
              },
              children: [
                TableRow(
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8F9FA),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  children: [
                     _tableHeader("S.No"),
                    _tableHeader("Product Name"),
                    _tableHeader("Quantity"),
                    _tableHeader("Unit Price"),
                    _tableHeader("Total Amount"),
                  ],
                ),
                ...items.asMap().entries.map((entry) {
                final index = entry.key + 1; // Serial number starts from 1
                final item = entry.value;
                return TableRow(
                  children: [
                    _tableCell(index.toString()),
                    _tableCell(item['product_name'].toString()),
                    _tableCell(item['quantity'].toString()),
                    _tableCell("₹${(item['price_per_unit'] ?? 0.0).toStringAsFixed(2)}"),
                    _tableCell("₹${(item['item_total'] ?? 0.0).toStringAsFixed(2)}"),
                  ],
                );
              }).toList(),
              ],
            ),
          ),
        ],
      ),
    );
  }



  Widget _buildFinancialSummaryCard() {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [Colors.white, const Color(0xFFF8F9FA)],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.08),
            blurRadius: 20,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFF1B4332).withOpacity(0.1),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(
                    Icons.summarize,
                    color: Color(0xFF1B4332),
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                Text("Order Summary", style: sectionStyle),
              ],
            ),
            const SizedBox(height: 10),
            
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xFFF8F9FA),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.grey[200]!),
              ),
              child: Column(
                children: [
                  _buildSummaryRow("Total Items", "${purchase!['total_items_qty'] ?? '--'} items"),
                
                  const Divider(height: 20, color: Color(0xFFE9ECEF)),
                  _buildSummaryRow("SGST (5%)", "₹${_format(purchase!['sgst_amount'])}"),
                  _buildSummaryRow("CGST (5%)", "₹${_format(purchase!['cgst_amount'])}"),
 
                  const Divider(height: 20, color: Color(0xFFE9ECEF)),
                                   _buildSummaryRow("Total Tax", "₹${_format(purchase!['total_tax_amount'])}", isHighlighted: true),
                    _buildSummaryRow("Subtotal", "₹${_format(purchase!['total_amount'] - (purchase!['total_tax_amount'] ?? 0))}", isHighlighted: true),
                  
                ],
              ),
            ),
            
            const SizedBox(height: 20),
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFF1B4332), Color(0xFF2D6A4F)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text("Grand Total", style: TextStyle(
                    fontSize: 20,
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 0.5
                  )),
                  Text(
                    "₹${_format(purchase!['total_amount'])}",
                    style: const TextStyle(
                      fontSize: 24,
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 0.5
                    )
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSummaryRow(String label, String value, {bool isHighlighted = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label, 
            style: isHighlighted 
                ? summaryLabelStyle.copyWith(fontWeight: FontWeight.w600)
                : summaryLabelStyle
          ),
          Text(
            value, 
            style: isHighlighted 
                ? summaryValueStyle.copyWith(color: const Color(0xFF1B4332))
                : summaryValueStyle
          ),
        ],
      ),
    );
  }

  Widget _buildLeftColumn() {
    return Column(
      children: [
        _buildPurchaseSummaryCard(),
        const SizedBox(height: 16),
        _buildItemsCard(),
      ],
    );
  }

  Widget _buildRightColumn() {
    return Column(
      children: [
        _buildFinancialSummaryCard(),
      ],
    );
  }

  Widget _buildDesktopLayout() {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Left side - Purchase Summary & Items (70% width)
          Expanded(
            flex: 7,
            child: _buildLeftColumn(),
          ),
          const SizedBox(width: 16),
          // Right side - Financial Summary (30% width)
          Expanded(
            flex: 3,
            child: _buildRightColumn(),
          ),
        ],
      ),
    );
  }

  Widget _buildMobileLayout() {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          _buildPurchaseSummaryCard(),
          const SizedBox(height: 16),
          _buildFinancialSummaryCard(),
          const SizedBox(height: 16),
          _buildItemsCard(),
        ],
      ),
    );
  }

  Widget _buildLoadingState() {
    return Scaffold(
      backgroundColor: const Color(0xFFF5F5F5),
      appBar: _buildAppBar(),
      body: const Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            CircularProgressIndicator(
              valueColor: AlwaysStoppedAnimation<Color>(Color(0xFF1B4332)),
            ),
            SizedBox(height: 16),
            Text(
              "Loading order details...",
              style: TextStyle(
                color: Color(0xFF6C757D),
                fontSize: 16,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildNoDataState() {
    return Scaffold(
      backgroundColor: const Color(0xFFF5F5F5),
      appBar: _buildAppBar(),
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.receipt_long_outlined,
              size: 80,
              color: Colors.grey[400],
            ),
            const SizedBox(height: 20),
            Text(
              "Order Not Found",
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w600,
                color: Colors.grey[700],
              ),
            ),
            const SizedBox(height: 8),
            Text(
              "No details found for this order.",
              style: TextStyle(
                fontSize: 14,
                color: Colors.grey[600],
              ),
            ),
          ],
        ),
      ),
    );
  }

  PreferredSizeWidget _buildAppBar() {
    return AppBar(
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
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
            child: Row(
              children: [
                IconButton(
                  icon: const Icon(Icons.arrow_back_ios, color: Colors.white, size: 22),
                  onPressed: () => Navigator.pop(context),
                ),
                const Text(
                  'Order Details',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 0.5,
                  ),
                ),
                 ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (purchase == null) {
      return _buildNoDataState();
    }

    return Scaffold(
      backgroundColor: const Color(0xFFF5F5F5),
      appBar: _buildAppBar(),
      body: SafeArea(
        child: SingleChildScrollView(
          physics: const BouncingScrollPhysics(),
          child: LayoutBuilder(
            builder: (context, constraints) {
              // Use desktop layout for screens wider than 900px
              if (constraints.maxWidth > 900) {
                return _buildDesktopLayout();
              } else {
                return _buildMobileLayout();
              }
            },
          ),
        ),
      ),
    );
  }
}