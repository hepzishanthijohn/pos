// file: posconfigpage.dart
import 'dart:convert';
import 'dart:io'; 
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:hive/hive.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'package:rcspos/components/snackbar_helper.dart';
import 'package:rcspos/localdb/CloseSessionSqliteHelper.dart';
import 'package:rcspos/localdb/CreditCustomerSQLiteHelper.dart';
import 'package:rcspos/localdb/customersqlitehelper.dart';
import 'package:rcspos/localdb/orders_sqlite_helper.dart';
import 'package:rcspos/localdb/posconfigsqlitehelper.dart';
import 'package:rcspos/localdb/product_sqlite_helper.dart';
import 'package:rcspos/localdb/purchaseDbHelper.dart';
import 'package:rcspos/screens/CreditCustomersPage.dart';
import 'package:rcspos/screens/customerpage.dart';
import 'package:rcspos/screens/home.dart';
import 'package:rcspos/screens/loginpage.dart';
import 'package:rcspos/screens/open_session_dialog.dart';
import 'package:rcspos/screens/ordersHistory.dart';
import 'package:rcspos/screens/orderslistpage.dart';
import 'package:rcspos/screens/productstablepage.dart';
import 'package:rcspos/services/posconfig_service.dart';
import 'package:rcspos/utils/urls.dart';

class POSConfigPage extends StatefulWidget {
  const POSConfigPage({
    super.key,
  });

  @override
  State<POSConfigPage> createState() => _POSConfigPageState();
}

class _POSConfigPageState extends State<POSConfigPage>
    with TickerProviderStateMixin {
  bool _loading = true;
  int totalProducts = 0;
  int totalCustomers = 0;
  int totalSalesCount = 0;
  List<Map<String, dynamic>> _configs = [];
  String? _errorMessage;
  Timer? _syncTimer;
  late AnimationController _animationController;
  late Animation<double> _fadeAnimation;
  late Animation<Offset> _slideAnimation;
  double _closingCash = 0.0;
  DateTime? _lastClosedAt;
  final _posConfigService = POSConfigService();


  final String apiUrl =
      '$baseurl/api/pos.config/?query={id,name,shop_addrs,shop_gst_no,shop_phone_no,shop_code,shop_admin_ids{id,name},last_session_closing_date}';

  @override
  void initState() {
    super.initState();

    // Initialize animations
    _animationController = AnimationController(
      duration: const Duration(milliseconds: 800),
      vsync: this,
    );

    _fadeAnimation = Tween<double>(
      begin: 0.0,
      end: 1.0,
    ).animate(CurvedAnimation(
      parent: _animationController,
      curve: Curves.easeInOut,
    ));

    _slideAnimation = Tween<Offset>(
      begin: const Offset(0, 0.3),
      end: Offset.zero,
    ).animate(CurvedAnimation(
      parent: _animationController,
      curve: Curves.easeOutBack,
    ));

    fetchPOSConfigs();
    loadSummaryCounts();

    // Start periodic sync (every 1 minute)
    _syncTimer = Timer.periodic(const Duration(minutes: 10), (timer) async {
      try {
        debugPrint("🔄 Periodic sync triggered at ${DateTime.now()}");
        await fetchPOSConfigs();
        await loadSummaryCounts();
        debugPrint("✅ Periodic sync completed successfully");
      } catch (e, stackTrace) {
        debugPrint("❌ Error during periodic sync: $e\n$stackTrace");
      }
    });
  }

  @override
  void dispose() {
    _syncTimer?.cancel();
    _animationController.dispose();
    super.dispose();
  }



  Future<void> loadSummaryCounts() async {
    final products = await ProductSQLiteHelper().fetchProducts();
    final customers = await Customersqlitehelper.instance.getAllCustomers();
    final orders = await OrderSQLiteHelper().getTodaysOrders();
    setState(() {
      totalProducts = products.length;
      totalCustomers = customers.length;
      totalSalesCount = orders.length;
    });
  }

Future<void> fetchPOSConfigs() async {
  setState(() {
    _loading = true;
    _errorMessage = null;
  });

  try {
    final configs = await _posConfigService.fetchPOSConfigs();
    setState(() {
      _configs = configs;
    });

    if (_configs.isNotEmpty) {
      await _fetchLatestClosingCash(_configs.first['id']);
    }
    _animationController.forward();
  } catch (e) {
    setState(() {
      _errorMessage = e.toString();
      _configs = [];
    });
  } finally {
    setState(() => _loading = false);
  }
}

  // Future<void> fetchPOSConfigs() async {
  //   setState(() {
  //     _loading = true;
  //     _errorMessage = null;
  //   });
  //   final box = await Hive.openBox('login');
  //   final sqlite = posConfigSQLiteHelper.instance;
  //   try {
  //     final rawSession = box.get('session_id');
  //     if (rawSession == null || (rawSession.toString()).trim().isEmpty) {
  //       showError('Session ID not found. Please login again.');
  //       return;
  //     }
  //     final sessionId = rawSession.toString().startsWith('session_id=')
  //         ? rawSession.toString()
  //         : 'session_id=$rawSession';
  //     final response = await http.get(
  //       Uri.parse(apiUrl),
  //       headers: {
  //         HttpHeaders.cookieHeader: sessionId,
  //         HttpHeaders.contentTypeHeader: 'application/json',
  //       },
  //     );
  //     if (response.statusCode == 200) {
  //       final data = jsonDecode(response.body);
  //       final List configsRaw = data['result'] ?? [];
  //       if (configsRaw.isEmpty) {
  //         showError("No POS configurations found in the API response.");
  //         setState(() => _configs = []);
  //         return;
  //       }
  //       final List<Map<String, dynamic>> parsedConfigs =
  //           configsRaw.map((e) => Map<String, dynamic>.from(e)).toList();
  //       await sqlite.insertConfigs(parsedConfigs);
  //       final updatedConfigs = await sqlite.getAllConfigs();
  //       setState(() {
  //         _configs = updatedConfigs;
  //       });

  //       if (_configs.isNotEmpty) {
  //         await _fetchLatestClosingCash(_configs.first['id']);
  //       }

  //       // Start animation when data loads successfully
  //       _animationController.forward();
  //     } else {
  //       final error = jsonDecode(response.body);
  //       final msg = error['error']?['data']?['message'] ?? response.body;
  //       showError("API Error: ${response.statusCode} - $msg");
  //       final offlineData = await sqlite.getAllConfigs();
  //       if (offlineData.isNotEmpty) {
  //         setState(() => _configs = offlineData);
  //         if (_configs.isNotEmpty) {
  //           await _fetchLatestClosingCash(_configs.first['id']);
  //         }
  //         showCustomSnackBar(
  //           context: context,
  //           title: "Using Offline Data",
  //           message: "Showing cached POS configurations.",
  //           backgroundColor: Colors.orange,
  //           icon: Icons.cloud_off,
  //         );
  //         _animationController.forward();
  //       } else {
  //         setState(() => _configs = []);
  //         showError("No offline POS configs available.");
  //       }
  //     }
  //   } catch (e, stackTrace) {
  //     debugPrint("❌ Exception during fetch: $e\n$stackTrace");
  //     final offlineData = await sqlite.getAllConfigs();
  //     if (offlineData.isNotEmpty) {
  //       setState(() => _configs = offlineData);
  //       if (_configs.isNotEmpty) {
  //         await _fetchLatestClosingCash(_configs.first['id']);
  //       }
     
  //       _animationController.forward();
  //     } else {
  //       setState(() => _configs = []);
  //       showError("No offline POS configs available.");
  //     }
  //     setState(() => _loading = false);
  //   }
  //   setState(() {
  //     _loading = false;
  //   });
  // }


Future<void> _fetchLatestClosingCash(int posId) async {
  final closeSessions =
      await CloseSessionSQLiteHelper.instance.fetchAllCloseSessions();

  // Filter by posId
  final latestClose = closeSessions
      .where((cs) => cs['pos_id'] == posId)
      .toList()
    ..sort((a, b) => (b['closed_at'] ?? '').compareTo(a['closed_at'] ?? ''));

  if (latestClose.isNotEmpty) {
    final closedAtStr = latestClose.first['closed_at'] as String?;

    setState(() {
      _closingCash = latestClose.first['counted_cash'] ?? 0.0;

      // Parse closed_at to DateTime
      _lastClosedAt = closedAtStr != null ? DateTime.parse(closedAtStr) : null;
    });
  }
}

  void showError(String message) {
    setState(() {
      _loading = false;
      _errorMessage = message;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: Colors.red.shade700,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }

  Color getStatusColor(dynamic status) {
    if (status == true) return Colors.green.shade600;
    if (status == false) return Colors.red.shade600;
    return Colors.grey.shade600;
  }

  String getStatusText(dynamic status) {
    if (status == true) return 'In Progress';
    if (status == false) return 'Closed';
    return 'Unknown';
  }

  String _formatDate(String value) {
    try {
      final date = DateTime.tryParse(value);
      if (date != null) {
        return '${date.day.toString().padLeft(2, '0')}-${date.month.toString().padLeft(2, '0')}-${date.year}';
      }
    } catch (_) {
      // Handle parsing errors gracefully
    }
    return 'N/A';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: _buildModernAppBar(),
      body: _loading 
        ? _buildLoadingState() 
        : _errorMessage != null
          ? _buildErrorWidget()
          : _configs.isEmpty
            ? _buildNoConfigsWidget()
            : _buildMainContent(),
    );
  }

  PreferredSizeWidget _buildModernAppBar() {
    return AppBar(
      elevation: 0,
      backgroundColor: Colors.transparent,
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
      title: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.2),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(
              Icons.point_of_sale,
              color: Colors.white,
              size: 28,
            ),
          ),
          const SizedBox(width: 12),
          const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Point Of Sale',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 20,
                  letterSpacing: 0.5,
                ),
              ),
              Text(
                'Dashboard',
                style: TextStyle(
                  color: Colors.white70,
                  fontSize: 12,
                  fontWeight: FontWeight.w400,
                ),
              ),
            ],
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
              child: const Icon(Icons.exit_to_app, color: Colors.white),
            ),
            tooltip: 'Logout',
            onPressed: () {
              Navigator.pushAndRemoveUntil(
                context,
                MaterialPageRoute(builder: (context) => const Login()),
                (route) => false,
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildLoadingState() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.1),
                  blurRadius: 20,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            child: const CircularProgressIndicator(
              valueColor: AlwaysStoppedAnimation<Color>(Color(0xFF667eea)),
              strokeWidth: 3,
            ),
          ),
          const SizedBox(height: 14),
          const Text(
            'Loading POS Configuration...',
            style: TextStyle(
              fontSize: 16,
              color: Colors.grey,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMainContent() {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 800) {
          return _buildMobileLayout();
        } else {
          return _buildDesktopLayout();
        }
      },
    );
  }

  Widget _buildMobileLayout() {
    return SingleChildScrollView(
      child: Padding(
        padding: const EdgeInsets.all(0),
        child: FadeTransition(
          opacity: _fadeAnimation,
          child: SlideTransition(
            position: _slideAnimation,
            child: _buildProfileView(context),
          ),
        ),
      ),
    );
  }

  Widget _buildDesktopLayout() {
    return Padding(
      padding: const EdgeInsets.all(14.0),
      child: Row(
        children: [
          // Left side - Decorative panel
          Expanded(
            flex: 2,
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(24),
                gradient: const LinearGradient(
                  colors: [
                    Color(0xFF667eea),
                    Color(0xFF764ba2),
                  ],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFF667eea).withOpacity(0.3),
                    blurRadius: 20,
                    offset: const Offset(0, 10),
                  ),
                ],
              ),
              child: Stack(
                children: [
                  // Background pattern
                  Positioned.fill(
                    child: Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(24),
                        image: const DecorationImage(
                          image: AssetImage('assets/bgimage2.webp'),
                          fit: BoxFit.cover,
                          opacity: 0.3,
                        ),
                      ),
                    ),
                  ),
                  // Content overlay
                  Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(20),
                          decoration: BoxDecoration(
                            color: Colors.white.withOpacity(0.2),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: Colors.white.withOpacity(0.3),
                              width: 1,
                            ),
                          ),
                          child: const Icon(
                            Icons.store,
                            size: 80,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(height: 24),
                        const Text(
                          'POS Management\nSystem',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 28,
                            fontWeight: FontWeight.bold,
                            height: 1.2,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'Streamline your business operations',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Colors.white.withOpacity(0.9),
                            fontSize: 16,
                            fontWeight: FontWeight.w400,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width:14),
          // Right side - Main content
          Expanded(
            flex: 3,
            child: Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(24),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.08),
                    blurRadius: 30,
                    offset: const Offset(0, 15),
                  ),
                ],
              ),
              child: SingleChildScrollView(    // Add scroll to prevent overflow
                child: FadeTransition(
                  opacity: _fadeAnimation,
                  child: SlideTransition(
                    position: _slideAnimation,
                    child: _buildProfileView(context),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildProfileView(BuildContext context) {
    final config = _configs.first;
    final int shopId = config['id'] ?? 0;
    final String name = config['name'] ?? 'Unnamed POS';
    final String address = config['shop_addrs'] ?? 'Not set';
    final String shopCode = config['shop_code']?.toString() ?? 'Not set';
    final double cash = (config['last_session_closing_cash'] ?? 0.0).toDouble();
    final String shopGstNo = (config['shop_gst_no'] ?? 'Not set').toString();
    final String shopPhoneNo = config['shop_phone_no']?.toString() ?? '-';

    // Shop owner name parsing
    String shopOwnerName = 'N/A';
    String shopOwnerId = 'N/A';
    final dynamic adminRaw = config['shop_admin_ids'];
    if (adminRaw != null) {
      List<dynamic> adminList = [];
      if (adminRaw is String) {
        try {
          adminList = jsonDecode(adminRaw) as List<dynamic>;
        } catch (_) {
          adminList = [];
        }
      } else if (adminRaw is List) {
        adminList = adminRaw;
      }
      if (adminList.isNotEmpty) {
        final names = adminList
            .whereType<Map>()
            .map((admin) => admin['name']?.toString())
            .where((name) => name != null)
            .cast<String>()
            .toList();
        final ids = adminList
            .whereType<Map>()
            .map((admin) => admin['id']?.toString())
            .where((id) => id != null)
            .cast<String>()
            .toList();
        if (names.isNotEmpty) {
          shopOwnerName = names.join(', ');
        }
        if (ids.isNotEmpty) {
          shopOwnerId = ids.join(', ');
        }
      }
    }

    final dynamic rawDate = config['last_session_closing_date'];
    final String date = (rawDate == false || rawDate == null || rawDate.toString() == 'false')
        ? 'N/A'
        : _formatDate(rawDate.toString());

    final dynamic localConfig = _configs.isNotEmpty ? _configs.first : null;
    final int localSessionState = localConfig?['current_session_state'] ?? 0;
    final bool sessionState = localSessionState == 1;

return LayoutBuilder(
  builder: (context, constraints) {
    // 👇 Adjust padding based on screen width
    double horizontalPadding = constraints.maxWidth < 600 ? 5.0 : 55.0;
    double verticalPadding = constraints.maxWidth < 600 ? 15.0 : 55.0;

    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: horizontalPadding,
        vertical: verticalPadding,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header section with shop info
          _buildShopHeader(name, address, shopGstNo, _lastClosedAt),

          const SizedBox(height: 10),

          // Shop details cards
          _buildShopDetailsSection(shopPhoneNo, shopOwnerName, cash),
          const SizedBox(height: 20),

          // Statistics section
          _buildStatsSection(),
          const SizedBox(height: 10),

          // Action button
          _buildActionButton(context, config, shopOwnerId, sessionState),
        ],
      ),
    );
  },
);
  }

Widget _buildShopHeader(String name, String address, String shopGstNo, DateTime? lastClosedAt) {
  return LayoutBuilder(
    builder: (context, constraints) {
      bool isMobile = constraints.maxWidth < 600;

      return Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [
              const Color(0xFF667eea).withOpacity(0.1),
              const Color(0xFF764ba2).withOpacity(0.05),
            ],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: const Color(0xFF667eea).withOpacity(0.2),
            width: 1,
          ),
        ),
        child: isMobile
            ? Column( // 📱 Mobile layout
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  // Logo top center
                  Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(20),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.1),
                          blurRadius: 15,
                          offset: const Offset(0, 5),
                        ),
                      ],
                    ),
                    child: const CircleAvatar(
                      radius: 40,
                      backgroundColor: Colors.white,
                      backgroundImage: AssetImage('assets/rcslogo.png'),
                    ),
                  ),
                  const SizedBox(height: 16),
                  // Shop details under logo
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Text(
                        name,
                        style: const TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF2D3748),
                          letterSpacing: 0.5,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.location_on, size: 16, color: Colors.grey.shade600),
                          const SizedBox(width: 4),
                          Text(
                            address,
                            style: TextStyle(
                              color: Colors.grey.shade700,
                              fontSize: 14,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'GST: $shopGstNo',
                        style: TextStyle(
                          fontSize: 13,
                          color: Colors.grey.shade600,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
  _lastClosedAt != null
      ? 'Last Closed: ${DateFormat('dd/MM/yyyy hh:mm a').format(_lastClosedAt!)}'
      : 'Last Closed: -',
  style: TextStyle(
    fontSize: 13,
    color: Colors.grey.shade600,
    fontWeight: FontWeight.w500,
  ),
),

                    ],
                  ),
                ],
              )
            : Row( // 💻 Desktop/tablet layout
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  // Logo left
                  Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(20),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.1),
                          blurRadius: 15,
                          offset: const Offset(0, 5),
                        ),
                      ],
                    ),
                    child: const CircleAvatar(
                      radius: 40,
                      backgroundColor: Colors.white,
                      backgroundImage: AssetImage('assets/rcslogo.png'),
                    ),
                  ),
                  const SizedBox(width: 30),
                  // Shop details right
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        name,
                        style: const TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF2D3748),
                          letterSpacing: 0.5,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Icon(Icons.location_on, size: 16, color: Colors.grey.shade600),
                          const SizedBox(width: 4),
                          Text(
                            address,
                            style: TextStyle(
                              color: Colors.grey.shade700,
                              fontSize: 14,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Icon(Icons.receipt_long, size: 16, color: Colors.grey.shade600),
                          const SizedBox(width: 4),
                          Text(
                            'GST: $shopGstNo',
                            style: TextStyle(
                              fontSize: 13,
                              color: Colors.grey.shade600,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                  Row(
  children: [
    Icon(Icons.schedule, size: 16, color: Colors.grey.shade600),
    const SizedBox(width: 4),
    Text(
      _lastClosedAt != null
          ? 'Last Closed: ${DateFormat('dd/MM/yyyy hh:mm a').format(_lastClosedAt!)}'
          : 'Last Closed: -',
      style: TextStyle(
        fontSize: 13,
        color: Colors.grey.shade600,
        fontWeight: FontWeight.w500,
      ),
    ),
  ],
),
  ],
                  ),
                ],
              ),
      );
    },
  );
}

Widget _buildShopDetailsSection(String phone, String owner, double cash) {
  return LayoutBuilder(
    builder: (context, constraints) {
      bool isMobile = constraints.maxWidth < 500;

      if (isMobile) {
        // 📱 Mobile Layout → Vertical stacking
        return Column(
          children: [
            _buildInfoCard(
              icon: Icons.phone,
              title: 'Phone',
              value: phone,
              color: const Color(0xFF10B981),
            ),
            const SizedBox(height: 10),
            _buildInfoCard(
              icon: Icons.person_outline,
              title: 'Owner',
              value: owner,
              color: const Color(0xFF3B82F6),
            ),
            const SizedBox(height: 10),
           // In your build method or another function that uses _buildInfoCard
 _buildInfoCard(
  icon: Icons.account_balance_wallet,
  title: 'Closing Cash',
  value: '₹${_closingCash.toStringAsFixed(2)}',
  color: const Color(0xFFF59E0B),
  onTap: () async {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => SessionHistoryPage(),
      ),
    );
  },
),
          ],
        );
      } else {
        // 💻 Tablet/Desktop Layout → Row
        return Row(
          children: [
            Expanded(
              child: _buildInfoCard(
                icon: Icons.phone,
                title: 'Phone',
                value: phone,
                color: const Color(0xFF10B981),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _buildInfoCard(
                icon: Icons.person_outline,
                title: 'Owner',
                value: owner,
                color: const Color(0xFF3B82F6),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _buildInfoCard(
  icon: Icons.account_balance_wallet,
  title: 'Closing Cash',
  value: '₹${_closingCash.toStringAsFixed(2)}',
  color: const Color(0xFFF59E0B),
  onTap: () async {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => SessionHistoryPage(),
      ),
    );
  },
),

//               child:_buildInfoCard(
//   icon: Icons.account_balance_wallet,
//   title: 'Closing Cash',
//   value: '₹${_closingCash.toStringAsFixed(2)}',
//   color: const Color(0xFFF59E0B),
//   onTap: () async {
//     // Fetch the latest closed session for this POS
//     final closeSessions = await CloseSessionSQLiteHelper.instance.fetchAllCloseSessions();
//     final config = _configs.isNotEmpty ? _configs.first : null;
//     final int posId = config?['id'] ?? 0;
//     final latestClose = closeSessions
//         .where((cs) => cs['pos_id'] == posId)
//         .toList()
//       ..sort((a, b) => (b['closed_at'] ?? '').compareTo(a['closed_at'] ?? ''));
//     if (latestClose.isNotEmpty) {
//       _showLastClosedSessionModal(context, latestClose.first);
//     } else {
//       ScaffoldMessenger.of(context).showSnackBar(
//         SnackBar(content: Text('No closed session data found.')),
//       );
//     }
//   },
// )

            ),
          ],
        );
      }
    },
  );
}

Widget _buildInfoCard({
  required IconData icon,
  required String title,
  required String value,
  required Color color,
  VoidCallback? onTap, // The onTap parameter is now optional and nullable
}) {
  return InkWell( // Use InkWell to handle taps
    onTap: onTap,
    borderRadius: BorderRadius.circular(12),
    child: LayoutBuilder(
      builder: (context, constraints) {
        bool isMobile = constraints.maxWidth < 200;

        double iconSize = isMobile ? 20 : 26;
        double titleSize = isMobile ? 12 : 14;
        double valueSize = isMobile ? 13 : 15;
        double padding = isMobile ? 8 : 12;

        return Container(
          width: double.infinity,
          padding: EdgeInsets.all(padding),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: color.withOpacity(0.2),
              width: 1,
            ),
            boxShadow: [
              BoxShadow(
                color: color.withOpacity(0.08),
                blurRadius: 10,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              // Icon
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: color.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  icon,
                  color: color,
                  size: iconSize,
                ),
              ),
              const SizedBox(width: 10),

              // Texts (title + value in column)
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: titleSize,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF64748B),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      value,
                      style: TextStyle(
                        fontSize: valueSize,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF1E293B),
                      ),
                      overflow: TextOverflow.ellipsis, // prevents overflow
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    ),
  );
}

  Widget _buildStatsSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        const Text(
          'Overview',
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w800,
            color: Color.fromARGB(255, 13, 70, 170),
          ),
        ),
        const SizedBox(height: 10),
        Column(
          children: [
            _buildStatCard(
              icon: Icons.inventory_2_rounded,
              title: "Total Products",
              count: totalProducts,
              color: const Color.fromARGB(255, 59, 14, 165),
              destinationPage: const Productstablepage(),
            ),
            const SizedBox(height: 5),
            _buildStatCard(
              icon: Icons.people_outline,
              title: " Customers",
              count: totalCustomers,
              color: const Color.fromARGB(255, 2, 145, 170),
              destinationPage: const CustomerPage(),
            ),
            const SizedBox(height: 5),
            _buildStatCard(
              icon: Icons.shopping_cart_outlined,
              title: "Today's Orders",
              count: totalSalesCount,
              color: const Color.fromARGB(255, 1, 136, 91),
              destinationPage: const OrderListPage(),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildStatCard({
    required IconData icon,
    required String title,
    required int count,
    required Color color,
    required Widget destinationPage,
  }) {
    return GestureDetector(
      onTap: () {
        Navigator.push(
          context,
          MaterialPageRoute(builder: (context) => destinationPage),
        );
      },
      child: Container(
        padding: const EdgeInsets.all(5),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: color.withOpacity(0.2),
            width: 1,
          ),
          boxShadow: [
            BoxShadow(
              color: color.withOpacity(0.1),
              blurRadius: 15,
              offset: const Offset(0, 5),
            ),
          ],
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: color.withOpacity(0.1),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(
                icon,
                color: color,
                size: 24,
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF64748B),
                    ),
                  ),
                  const SizedBox(height: 0),
                  Text(
                    count.toString(),
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                      color: color,
                    ),
                  ),
                ],
              ),
            ),
            Icon(
              Icons.arrow_forward_ios,
              color: Colors.grey.shade400,
              size: 16,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildActionButton(
    BuildContext context,
    Map<String, dynamic> config,
    String shopOwnerId,
    bool sessionState,
  ) {
    return Container(
      width: double.infinity,
      height: 40,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: sessionState
              ? [const Color(0xFF3B82F6), const Color(0xFF1E40AF)]
              : [const Color(0xFF10B981), const Color(0xFF059669)],
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
        ),
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: (sessionState ? const Color(0xFF3B82F6) : const Color(0xFF10B981))
                .withOpacity(0.3),
            blurRadius: 15,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: ElevatedButton(
        onPressed: () async {
          final bool isSessionOpen = sessionState;
          if (isSessionOpen) {
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (context) => HomePage(
                  shopCode: config['shop_code']?.toString() ?? '',
                  posConfig: config,
                  shopOwnerId: shopOwnerId,
                  posId: config['id'],
                  sessionState: true,
                ),
              ),
            );
          } else {
            final didOpen = await showDialog<bool>(
              context: context,
              builder: (_) => OpenSessionDialog(
                posId: config['id'],
                sessionState: false,
              ),
            );
            if (didOpen == true) {
              await fetchPOSConfigs();
              setState(() {});
            }
          }
        },
        style: ElevatedButton.styleFrom(
          backgroundColor: Colors.transparent,
          foregroundColor: Colors.white,
          shadowColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              sessionState ? Icons.play_arrow : Icons.power_settings_new,
              size: 24,
            ),
            const SizedBox(width: 12),
            Text(
              sessionState ? 'Continue Selling' : 'Start Billing',
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                letterSpacing: 0.5,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildErrorWidget() {
    return Center(
      child: Container(
        margin: const EdgeInsets.all(24.0),
        padding: const EdgeInsets.all(32.0),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          boxShadow: [
            BoxShadow(
              color: Colors.red.withOpacity(0.1),
              blurRadius: 20,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: Colors.red.shade50,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Icon(
                Icons.error_outline,
                color: Colors.red.shade600,
                size: 64,
              ),
            ),
            const SizedBox(height: 24),
            Text(
              'Oops! Something went wrong',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: Colors.grey.shade800,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              _errorMessage ?? 'An unknown error occurred.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 16,
                color: Colors.grey.shade600,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 32),
            Container(
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFFEF4444), Color(0xFFDC2626)],
                ),
                borderRadius: BorderRadius.circular(12),
                boxShadow: [
                  BoxShadow(
                    color: Colors.red.withOpacity(0.3),
                    blurRadius: 15,
                    offset: const Offset(0, 5),
                  ),
                ],
              ),
              child: ElevatedButton.icon(
                onPressed: fetchPOSConfigs,
                icon: const Icon(Icons.refresh, color: Colors.white),
                label: const Text(
                  'Try Again',
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.transparent,
                  shadowColor: Colors.transparent,
                  padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 16),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildNoConfigsWidget() {
    return Center(
      child: Container(
        margin: const EdgeInsets.all(24.0),
        padding: const EdgeInsets.all(32.0),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          boxShadow: [
            BoxShadow(
              color: Colors.blue.withOpacity(0.1),
              blurRadius: 20,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: Colors.blue.shade50,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Icon(
                Icons.info_outline,
                color: Colors.blue.shade600,
                size: 64,
              ),
            ),
            const SizedBox(height: 24),
            Text(
              'No Configuration Found',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: Colors.grey.shade800,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'No POS configurations found.\nPlease check your Odoo setup or try refreshing.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 16,
                color: Colors.grey.shade600,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 32),
            Container(
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFF10B981), Color(0xFF059669)],
                ),
                borderRadius: BorderRadius.circular(12),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFF10B981).withOpacity(0.3),
                    blurRadius: 15,
                    offset: const Offset(0, 5),
                  ),
                ],
              ),
              child: ElevatedButton.icon(
                onPressed: fetchPOSConfigs,
                icon: const Icon(Icons.refresh, color: Colors.white),
                label: const Text(
                  'Refresh',
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.transparent,
                  shadowColor: Colors.transparent,
                  padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 16),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
