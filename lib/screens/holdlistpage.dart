import 'package:flutter/material.dart';
import 'package:rcspos/localdb/HeldOrderSQLiteHelper.dart';
import 'package:rcspos/screens/paymentpage.dart';
import 'package:intl/intl.dart';

class HoldListPage extends StatefulWidget {
  const HoldListPage({Key? key}) : super(key: key);

  @override
  State<HoldListPage> createState() => _HoldListPageState();
}

class _HoldListPageState extends State<HoldListPage> {
  final heldOrderHelper = HeldOrderSQLiteHelper.instance;
  List<Map<String, dynamic>> allHeldOrders = []; // Store all orders
  bool isLoading = true;
  String searchQuery = '';
  Set<String> expandedOrders = {};
  
  // Pagination variables
  final int itemsPerPage = 10;
  int currentPage = 1; // Start from page 1
  final ScrollController _scrollController = ScrollController();
  DateTime? selectedDate;

  @override
  void initState() {
    super.initState();
    _loadHeldOrders();
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _loadHeldOrders() async {
    setState(() {
      isLoading = true;
      currentPage = 1; // Reset to first page
    });
    
    await heldOrderHelper.init();
    final orders = heldOrderHelper.getHeldOrders();
    
    setState(() {
      allHeldOrders = orders;
      isLoading = false;
    });
  }

  void _goToPage(int page) {
    setState(() {
      currentPage = page;
    });
    // Scroll to top when changing pages
    _scrollController.animateTo(
      0,
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeInOut,
    );
  }

  

  Widget _buildPaginationControls() {
    if (totalPages <= 1) return const SizedBox.shrink();

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.05),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        children: [
          // Previous button
          IconButton(
            onPressed: currentPage > 1 ? _goToPreviousPage : null,
            icon: const Icon(Icons.chevron_left),
            style: IconButton.styleFrom(
              backgroundColor: currentPage > 1 ? Colors.blue[50] : Colors.grey[100],
              foregroundColor: currentPage > 1 ? Colors.blue[700] : Colors.grey[400],
            ),
          ),
          
          const SizedBox(width: 16),
          
          // Page numbers
          Expanded(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: _buildPageNumbers(),
            ),
          ),
          
          const SizedBox(width: 16),
          
          // Next button
          IconButton(
            onPressed: currentPage < totalPages ? _goToNextPage : null,
            icon: const Icon(Icons.chevron_right),
            style: IconButton.styleFrom(
              backgroundColor: currentPage < totalPages ? Colors.blue[50] : Colors.grey[100],
              foregroundColor: currentPage < totalPages ? Colors.blue[700] : Colors.grey[400],
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _buildPageNumbers() {
    List<Widget> pages = [];
    int startPage = 1;
    int endPage = totalPages;
    
    // Show max 5 page numbers
    if (totalPages > 5) {
      if (currentPage <= 3) {
        endPage = 5;
      } else if (currentPage >= totalPages - 2) {
        startPage = totalPages - 4;
      } else {
        startPage = currentPage - 2;
        endPage = currentPage + 2;
      }
    }

    // First page + ellipsis
    if (startPage > 1) {
      pages.add(_buildPageButton(1));
      if (startPage > 2) {
        pages.add(const Text('...', style: TextStyle(color: Colors.grey)));
      }
    }

    // Page numbers
    for (int i = startPage; i <= endPage; i++) {
      pages.add(_buildPageButton(i));
    }

    // Ellipsis + last page
    if (endPage < totalPages) {
      if (endPage < totalPages - 1) {
        pages.add(const Text('...', style: TextStyle(color: Colors.grey)));
      }
      pages.add(_buildPageButton(totalPages));
    }

    return pages;
  }

  Widget _buildPageButton(int pageNumber) {
    final isCurrentPage = pageNumber == currentPage;
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 4),
      child: InkWell(
        onTap: () => _goToPage(pageNumber),
        borderRadius: BorderRadius.circular(8),
        child: Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: isCurrentPage ? Colors.blue[600] : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: isCurrentPage ? Colors.blue[600]! : Colors.grey[300]!,
            ),
          ),
          child: Center(
            child: Text(
              pageNumber.toString(),
              style: TextStyle(
                color: isCurrentPage ? Colors.white : Colors.grey[700],
                fontWeight: isCurrentPage ? FontWeight.bold : FontWeight.normal,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPageInfo() {
    if (filteredOrders.isEmpty) return const SizedBox.shrink();
    
    final startItem = (currentPage - 1) * itemsPerPage + 1;
    final endItem = (currentPage * itemsPerPage > filteredOrders.length) 
        ? filteredOrders.length 
        : currentPage * itemsPerPage;
    
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
      child: Text(
        'Showing $startItem-$endItem of ${filteredOrders.length} orders',
        style: TextStyle(
          color: Colors.grey[600],
          fontSize: 14,
        ),
        textAlign: TextAlign.center,
      ),
    );
  }

  void _goToNextPage() {
    if (currentPage < totalPages) {
      _goToPage(currentPage + 1);
    }
  }

  void _goToPreviousPage() {
    if (currentPage > 1) {
      _goToPage(currentPage - 1);
    }
  }

  void _toggleExpansion(String holdId) {
    setState(() {
      if (expandedOrders.contains(holdId)) {
        expandedOrders.remove(holdId);
      } else {
        expandedOrders.add(holdId);
      }
    });
  }

  String _anotherformatDateTime(String timestamp) {
    try {
      final dateTime = DateTime.parse(timestamp);
      final formatter = DateFormat('dd/MM/yyyy h:mm a');
      return formatter.format(dateTime);
    } catch (e) {
      return timestamp;
    }
  }

  void _onSelectHeldOrder(Map<String, dynamic> order) async {
    // Instead of navigating to PaymentPage, pop with the selected order data
    Navigator.of(context).pop(order);
  }

  void _deleteOrder(String holdId) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: Colors.red.withOpacity(0.1),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Icon(Icons.delete_forever, color: Colors.red, size: 24),
            ),
            const SizedBox(width: 12),
            const Text('Delete Order', style: TextStyle(fontWeight: FontWeight.bold)),
          ],
        ),
        content: const Text(
          'This action cannot be undone. Are you sure you want to delete this held order?',
          style: TextStyle(fontSize: 16, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text('Cancel', style: TextStyle(color: Colors.grey[600])),
          ),
          ElevatedButton(
            onPressed: () {
              heldOrderHelper.deleteHeldOrder(holdId);
              setState(() {
                allHeldOrders.removeWhere((order) => order['hold_id'] == holdId);
                expandedOrders.remove(holdId);
                // Adjust current page if needed
                if (currentPageOrders.isEmpty && currentPage > 1) {
                  currentPage--;
                }
              });
              Navigator.pop(context);
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: const Row(
                    children: [
                      Icon(Icons.check_circle, color: Colors.white),
                      SizedBox(width: 8),
                      Text('Order deleted successfully'),
                    ],
                  ),
                  backgroundColor: Colors.green[600],
                  behavior: SnackBarBehavior.floating,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
              );
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
  }

  String _formatDateTime(String timestamp) {
    try {
      final dateTime = DateTime.parse(timestamp);
      final now = DateTime.now();
      final difference = now.difference(dateTime);

      if (difference.inDays > 0) {
        return '${difference.inDays}d ago';
      } else if (difference.inHours > 0) {
        return '${difference.inHours}h ago';
      } else if (difference.inMinutes > 0) {
        return '${difference.inMinutes}m ago';
      }
      return 'Now';
    } catch (e) {
      return timestamp;
    }
  }

  // Get filtered orders based on search
  List<Map<String, dynamic>> get filteredOrders {
    if (searchQuery.isEmpty) return allHeldOrders;
    return allHeldOrders.where((order) {
      final customerName = (order['customer_name'] ?? '').toString().toLowerCase();
      final customerPhone = (order['customer_phone'] ?? '').toString().toLowerCase();
      final query = searchQuery.toLowerCase();
      return customerName.contains(query) || customerPhone.contains(query);
    }).toList();
  }

  // Get total number of pages
  int get totalPages {
    return (filteredOrders.length / itemsPerPage).ceil();
  }

  // Get orders for current page
  List<Map<String, dynamic>> get currentPageOrders {
    final filtered = filteredOrders;
    final startIndex = (currentPage - 1) * itemsPerPage;
    final endIndex = startIndex + itemsPerPage;
    
    if (startIndex >= filtered.length) return [];
    
    return filtered.sublist(
      startIndex,
      endIndex > filtered.length ? filtered.length : endIndex
    );
  }

  void _onSearchChanged(String value) {
    setState(() {
      searchQuery = value;
      currentPage = 1; // Reset to first page on search
    });
  }

  Widget _buildItemsList(List<Map<String, dynamic>> cart) {
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.grey[50],
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.grey[200]!),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.shopping_cart_outlined, 
                   size: 18, color: Colors.grey[600]),
              const SizedBox(width: 8),
              Text(
                'Order Items (${cart.length})',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: Colors.grey[700],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ...cart.asMap().entries.map((entry) {
            final index = entry.key;
            final item = entry.value;
            
            final productName = (item['display_name'] ?? item['name'] ?? 'Item ${index + 1}').toString();
            final quantity = (item['quantity'] as num?)?.toInt() ?? 1;
            final displayPrice = (item['display_price'] as num?)?.toDouble() ?? 0.0;
            final shopPrice = (item['shop_price'] as num?)?.toDouble() ?? 0.0;
            final listPrice = (item['list_price'] as num?)?.toDouble() ?? 0.0;
            
            final price = displayPrice > 0 ? displayPrice : (shopPrice > 0 ? shopPrice : listPrice);
            final total = price * quantity;

            return Container(
              padding: const EdgeInsets.symmetric(vertical: 8),
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(color: Colors.grey[200]!),
                ),
              ),
              child: Row(
                children: [
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: Colors.blue[50],
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Center(
                      child: Text(
                        '$quantity',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: Colors.blue[700],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          productName,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF374151),
                          ),
                        ),
                        if (price > 0)
                          Text(
                            '₹${price.toStringAsFixed(2)} each',
                            style: TextStyle(
                              fontSize: 12,
                              color: Colors.grey[500],
                            ),
                          ),
                      ],
                    ),
                  ),
                  Text(
                    '₹${total.toStringAsFixed(2)}',
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF059669),
                    ),
                  ),
                ],
              ),
            );
          }).toList(),
        ],
      ),
    );
  }



  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      body: CustomScrollView(
        controller: _scrollController,
        slivers: [
          // Custom App Bar
          SliverAppBar(
            floating: false,
            pinned: true,
            elevation: 0,
            backgroundColor: Colors.transparent,
            iconTheme: const IconThemeData(color: Colors.white),
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Held Orders',
                  style: TextStyle(
                    fontFamily: 'Arial',
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 18,
                  ),
                ),
                Text(
                  '${allHeldOrders.length} orders on hold',
                  style: TextStyle(
                    fontFamily: 'Arial',
                    color: Colors.white.withOpacity(0.9),
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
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
            actions: [
              IconButton(
                onPressed: _loadHeldOrders,
                icon: const Icon(Icons.refresh_rounded, color: Colors.white),
              ),
            ],
          ),

          // Search Bar
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24,10,24,18),
              child: Container(
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.3),
                      blurRadius: 16,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: TextField(
                  onChanged: _onSearchChanged,
                  decoration: InputDecoration(
                    hintText: 'Search by customer name or phone...',
                    prefixIcon: Icon(Icons.search_rounded, color: Colors.grey[400]),
                    border: InputBorder.none,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
                    hintStyle: TextStyle(color: Colors.grey[500], fontSize: 16),
                  ),
                ),
              ),
            ),
          ),

          // Content
          if (isLoading)
            const SliverFillRemaining(
              child: Center(child: CircularProgressIndicator()),
            )
                      else if (currentPageOrders.isEmpty)
            SliverFillRemaining(
              child: Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(32),
                      decoration: BoxDecoration(
                        color: Colors.grey[100],
                        borderRadius: BorderRadius.circular(24),
                      ),
                      child: Icon(
                        searchQuery.isEmpty ? Icons.receipt_long_outlined : Icons.search_off,
                        size: 64,
                        color: Colors.grey[400],
                      ),
                    ),
                    const SizedBox(height: 24),
                    Text(
                      searchQuery.isEmpty ? 'No Held Orders' : 'No Results Found',
                      style: const TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF475569),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      searchQuery.isEmpty
                          ? 'All held orders will appear here'
                          : 'Try adjusting your search terms',
                      style: TextStyle(
                        fontSize: 16,
                        color: Colors.grey[500],
                      ),
                    ),
                  ],
                ),
              ),
            )
                      else
            SliverList(
              delegate: SliverChildBuilderDelegate(
                (context, index) {
                  final order = currentPageOrders[index];
                  final holdId = order['hold_id'];
                  final customerName = order['customer_name'] ?? 'Unknown Customer';
                  final customerPhone = order['customer_phone'] ?? '';
                  final totalAmount = (order['total_amount'] as num?)?.toDouble() ?? 0.0;
                  final timestamp = order['timestamp'] ?? '';
                  final cart = List<Map<String, dynamic>>.from(order['cart'] ?? []);
                  final isExpanded = expandedOrders.contains(holdId);

                  return Container(
                    margin: const EdgeInsets.fromLTRB(24, 0, 24, 16),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(20),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.06),
                          blurRadius: 20,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Material(
                      color: Colors.transparent,
                      borderRadius: BorderRadius.circular(20),
                      child: Column(
                        children: [
                          InkWell(
                            borderRadius: BorderRadius.circular(20),
                            onTap: () => _onSelectHeldOrder(order),
                            splashColor: const Color.fromARGB(255, 243, 198, 61),
                            highlightColor: const Color.fromARGB(255, 236, 196, 65),
                            hoverColor: const Color.fromARGB(255, 250, 203, 47),
                            child: Padding(
                              padding: const EdgeInsets.all(10),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  // Header
                                  Row(
                                    children: [
                                      Container(
                                        width: 32,
                                        height: 32,
                                        decoration: BoxDecoration(
                                          gradient: LinearGradient(
                                            colors: [
                                              theme.primaryColor,
                                              theme.primaryColor.withOpacity(0.7),
                                            ],
                                          ),
                                          borderRadius: BorderRadius.circular(20),
                                        ),
                                        child: const Icon(
                                          Icons.person_rounded,
                                          color: Colors.white,
                                          size: 22,
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              customerName,
                                              style: const TextStyle(
                                                fontSize: 16,
                                                fontWeight: FontWeight.bold,
                                                color: Color(0xFF0F172A),
                                              ),
                                            ),
                                            if (customerPhone.isNotEmpty) ...[
                                              const SizedBox(height: 2),
                                              Text(
                                                customerPhone,
                                                style: TextStyle(
                                                  fontSize: 14,
                                                  color: Colors.grey[600],
                                                  fontWeight: FontWeight.w500,
                                                ),
                                              ),
                                            ],
                                          ],
                                        ),
                                      ),
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                        decoration: BoxDecoration(
                                          color: Colors.orange[50],
                                          borderRadius: BorderRadius.circular(20),
                                          border: Border.all(color: Colors.orange[200]!),
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(Icons.pause_circle_filled, 
                                                 size: 16, color: Colors.orange[600]),
                                            const SizedBox(width: 4),
                                            Text(
                                              'HELD',
                                              style: TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.bold,
                                                color: Colors.orange[600],
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),

                                  const SizedBox(height: 6),

                                  // Amount and Items
                                  Container(
                                    padding: const EdgeInsets.all(6),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFF1F5F9),
                                      borderRadius: BorderRadius.circular(16),
                                    ),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                'Total Amount',
                                                style: TextStyle(
                                                  fontSize: 14,
                                                  color: Colors.grey[600],
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                              const SizedBox(height: 4),
                                              Text(
                                                '₹${totalAmount.toStringAsFixed(2)}',
                                                style: const TextStyle(
                                                  fontSize: 18,
                                                  fontWeight: FontWeight.bold,
                                                  color: Color(0xFF059669),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 1),
                                          decoration: BoxDecoration(
                                            color: Colors.white,
                                            borderRadius: BorderRadius.circular(12),
                                            boxShadow: [
                                              BoxShadow(
                                                color: Colors.black.withOpacity(0.05),
                                                blurRadius: 8,
                                                offset: const Offset(0, 2),
                                              ),
                                            ],
                                          ),
                                          child: Column(
                                            children: [
                                              Text(
                                                '${cart.length}',
                                                style: const TextStyle(
                                                  fontSize: 18,
                                                  fontWeight: FontWeight.bold,
                                                  color: Color(0xFF3B82F6),
                                                ),
                                              ),
                                              Text(
                                                'Items',
                                                style: TextStyle(
                                                  fontSize: 12,
                                                  color: Colors.grey[600],
                                                  fontWeight: FontWeight.w500,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),

                                  const SizedBox(height: 0),

                                  // Footer with expand button
                                  Row(
                                    children: [
                                      // View Items Button
                                      ElevatedButton.icon(
                                        onPressed: () => _toggleExpansion(holdId),
                                        icon: Icon(
                                          isExpanded ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down,
                                          size: 18,
                                        ),
                                        label: Text(isExpanded ? 'Hide Items' : 'View Items'),
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: Colors.blue[50],
                                          foregroundColor: Colors.blue[700],
                                          elevation: 0,
                                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(8),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Text(
                                        _anotherformatDateTime(timestamp),
                                        style: TextStyle(
                                          fontSize: 14,
                                          color: Colors.grey[600],
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                      const Spacer(),
                                      Icon(Icons.access_time_rounded, 
                                           size: 18, color: Colors.grey[500]),
                                      Text(
                                        _formatDateTime(timestamp),
                                        style: TextStyle(
                                          fontSize: 14,
                                          color: Colors.grey[600],
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                      IconButton(
                                        onPressed: () => _deleteOrder(order['hold_id']),
                                        icon: const Icon(Icons.delete_outline_rounded, size: 18),
                                        color: Colors.red[400],
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                          
                          // Expandable Items Section
                          if (isExpanded)
                            AnimatedContainer(
                              duration: const Duration(milliseconds: 300),
                              curve: Curves.easeInOut,
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                                child: _buildItemsList(cart),
                              ),
                            ),
                        ],
                      ),
                    ),
                  );
                },
                childCount: currentPageOrders.length,
              ),
            ),

          // Page info
          SliverToBoxAdapter(child: _buildPageInfo()),

          // Pagination controls
          SliverToBoxAdapter(child: _buildPaginationControls()),

          // Bottom spacing
          const SliverToBoxAdapter(
            child: SizedBox(height: 24),
          ),
        ],
      ),
    );
  }
}