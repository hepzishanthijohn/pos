import 'dart:async';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:rcspos/localdb/CloseSessionSqliteHelper.dart';

class SessionHistoryPage extends StatefulWidget {
  const SessionHistoryPage({super.key});

  @override
  State<SessionHistoryPage> createState() => _SessionHistoryPageState();
}

class _SessionHistoryPageState extends State<SessionHistoryPage> with TickerProviderStateMixin {
  int? _expandedIndex;
  List<Map<String, dynamic>> _dailySummary = [];
  List<Map<String, dynamic>> _history = [];
  bool _isLoading = true;
  bool _isPaginating = false;
  late AnimationController _fadeController;
  late Animation<double> _fadeAnimation;

  final NumberFormat _currencyFormat = NumberFormat.currency(locale: 'en_IN', symbol: '₹ ', decimalDigits: 2);

  // Date-based Filtering Variables
  DateTime? _startDate;
  DateTime? _endDate;
  List<Map<String, dynamic>> _filteredDailySummary = [];
  List<Map<String, dynamic>> _paginatedDailySummary = [];
  final ScrollController _scrollController = ScrollController();
  int _currentPage = 0;
  final int _pageSize = 15;
  bool _hasMoreData = true;

  @override
  void initState() {
    super.initState();
    _fadeController = AnimationController(
      duration: const Duration(milliseconds: 800),
      vsync: this,
    );
    _fadeAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(parent: _fadeController, curve: Curves.easeInOut),
    );

    _scrollController.addListener(_onScroll);
    _loadData();
  }

  @override
  void dispose() {
    _fadeController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _loadData() async {
    setState(() => _isLoading = true);
    await Future.wait([
      _loadDailySummary(),
      _loadHistory(),
    ]);
    _filterData();
    _paginateData();
    
    // Start the fade-in animation
    _fadeController.forward().then((_) {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    });
  }

  Future<void> _loadDailySummary() async {
    final summary = await CloseSessionSQLiteHelper.instance.getDailyOrderSummary();
    setState(() {
      _dailySummary = summary;
    });
  }

  Future<void> _loadHistory() async {
    final history = await CloseSessionSQLiteHelper.instance.fetchAllCloseSessions();
    setState(() {
      _history = history;
    });
  }

  List<Map<String, dynamic>> getSessionsForDay(String day) {
    return _history.where((session) {
      final closedAt = session['closed_at'];
      if (closedAt == null) return false;
      final sessionDate = closedAt.toString().substring(0, 10);
      return sessionDate == day;
    }).toList();
  }

  double safeToDouble(dynamic val) {
    if (val is num) return val.toDouble();
    if (val is String) return double.tryParse(val) ?? 0.0;
    if (val is bool) return val ? 1.0 : 0.0;
    return 0.0;
  }

  // Date-based Filtering and Pagination Logic
  void _filterData() {
    if (_startDate == null || _endDate == null) {
      _filteredDailySummary = _dailySummary;
    } else {
      _filteredDailySummary = _dailySummary.where((summary) {
        final day = summary['day'];
        if (day == null) return false;
        final summaryDate = DateTime.parse(day);
        return summaryDate.isAfter(_startDate!.subtract(const Duration(days: 1))) &&
            summaryDate.isBefore(_endDate!.add(const Duration(days: 1)));
      }).toList();
    }
    
    // Sort by date descending (most recent first)
    _filteredDailySummary.sort((a, b) {
      final dateA = DateTime.tryParse(a['day'] ?? '') ?? DateTime(1970);
      final dateB = DateTime.tryParse(b['day'] ?? '') ?? DateTime(1970);
      return dateB.compareTo(dateA);
    });
    
    _paginateData();
  }

  void _paginateData() {
    setState(() {
      _currentPage = 0;
      _paginatedDailySummary.clear();
      _hasMoreData = _filteredDailySummary.isNotEmpty;
      _expandedIndex = null; // Reset expanded state
    });
    _loadMoreItems();
  }

  void _loadMoreItems() {
    if (!_hasMoreData || _isPaginating) return;

    setState(() => _isPaginating = true);

    // Simulate network delay for smooth UX
    Future.delayed(const Duration(milliseconds: 300), () {
      final start = _currentPage * _pageSize;
      final end = start + _pageSize;
      
      if (start >= _filteredDailySummary.length) {
        setState(() {
          _hasMoreData = false;
          _isPaginating = false;
        });
        return;
      }
      
      setState(() {
        _paginatedDailySummary.addAll(_filteredDailySummary.sublist(
          start,
          end > _filteredDailySummary.length ? _filteredDailySummary.length : end,
        ));
        _currentPage++;
        _hasMoreData = end < _filteredDailySummary.length;
        _isPaginating = false;
      });
    });
  }

  void _onScroll() {
    if (_scrollController.position.pixels >= _scrollController.position.maxScrollExtent - 200) {
      _loadMoreItems();
    }
  }

  void _showDateRangePickerDialog() {
    showDialog(
      context: context,
      barrierDismissible: true,
      builder: (BuildContext context) {
        DateTime? tempStartDate = _startDate;
        DateTime? tempEndDate = _endDate;
        
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return Dialog(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
              elevation: 10,
              child: Container(
                width: MediaQuery.of(context).size.width > 600 ? 500 : MediaQuery.of(context).size.width * 0.9,
                constraints: const BoxConstraints(maxHeight: 600),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(20),
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Colors.white, Color(0xFFF8F6FF)],
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Header
                    Container(
                      padding: const EdgeInsets.all(20),
                      decoration: const BoxDecoration(
                        color: Color(0xFF473992),
                        borderRadius: BorderRadius.only(
                          topLeft: Radius.circular(20),
                          topRight: Radius.circular(20),
                        ),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.date_range, color: Colors.white, size: 24),
                          const SizedBox(width: 12),
                          const Text(
                            'Select Date Range',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 18,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const Spacer(),
                          IconButton(
                            onPressed: () => Navigator.of(context).pop(),
                            icon: const Icon(Icons.close, color: Colors.white),
                          ),
                        ],
                      ),
                    ),
                    
                    // Selected dates display
                    if (tempStartDate != null || tempEndDate != null)
                      Container(
                        padding: const EdgeInsets.all(16),
                        margin: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: const Color(0xFF473992).withOpacity(0.1),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0xFF473992).withOpacity(0.2)),
                        ),
                        child: Column(
                          children: [
                            if (tempStartDate != null)
                              Row(
                                children: [
                                  const Icon(Icons.play_arrow, color: Color(0xFF473992), size: 16),
                                  const SizedBox(width: 8),
                                  Text(
                                    'From: ${DateFormat('dd MMM yyyy').format(tempStartDate!)}',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                      color: Color(0xFF473992),
                                    ),
                                  ),
                                ],
                              ),
                            if (tempStartDate != null && tempEndDate != null) const SizedBox(height: 8),
                            if (tempEndDate != null)
                              Row(
                                children: [
                                  const Icon(Icons.stop, color: Color(0xFF764ba2), size: 16),
                                  const SizedBox(width: 8),
                                  Text(
                                    'To: ${DateFormat('dd MMM yyyy').format(tempEndDate!)}',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                      color: Color(0xFF764ba2),
                                    ),
                                  ),
                                ],
                              ),
                          ],
                        ),
                      ),
                    
                    // Calendar
                    Flexible(
                      child: Theme(
                        data: ThemeData.light().copyWith(
                          colorScheme: const ColorScheme.light(
                            primary: Color(0xFF473992),
                            onPrimary: Colors.white,
                            surface: Colors.white,
                            onSurface: Colors.black,
                          ),
                        ),
                        child: CalendarDatePicker(
                          initialDate: tempStartDate ?? DateTime.now(),
                          firstDate: DateTime(2020),
                          lastDate: DateTime.now(),
                          onDateChanged: (DateTime newDate) {
                            setDialogState(() {
                              if (tempStartDate == null) {
                                tempStartDate = newDate;
                              } else if (tempEndDate == null) {
                                if (newDate.isBefore(tempStartDate!)) {
                                  tempEndDate = tempStartDate;
                                  tempStartDate = newDate;
                                } else {
                                  tempEndDate = newDate;
                                }
                              } else {
                                tempStartDate = newDate;
                                tempEndDate = null;
                              }
                            });
                          },
                        ),
                      ),
                    ),
                    
                    // Action buttons
                    Container(
                      padding: const EdgeInsets.all(16),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: () {
                                setState(() {
                                  _startDate = null;
                                  _endDate = null;
                                });
                                _filterData();
                                Navigator.of(context).pop();
                              },
                              style: OutlinedButton.styleFrom(
                                foregroundColor: const Color(0xFF473992),
                                side: const BorderSide(color: Color(0xFF473992)),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                padding: const EdgeInsets.symmetric(vertical: 12),
                              ),
                              child: const Text('Clear', style: TextStyle(fontWeight: FontWeight.w600)),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: ElevatedButton(
                              onPressed: tempStartDate != null && tempEndDate != null
                                  ? () {
                                      setState(() {
                                        _startDate = tempStartDate;
                                        _endDate = tempEndDate;
                                      });
                                      _filterData();
                                      Navigator.of(context).pop();
                                    }
                                  : null,
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF473992),
                                foregroundColor: Colors.white,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                padding: const EdgeInsets.symmetric(vertical: 12),
                                elevation: 2,
                              ),
                              child: const Text('Apply', style: TextStyle(fontWeight: FontWeight.w600)),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  // Build methods
  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;
    final isTablet = size.width > 768;
    final isLandscape = size.width > size.height;

    return Scaffold(
      backgroundColor: const Color.fromARGB(255, 253, 253, 253),
      appBar: _buildAppBar(context),
      body: _isLoading ? _buildLoadingWidget() : _buildContent(context, isTablet, isLandscape),
    );
  }

  PreferredSizeWidget _buildAppBar(BuildContext context) {
return AppBar(
  elevation: 0,
  backgroundColor: Colors.transparent,
  surfaceTintColor: Colors.transparent,
  flexibleSpace: Container(
    decoration: const BoxDecoration(
      gradient: LinearGradient(
        colors: [
          Color(0xFF667eea),
          Color(0xFF764ba2),
        ],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ),
    ),
  ),
  centerTitle: true,
  title: Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: Colors.white.withOpacity(0.2),
          borderRadius: BorderRadius.circular(12),
        ),
        child: const Icon(Icons.history, color: Colors.white, size: 24),
      ),
      const SizedBox(width: 12),
      const Text(
        "Session History",
        style: TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w700,
          fontSize: 20,
          letterSpacing: 0.5,
        ),
      ),
    ],
  ),
  actions: [
    Container(
      margin: const EdgeInsets.only(right: 16),
      child: IconButton(
        icon: Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(0.2),
            borderRadius: BorderRadius.circular(10),
          ),
          child: const Icon(Icons.refresh, color: Colors.white, size: 20),
        ),
        onPressed: () {
          setState(() {
            _startDate = null;
            _endDate = null;
          });
          _loadData();
        },
      ),
    ),
  ],
);
  }

  Widget _buildLoadingWidget() {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFF8F6FF), Colors.white],
        ),
      ),
      child: const Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            CircularProgressIndicator(
              valueColor: AlwaysStoppedAnimation<Color>(Color(0xFF473992)),
              strokeWidth: 3,
            ),
            SizedBox(height: 20),
            Text(
              "Loading session history...",
              style: TextStyle(
                color: Color(0xFF473992),
                fontSize: 16,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildContent(BuildContext context, bool isTablet, bool isLandscape) {
    if (_dailySummary.isEmpty) {
      return _buildEmptyState();
    }

    return FadeTransition(
      opacity: _fadeAnimation,
      child: RefreshIndicator(
        onRefresh: _loadData,
        color: const Color(0xFF473992),
        backgroundColor: Colors.white,
        child: Column(
          children: [
            _buildDateFilter(isTablet),
            _buildStatsCardHorizontal(isTablet),
            _buildHeaderRow(isTablet),
            Expanded(
              child: _paginatedDailySummary.isEmpty
                  ? _buildEmptyState()
                  : ListView.builder(
                      controller: _scrollController,
                      padding: EdgeInsets.symmetric(
                        horizontal: isTablet ? 24.0 : 16.0,
                        vertical: 8.0,
                      ),
                      itemCount: _paginatedDailySummary.length + (_hasMoreData ? 1 : 0),
                      itemBuilder: (context, index) {
                        if (index == _paginatedDailySummary.length) {
                          return _buildPaginationIndicator();
                        }
                        return _buildDayTable(context, index, isTablet);
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }

// Option 1: Horizontal Cards Layout
Widget _buildStatsCardHorizontal(bool isTablet) {
  if (_filteredDailySummary.isEmpty) return const SizedBox.shrink();
  
  double totalSales = 0;
  int totalOrders = 0;
  double totalExpected = 0;
  double totalCounted = 0;
  
  for (var summary in _filteredDailySummary) {
    totalSales += safeToDouble(summary['total_sales']);
    totalOrders += (summary['total_orders'] as int? ?? 0);
    totalExpected += safeToDouble(summary['total_expected_cash']);
    totalCounted += safeToDouble(summary['total_counted_cash']);
  }
  
  return Container(
    margin: EdgeInsets.symmetric(horizontal: isTablet ? 24 : 16, vertical: 8),
    child: Row(
      children: [
        Expanded(
          child: _buildStatCard(
            'Total Orders',
            totalOrders.toString(),
            Icons.receipt_long,
             const Color(0xFFFF9800),
            const Color(0xFFFFB74D),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: _buildStatCard(
            'Total Sales',
            _currencyFormat.format(totalSales),
            Icons.currency_rupee,
            const Color(0xFF2196F3),
            const Color(0xFF42A5F5),
          ),
        ),
       
        const SizedBox(width: 12),
        Expanded(
          child: _buildStatCard(
            'Counted',
            _currencyFormat.format(totalCounted),
            Icons.calculate,
            const Color(0xFF9C27B0),
            const Color(0xFFBA68C8),
          ),
        ),
      ],
    ),
  );
}

Widget _buildStatCard(String title, String value, IconData icon, Color color1, Color color2) {
  return Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [color1, color2],
      ),
      borderRadius: BorderRadius.circular(12),
      boxShadow: [
        BoxShadow(
          color: color1.withOpacity(0.3),
          blurRadius: 8,
          offset: const Offset(0, 2),
        ),
      ],
    ),
child: Row(
  mainAxisSize: MainAxisSize.min,
  crossAxisAlignment: CrossAxisAlignment.center,
  children: [
    Container(
      padding: const EdgeInsets.all(15), // Adjust padding for circle size
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.2), // background color of circle
        shape: BoxShape.circle,
      ),
      child: Icon(icon, color: Colors.white, size: 30),
    ),
    const SizedBox(width: 18),
    Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
         Text(
          title,
          style: TextStyle(
            color: Colors.white.withOpacity(0.9),
            fontSize: 15,
            fontWeight: FontWeight.bold,
          ),
          textAlign: TextAlign.left,
        ),
        Text(
          value,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 16,
            fontWeight: FontWeight.w700,
          ),
          textAlign: TextAlign.left,
        ),
       
      ],
    ),
  ],
),
  );
}

  Widget _buildPaginationIndicator() {
    return Container(
      padding: const EdgeInsets.all(20),
      child: _isPaginating
          ? const Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    valueColor: AlwaysStoppedAnimation<Color>(Color(0xFF473992)),
                  ),
                ),
                SizedBox(width: 12),
                Text(
                  'Loading more...',
                  style: TextStyle(
                    color: Color(0xFF473992),
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            )
          : const SizedBox.shrink(),
    );
  }

  Widget _buildDateFilter(bool isTablet) {
    return Container(
      margin: EdgeInsets.symmetric(horizontal: isTablet ? 24 : 16, vertical: 5),
      child: InkWell(
        onTap: _showDateRangePickerDialog,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(26),
            border: Border.all(color: const Color(0xFF473992).withOpacity(0.2), width: 1.5),
            boxShadow: [
              BoxShadow(
                color: Colors.grey.withOpacity(0.1),
                blurRadius: 8,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(0),
                decoration: BoxDecoration(
                  color: const Color(0xFF473992).withOpacity(0.1),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Icon(Icons.calendar_today, color: Color(0xFF473992), size: 20),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                   
                    const SizedBox(height: 2),
                    Text(
                      _startDate == null || _endDate == null
                          ? 'Tap to select date range'
                          : '${DateFormat('dd MMM yyyy').format(_startDate!)} - ${DateFormat('dd MMM yyyy').format(_endDate!)}',
                      style: TextStyle(
                        fontSize: 15,
                        color: _startDate == null ? Colors.grey.shade500 : const Color(0xFF22223B),
                        fontWeight: _startDate == null ? FontWeight.w400 : FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              if (_startDate != null)
                IconButton(
                  icon: Icon(Icons.clear, color: Colors.grey.shade500, size: 20),
                  onPressed: () {
                    setState(() {
                      _startDate = null;
                      _endDate = null;
                    });
                    _filterData();
                  },
                ),
              Icon(Icons.arrow_forward_ios, color: Colors.grey.shade400, size: 16),
            ],
          ),
        ),
      ),
    );
  }

Widget _buildHeaderRow(bool tablet) {
  return Container(
    margin: EdgeInsets.symmetric(horizontal: tablet ? 24 : 16),
    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
    decoration: BoxDecoration(
      color: const Color.fromARGB(255, 4, 32, 92),  // Solid navy blue background
      borderRadius: const BorderRadius.only(
        topLeft: Radius.circular(16),
        topRight: Radius.circular(16),
      ),
      border: Border.all(color: const Color.fromARGB(255, 165, 158, 204)),  // optional, same color border
    ),
    child: Row(
      children: [
        Expanded(child: _buildHeaderItem('Date')),
        _buildVerticalDivider(),
        Expanded(child: _buildHeaderItem('Orders')),
        _buildVerticalDivider(),
        Expanded(child: _buildHeaderItem('Sales')),
        _buildVerticalDivider(),
        Expanded(child: _buildHeaderItem('Expected')),
        _buildVerticalDivider(),
        Expanded(child: _buildHeaderItem('Counted')),
      ],
    ),
  );
}

Widget _buildVerticalDivider() {
  return Container(
    height: 20,
    width: 1,
    color: Colors.white.withOpacity(0.4), // light translucent white line
    margin: const EdgeInsets.symmetric(horizontal: 8),
  );
}


Widget _buildHeaderItem(String label) {
  return Text(
    label,    style: const TextStyle(
      fontSize: 14,
      color: Colors.white, // Use white for contrast on navy background
      fontWeight: FontWeight.w700,
    ),
    textAlign: TextAlign.center,
  );
}


  Widget _buildEmptyState() {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFF8F6FF), Colors.white],
        ),
      ),
      child: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(32),
              decoration: BoxDecoration(
                color: const Color(0xFF473992).withOpacity(0.1),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.history_outlined, size: 80, color: Color(0xFF473992)),
            ),
            const SizedBox(height: 24),
            const Text(
              "No History Available",
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w700,
                color: Color(0xFF473992),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              _startDate != null && _endDate != null
                  ? "No sessions found for the selected date range.\nTry adjusting your filters."
                  : "Session history will appear here once you\nstart closing sessions",
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 15,
                color: Colors.grey.shade600,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 24),
            if (_startDate != null && _endDate != null)
              ElevatedButton.icon(
                onPressed: () {
                  setState(() {
                    _startDate = null;
                    _endDate = null;
                  });
                  _filterData();
                },
                icon: const Icon(Icons.clear_all),
                label: const Text('Clear Filters'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF473992),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildDayTable(BuildContext context, int index, bool isTablet) {
    final daySummary = _paginatedDailySummary[index];
    final day = daySummary['day'] ?? 'N/A';
    final sessionList = getSessionsForDay(day);
    final isExpanded = _expandedIndex == index;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 300),
      margin: const EdgeInsets.only(bottom: 8),
      child: Material(
        elevation: isExpanded ? 8 : 2,
        shadowColor: const Color(0xFF473992).withOpacity(0.15),
        borderRadius: BorderRadius.circular(16),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            color: Colors.white,
            border: Border.all(
              color: isExpanded
                  ? const Color(0xFF473992).withOpacity(0.3)
                  : Colors.grey.shade200,
              width: isExpanded ? 2 : 1,
            ),
          ),
          child: Column(
            children: [
              InkWell(
                onTap: () {
                  setState(() => _expandedIndex = isExpanded ? null : index);
                },
                borderRadius: BorderRadius.circular(16),
                child: Container(
                  padding: EdgeInsets.all(isTablet ? 5 : 5),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          daySummary['day'] != null
                              ? DateFormat('dd MMM yyyy').format(DateTime.parse(daySummary['day']))
                              : 'N/A',
                          style: TextStyle(
                            fontWeight: FontWeight.w500,
                            fontSize: isTablet ? 16 : 15,
                            color: const Color(0xFF473992),
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ),
Expanded(
  child: Row(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 03),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [
              Color.fromARGB(255, 7, 163, 26),
              Color.fromARGB(255, 11, 233, 11),
            ],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          
          borderRadius: BorderRadius.circular(20), // Pill shape
        ),
        child: Text(
          "${daySummary['total_orders'] ?? 0}",
          style: const TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: 15,
            color: Colors.white,
            letterSpacing: 1.2,
          ),
          textAlign: TextAlign.center,
        ),
      ),
    ],
  ),
),
     Expanded(
                        child: Text(
                          _currencyFormat.format(safeToDouble(daySummary['total_sales'])),
                          style: TextStyle(
                            fontWeight: FontWeight.w500,
                            fontSize: isTablet ? 16 : 15,
                            color: const Color(0xFF1C325D),
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ),
                      Expanded(
                        child: Text(
                          _currencyFormat.format(safeToDouble(daySummary['total_expected_cash'])),
                          style: TextStyle(
                            fontWeight: FontWeight.w500,
                            fontSize: isTablet ? 16 : 15,
                            color: const Color(0xFF2D195A),
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ),
                      Expanded(
                        child: Text(
                          _currencyFormat.format(safeToDouble(daySummary['total_counted_cash'])),
                          style: TextStyle(
                            fontWeight: FontWeight.w500,
                            fontSize: isTablet ? 16 : 15,
                            color: const Color(0xFF764ba2),
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ),
                      AnimatedRotation(
                        turns: isExpanded ? 0.5 : 0,
                        duration: const Duration(milliseconds: 300),
                        child: Icon(
                          Icons.keyboard_arrow_down,
                          color: const Color(0xFF473992),
                          size: isTablet ? 28 : 24,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              AnimatedCrossFade(
                firstChild: const SizedBox.shrink(),
                secondChild: _buildSessionsTable(sessionList, isTablet),
                crossFadeState: isExpanded ? CrossFadeState.showSecond : CrossFadeState.showFirst,
                duration: const Duration(milliseconds: 300),
              ),
            ],
          ),
        ),
      ),
    );
  }
  
  Widget _buildSessionsTable(List<Map<String, dynamic>> sessionList, bool isTablet) {
    if (sessionList.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(32),
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xFF473992).withOpacity(0.1),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.inbox_outlined, size: 40, color: Color(0xFF473992)),
            ),
            const SizedBox(height: 16),
            const Text(
              "No sessions recorded for this day",
              style: TextStyle(
                color: Color(0xFF473992),
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              "Sessions will appear here once they are closed",
              style: TextStyle(
                color: Colors.grey.shade600,
                fontSize: 14,
                fontWeight: FontWeight.w400,
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      margin: const EdgeInsets.fromLTRB(6, 0, 6, 6),
      decoration: BoxDecoration(
        color: const Color(0xFFF8F6FF),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFF473992).withOpacity(0.1)),
      ),
      child: Column(
        children: [
          // Sessions table header
          Container(
            padding: EdgeInsets.symmetric(
              horizontal: isTablet ? 16 : 16,
              vertical: isTablet ? 10 : 13,
            ),
            decoration: const BoxDecoration(
              color: Color.fromARGB(255, 5, 186, 231),
              borderRadius: BorderRadius.only(
                topLeft: Radius.circular(12),
                topRight: Radius.circular(12),
              ),
            ),
            child: Row(
              children: [
                // Expanded(
                //   flex: 2,
                //   child: Text(
                //     'Session ID',
                //     style: TextStyle(
                //       fontWeight: FontWeight.w700,
                //       fontSize: isTablet ? 15 : 14,
                //       color: Colors.white,
                //     ),
                //   ),
                // ),
               
                Expanded(
                  flex: 2,
                  child: Text(
                    'Closed By',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: isTablet ? 15 : 14,
                      color: Colors.white,
                    ),
                  ),
                ),
                Expanded(
                  flex: 1,
                  child: Text(
                    'Orders',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: isTablet ? 15 : 14,
                      color: Colors.white,
                    ),
                  ),
                ),
                Expanded(
                  flex: 2,
                  child: Text(
                    'Sales Amount',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: isTablet ? 15 : 14,
                      color: Colors.white,
                    ),
                  ),
                ),
                Expanded(
                  flex: 2,
                  child: Text(
                    'Closed At',
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: isTablet ? 15 : 14,
                      color: Colors.white,
                    ),
                  ),
                ),
              ],
            ),
          ),
          
          // Sessions data
          ...sessionList.asMap().entries.map((entry) {
            final index = entry.key;
            final session = entry.value;
            final rowColor = index % 2 == 0 
                ? Colors.white 
                : const Color(0xFFF8F6FF);

            return Container(
              padding: EdgeInsets.symmetric(
                horizontal: isTablet ? 5 : 5,
                vertical: isTablet ? 5 : 5,
              ),
              decoration: BoxDecoration(
                color: rowColor,
                border: Border(
                  bottom: BorderSide(
                    color: const Color(0xFF473992).withOpacity(0.1),
                    width: 0.5,
                  ),
                ),
              ),
              child: Row(
                children: [
                  // Expanded(
                  //   flex: 2,
                  //   child: Container(
                  //     padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      
                  //     child: Text(
                  //       "#${session['session_id'] ?? '-'}",
                  //       style: TextStyle(
                  //         fontWeight: FontWeight.w700,
                  //         fontSize: isTablet ? 15 : 14,
                  //         color: const Color(0xFF473992),
                  //       ),
                  //     ),
                  //   ),
                  // ),
                 
                  Expanded(
                    flex: 2,
                    child: Text(
                      session['closed_by'] ?? '-',
                      style: TextStyle(
                        fontSize: isTablet ? 15 : 14,
                        color: const Color(0xFF764ba2),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Expanded(
                    flex: 1,
                    child: Container(
                      alignment: Alignment.center,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: const Color(0xFF1C325D).withOpacity(0.1),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          "${session['total_orders_count'] ?? 0}",
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: isTablet ? 14 : 13,
                            color: const Color(0xFF1C325D),
                          ),
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    flex: 2,
                    child: Text(
                      _currencyFormat.format(safeToDouble(session['total_sales_amount'])),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: const Color(0xFF2D195A),
                        fontWeight: FontWeight.w700,
                        fontSize: isTablet ? 14 : 13,
                      ),
                    ),
                  ),
                  Expanded(
                    flex: 2,
                    child: Container(
                      alignment: Alignment.centerRight,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
Text(
  session['closed_at'] != null
      ? DateFormat('dd/MM/yyyy hh:mma').format(DateTime.parse(session['closed_at']))
      : "-",
  style: TextStyle(
    fontSize: isTablet ? 14 : 14,
    color: const Color(0xFF22223B),
    fontWeight: FontWeight.w600,
  ),
)
                     ],
                      ),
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
}