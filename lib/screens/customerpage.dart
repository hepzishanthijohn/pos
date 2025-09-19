import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:hive/hive.dart';
import 'package:http/http.dart' as http;
import 'package:rcspos/localdb/customersqlitehelper.dart';
import 'package:rcspos/models/customer_model.dart';
import 'package:rcspos/screens/CreditCustomersPage.dart';
import 'package:rcspos/screens/createcustomer.dart';
import 'package:rcspos/screens/editcustomer.dart'; // Ensure this exists and expects a 'Customer' object
import 'package:rcspos/screens/home.dart';
import 'package:rcspos/services/customer_service.dart';
import 'package:rcspos/utils/urls.dart';
import 'package:flutter/services.dart';
import 'dart:async';

const TextStyle _headerStyle = TextStyle(
  fontFamily: "Arial",
  fontWeight: FontWeight.w500,
  fontSize: 16,
  color: Colors.white,
);


class CustomerPage extends StatefulWidget {

   final bool? sessionState; 
  final int? posId; 
  const CustomerPage({Key? key,
    this.posId, 
    this.sessionState,
  }) : super(key: key);

  @override
  State<CustomerPage> createState() => _CustomerPageState();
}

class _CustomerPageState extends State<CustomerPage> {
  final CustomerService _customerService = CustomerService();
  late final Customersqlitehelper customerDbHelper;
  List<Customer> customers = [];
  int? _selectedCustomerId;
  final Set<int> _selectedCustomerIds = {};

  final ScrollController _verticalTableScrollController = ScrollController();
  int rowsPerPage = 10;
  int currentPage = 0;
  int? _sortColumnIndex;
  bool _sortAscending = true;
  String _searchQuery = '';
  String _companyFilter = 'all';

  bool isLoading = false;
    static bool _hasSyncedOnce = false;
  Timer? _syncTimer;



@override
void initState() {
  super.initState();
  customerDbHelper = Customersqlitehelper.instance;
  _initializeDatabase();
}

Future<void> _initializeDatabase() async {
  try {
    await customerDbHelper.init();
    debugPrint('✅ Customer database initialized successfully in CustomerPage');

    // Always load local customers first
    await _loadCustomersFromLocal();

    // Then try to sync with server
    if (!_hasSyncedOnce) {
      _hasSyncedOnce = true;
      _syncCustomersWithServer();

      _syncTimer = Timer.periodic(
        const Duration(minutes: 10),
        (_) async {
          await _syncCustomersWithServer();
        },
      );
    }
  } catch (e) {
    debugPrint('❌ Error initializing customer database in CustomerPage: $e');
  }
}


  Future<void> _syncCustomersWithServer() async {
    setState(() => isLoading = true);

    try {
      final customerList = await _customerService.fetchCustomersFromApi();

      setState(() {
        customers = customerList;
      });

      // Save to local DB
      final customerMaps = customerList.map((customer) => {
        'id': customer.id,
        'name': customer.name,
        'email': customer.email,
        'phone': customer.phone,
        'contact_address': customer.contactAddress,
        'company_type': customer.companyType,
        'is_synced': 1, // ✅ API customers are synced
      }).toList();

      await customerDbHelper.insertCustomers(customerMaps);

      // Sync unsynced local customers to server
      await _syncUnsyncedCustomersToServer();

      await _loadCustomersFromLocal();

    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error fetching customers: $e')),
      );
    } finally {
      setState(() => isLoading = false);
    }
  }

  Future<void> _syncUnsyncedCustomersToServer() async {
    final unsyncedCustomers = customerDbHelper.fetchUnsyncedCustomers();
    for (final customer in unsyncedCustomers) {
      try {
        final customerData = {
          'name': customer['name'],
          'phone': customer['phone'],
          'email': customer['email'],
          'company_type': customer['company_type'],
          'contact_address': customer['contact_address'],
          'is_synced': 0,
        };
        final remoteId = await _customerService.createCustomer(customerData);
        if (remoteId != null) {
          await customerDbHelper.markCustomerAsSynced(customer['id'], remoteId);
          print('Customer synced successfully: ${customer['name']}');
        }
      } catch (e) {
        // Skip if sync fails, will try again later
        print('Failed to sync customer ${customer['id']}: $e');
      }
    }
  }

  Future<void> _loadCustomersFromLocal() async {
  try {
    final result = customerDbHelper.fetchCustomers();
    final List<Customer> localCustomers =
        result.map((row) => Customer.fromMap(row)).toList();

    setState(() {
      customers = localCustomers;
    });
  } catch (e) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Error loading local customers: $e')),
    );
  }
}

  @override
  void dispose() {
    _syncTimer?.cancel();
    super.dispose();
  }

// Add in your Customersqlitehelper class


  void _onSort(int columnIndex, bool ascending) {
    setState(() {
      _sortColumnIndex = columnIndex;
      _sortAscending = ascending;
      currentPage = 0; 
      _selectedCustomerIds.clear(); 
      _selectedCustomerId = null;
    });
  }

  void _downloadAsPDF() {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Downloading as PDF...', style: TextStyle(fontFamily: 'Arial'))),
    );
    // debugPrint("Download as PDF tapped");
  
  }

  void _downloadAsExcel() {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Downloading as Excel...', style: TextStyle(fontFamily: 'Arial'))),
    );
    // debugPrint("Download as Excel tapped");

  }

  void _showDownloadOptions() {
    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('Download as', style: TextStyle(fontFamily: 'Arial', fontWeight: FontWeight.bold)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.picture_as_pdf, color: Color.fromARGB(255, 1, 129, 91)),
                title: const Text('PDF', style: TextStyle(fontFamily: 'Arial')),
                onTap: () {
                  Navigator.pop(context); // close dialog
                  _downloadAsPDF(); // call your PDF logic
                },
              ),
              ListTile(
                leading: const Icon(Icons.grid_on, color: Color.fromARGB(255, 1, 129, 91)),
                title: const Text('Excel', style: TextStyle(fontFamily: 'Arial')),
                onTap: () {
                  Navigator.pop(context);
                  _downloadAsExcel(); // call your Excel logic
                },
              ),
            ],
          ),
        );
      },
    );
  }

  void _confirmArchiveCustomer(Customer customer) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Confirm Archive', style: TextStyle(fontFamily: 'Arial', fontWeight: FontWeight.bold)),
        content: Text('Are you sure you want to archive ${customer.name}?', style: const TextStyle(fontFamily: 'Arial')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            style: TextButton.styleFrom(
              foregroundColor: Colors.grey[700],
              textStyle: const TextStyle(fontFamily: 'Arial', fontSize: 16),
            ),
            child: const Text('Cancel', style: TextStyle(fontFamily: 'Arial')),
          ),
          ElevatedButton(
            onPressed: () async {
              Navigator.pop(ctx); // Close dialog
              try {
                await _archiveCustomer(customer.id);
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('Customer "${customer.name}" archived successfully.'), backgroundColor: Colors.green),
                );
                // Optionally refresh the customer list
                await _loadCustomersFromLocal();
              } catch (e) {
                print('Failed to archive customer: $e');
                print('API URL: http://10.10.192.82:8069/mobile/archive_customer/${customer.id}');
                // ScaffoldMessenger.of(context).showSnackBar(
                //   SnackBar(content: Text('Failed to archive customer: $e'), backgroundColor: Colors.red),
                // );
              }
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.orange,
              foregroundColor: Colors.white,
              textStyle: const TextStyle(fontFamily: 'Arial', fontSize: 16, fontWeight: FontWeight.bold),
            ),
            child: const Text('Archive', style: TextStyle(fontFamily: 'Arial')),
          ),
        ],
      ),
    );
  }

  Future<void> _archiveCustomer(int customerId) async {
    try {
      // Find the customer with the given local id
      final customer = customers.firstWhere((c) => c.id == customerId);
      final remoteId = customer.remoteId;
      if (remoteId == null) {
        throw Exception('Remote ID not found for customer $customerId');
      }
      await CustomerService().archiveCustomer(remoteId);
    } catch (e) {
      throw e;
    }
  }

  void _backwardArrow() {
    
      Navigator.pop(context, {
        
      });

  }

void _startPaymentProcessForSelectedCustomers() {
  if (_selectedCustomerIds.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Please select at least one customer to process payment.', style: TextStyle(fontFamily: 'Arial'))),
    );
    return;
  }

  final List<Customer> customersToProcess = customers
      .where((customer) => _selectedCustomerIds.contains(customer.id))
      .toList();

  if (customersToProcess.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('No selected customer found.', style: TextStyle(fontFamily: 'Arial'))),
    );
    return;
  }

  final selected = customersToProcess.first;

  // 👇 Print both IDs and details
  debugPrint("✅ Selected Customer (Local ID: ${selected.id}, Remote ID: ${selected.remoteId})");
  debugPrint("   Name : ${selected.name}");
  debugPrint("   Phone: ${selected.phone}");
  // debugPrint("   Email: ${selected.email}");

  if (selected.remoteId == null) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('This customer is not synced with the server yet.'),
        backgroundColor: Colors.red,
      ),
    );
    return;
  }

  Navigator.pop(context, {
    'id': selected.remoteId,   // ✅ return remoteId
    'name': selected.name,
    'phone': selected.phone,
  });
}

  @override
  Widget build(BuildContext context) {
        final double screenWidth = MediaQuery.of(context).size.width;
    final bool isMobile = screenWidth < 600; 
    // 1. Filtering Logic
    final filteredCustomers = customers.where((c) {
      final lowerCaseSearchQuery = _searchQuery.toLowerCase();
      final matchesSearch = c.name.toLowerCase().contains(lowerCaseSearchQuery) ||
          (c.email ?? '').toLowerCase().contains(lowerCaseSearchQuery) ||
          (c.phone ?? '').toLowerCase().contains(lowerCaseSearchQuery) ||
          c.contactAddress.toLowerCase().contains(lowerCaseSearchQuery) ||
          c.companyType.toLowerCase().contains(lowerCaseSearchQuery);

      final matchesType = _companyFilter == 'all' || c.companyType == _companyFilter;

      return matchesSearch && matchesType;
    }).toList(); // <--- Important: .toList() creates a new mutable list

    // 2. Sorting Logic (APPLY HERE, AFTER FILTERING)
    if (_sortColumnIndex != null) {
      filteredCustomers.sort((a, b) { // Sort the filtered list
        Comparable aValue, bValue;
        switch (_sortColumnIndex) {
          case 0: // S.No column (not sortable, this case is likely for the actual DataColumn index, not internal data index)
            return 0; // Or better, adjust _onSort's columnIndex to skip this
          case 1: // Name (Adjusted index based on DataColumn setup: S.No is 0, Name is 1 if checkbox is removed)
            aValue = a.name.toLowerCase();
            bValue = b.name.toLowerCase();
            break;
          case 2: // Email (Adjusted index)
            aValue = (a.email ?? '').toLowerCase();
            bValue = (b.email ?? '').toLowerCase();
            break;
          case 3: // Phone (Adjusted index)
            aValue = (a.phone ?? '').toLowerCase();
            bValue = (b.phone ?? '').toLowerCase();
            break;
          case 4: // Address (Adjusted index)
            aValue = a.contactAddress.toLowerCase();
            bValue = b.contactAddress.toLowerCase();
            break;
          case 5: // Company Type (Adjusted index)
            aValue = a.companyType.toLowerCase();
            bValue = b.companyType.toLowerCase();
            break;
          default:
            return 0; // For Actions, no sorting
        }
        return _sortAscending ? Comparable.compare(aValue, bValue) : Comparable.compare(bValue, aValue);
      });
    }
    

    // 3. Pagination Logic (applied AFTER filtering and sorting)
    final totalFilteredCustomers = filteredCustomers.length;
    final totalPages = (totalFilteredCustomers / rowsPerPage).ceil();
    final startIndex = currentPage * rowsPerPage;
    final endIndex = (startIndex + rowsPerPage).clamp(0, totalFilteredCustomers);
    final visibleCustomers = filteredCustomers.sublist(startIndex, endIndex);


    final bool allVisibleCustomersSelected =
        visibleCustomers.isNotEmpty && visibleCustomers.every((customer) => _selectedCustomerIds.contains(customer.id));

    return Scaffold(
  appBar: PreferredSize(
        preferredSize: Size.fromHeight(isMobile ? 180 : 120),
        child: AppBar(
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
                padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 10.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        GestureDetector(
                        onTap: _backwardArrow,
  

                          child: Row(
                            children: const [
                              Icon(Icons.arrow_back, color: Colors.white, size: 24),
                              SizedBox(width: 8),
                              Text(
                                'Customer Table',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 20,
                                  fontFamily: 'Arial',
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Flexible( 
                          child: Wrap( 
                            spacing: 10, 
                            runSpacing: 10, 
                            alignment: WrapAlignment.end, 
                            children: [
                              _buildCompanyFilterDropdown(),
                              _buildCreditCustomersButton(),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Container(
                      height: 40,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(28),
                      ),
                      child: TextField(
                        onChanged: (value) {
                          setState(() {
                            _searchQuery = value;
                            currentPage = 0; // Reset pagination on search change
                            _selectedCustomerIds.clear(); // Clear selections on search change
                          });
                        },
                        decoration: const InputDecoration(
                          hintText: 'Search customers...',
                          hintStyle: TextStyle(color: Colors.grey, fontFamily: 'Arial'),
                          border: InputBorder.none,
                          prefixIcon: Icon(Icons.search, color: Colors.grey),
                          contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        ),
                        style: const TextStyle(fontSize: 16, fontFamily: 'Arial', color: Colors.black87),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
           body: isLoading
          ? const Center(child: CircularProgressIndicator(color: Color.fromARGB(255, 1, 129, 91)))
          : Padding(
            
              padding: const EdgeInsets.symmetric(horizontal: 10.0), // Padding for the whole content
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      Wrap(
                        spacing: 12,
                        runSpacing: 12,
                        children: [
//                        ElevatedButton.icon(
//   onPressed: , // ✅ This passes a reference to the function
//   style: ElevatedButton.styleFrom(
//     backgroundColor: Colors.blue[700],
//     padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
//     shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
//   ),
//   icon: const Icon(Icons.sync, color: Colors.white),
//   label: const Text(
//     'SYNC NOW',
//     style: TextStyle(
//       color: Colors.white,
//       fontFamily: 'Arial',
//       fontSize: 13,
//     ),
//   ),
// ),

ElevatedButton.icon(
  onPressed: () async {
    final result = await showDialog<bool>(
      context: context,
      builder: (context) {
        return CreateCustomerPage();
      },
    );

    if (result == true) {
      await _syncCustomersWithServer(); 
      await _loadCustomersFromLocal();
    }
  },
  style: ElevatedButton.styleFrom(
    backgroundColor: const Color.fromARGB(255, 201, 202, 201),
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
  ),
  icon: const Icon(Icons.add, color: Colors.black),
  label: const Text(
    'ADD CUSTOMER',
    style: TextStyle(
      color: Colors.black,
      fontFamily: 'Arial',
      fontSize: 13,
      fontWeight: FontWeight.w600,
    ),
  ),
),
                       // Payment Process Button
                          if (_selectedCustomerIds.isNotEmpty)
                            ElevatedButton.icon(
                              onPressed: _startPaymentProcessForSelectedCustomers,
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color.fromARGB(255, 1, 129, 91),
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                              ),
                              icon: const Icon(Icons.payment, color: Colors.white),
                              label: const Text(
                                'Done',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontFamily: 'Arial',
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),

                          ElevatedButton.icon(
                            onPressed: _showDownloadOptions,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.blueGrey[700],
                              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 10),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                            ),
                            icon: const Icon(Icons.download, color: Colors.white),
                            label: const Text(
                              'DOWNLOAD',
                              style: TextStyle(
                                color: Colors.white,
                                fontFamily: 'Arial',
                                fontSize: 13,
                              ),
                            ),
                          ),
                        ],
                      )
                    ],
                  ),
                  const SizedBox(height: 16),
                  if (visibleCustomers.isEmpty)
                    Expanded(
                      child: Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.person_off, size: 48, color: Colors.grey[400]),
                            const SizedBox(height: 8),
                            Text(
                              _searchQuery.isNotEmpty || _companyFilter != 'all'
                                  ? 'No customers match your criteria.'
                                  : 'No customers found.',
                              style: TextStyle(
                                fontSize: 16,
                                fontFamily: 'Arial',
                                color: Colors.grey[600],
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  else
               Expanded(
  child: SingleChildScrollView(
    
    controller: _verticalTableScrollController, // vertical scroll
    scrollDirection: Axis.vertical,
    child: SingleChildScrollView(
      
      scrollDirection: Axis.horizontal,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          minWidth: MediaQuery.of(context).size.width,
        ),
        
        child: DataTable(
          
          headingRowColor: MaterialStateProperty.resolveWith<Color>(
            (Set<MaterialState> states) => const Color.fromARGB(255, 8, 72, 150),
          ),
          headingTextStyle: _headerStyle,
          columnSpacing: 10,
          dataRowColor: MaterialStateProperty.resolveWith<Color>((states) {
            if (states.contains(MaterialState.selected)) {
              return Colors.blue.withOpacity(0.2);
            }
            return Colors.white;
          }),
          sortColumnIndex: _sortColumnIndex == 0 ? null : _sortColumnIndex,
          sortAscending: _sortAscending,
          showCheckboxColumn: false,
          columns: [
            DataColumn(label: const Text('S.No')),
            DataColumn(
              label: const Text('Name'),
              onSort: (columnIndex, ascending) => _onSort(1, ascending),
            ),
            DataColumn(
              label: const Text('Email'),
              onSort: (columnIndex, ascending) => _onSort(2, ascending),
            ),
            DataColumn(
              label: const Text('Phone'),
              onSort: (columnIndex, ascending) => _onSort(3, ascending),
            ),
            DataColumn(
              label: const Text('Address'),
              onSort: (columnIndex, ascending) => _onSort(4, ascending),
            ),
            DataColumn(
              label: const Text('Company Type'),
              onSort: (columnIndex, ascending) => _onSort(5, ascending),
            ),
            DataColumn(label: const Text('Actions')),
          ],
          rows: visibleCustomers.asMap().entries.map((entry) {
            final int index = entry.key;
            final Customer customer = entry.value;
            final bool isSelected = _selectedCustomerIds.contains(customer.id);

            return DataRow(
              selected: isSelected,
              onSelectChanged: (selected) {
                setState(() {
                  if (selected == true) {
                    _selectedCustomerIds
                      ..clear()
                      ..add(customer.id);
                  } else {
                    _selectedCustomerIds.remove(customer.id);
                  }
                });
              },
              cells: [
                DataCell(Text('${startIndex + index + 1}')),
                DataCell(Text(customer.name)),
                DataCell(Text(customer.email ?? '-')),
                DataCell(Text(customer.phone ?? '-')),
                DataCell(
                  SizedBox(
                    width: 200,
                    child: Text(
                      customer.contactAddress.replaceAll('\n', ', '),
                      overflow: TextOverflow.ellipsis,
                      maxLines: 2,
                    ),
                  ),
                ),
                DataCell(Row(
                  children: [
                    Icon(
                      customer.companyType == 'company' ? Icons.business : Icons.person,
                      size: 18,
                      color: customer.companyType == 'company' ? Colors.blue : Colors.green,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '${customer.companyType[0].toUpperCase()}${customer.companyType.substring(1).toLowerCase()}',
                      style: const TextStyle(fontFamily: 'Arial'),
                    ),
                  ],
                )),
                DataCell(Row(
                  children: [
                    IconButton(
                      icon: const Icon(Icons.edit, color: Colors.blue),
                      tooltip: 'Edit Customer',
                      onPressed: () async {
                        final updatedCustomer = await showDialog(
                          context: context,
                          builder: (_) => EditCustomerPage(customer: customer, posConfig: customer.posConfig),
                        );
                        if (updatedCustomer is Customer) {
                          final idx = customers.indexWhere((c) => c.id == updatedCustomer.id);
                          if (idx != -1) {
                            setState(() {
                              customers[idx] = updatedCustomer;
                            });
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text('Customer "${updatedCustomer.name}" updated.'), backgroundColor: Colors.green),
                            );
                          }
                        }
                      },
                    ),
                 IconButton(
  icon: const Icon(Icons.archive, color: Colors.deepOrange),
  tooltip: 'Archive Customer',
  onPressed: () => _confirmArchiveCustomer(customer),
),

                  ],
                )),
              ],
            );
          }).toList(),
        ),
      ),
    ),
  ),
),

                  // --- Pagination controls (Footer) ---
                  if (!isLoading && totalFilteredCustomers > 0)
                    _buildFooter(
                      totalFilteredCustomers,
                      startIndex,
                      endIndex,
                      totalPages,
                    ),
                ],
              ),
            ),
    );
  
  }

  Widget _buildFooter(int total, int start, int end, int totalPages) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.grey.shade100,
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(8)),
        border: Border.all(color: Colors.grey.shade300, width: 1),
      ),
      child: Row(
        children: [
          Row(
            children: [
              const Text("Rows per page:", style: TextStyle(fontFamily: 'Arial', fontSize: 13, color: Colors.black87)),
              const SizedBox(width: 8),
              DropdownButton<int>(
                value: rowsPerPage,
                items: [5, 10, 20, 50].map((e) {
                  return DropdownMenuItem(value: e, child: Text(e.toString(), style: const TextStyle(fontFamily: 'Arial')));
                }).toList(),
                onChanged: (value) {
                  if (value != null) {
                    setState(() {
                      rowsPerPage = value;
                      currentPage = 0; // Reset page when rows per page changes
                      _selectedCustomerIds.clear(); // Clear selections on rows per page change
                    });
                  }
                },
                style: const TextStyle(fontFamily: 'Arial', color: Colors.black87),
                icon: const Icon(Icons.arrow_drop_down, color: Color.fromARGB(255, 1, 129, 91)),
                underline: const SizedBox(),
              ),
            ],
          ),
          const Spacer(),
          Text("${start + 1}–$end of $total", style: const TextStyle(fontFamily: 'Arial', fontSize: 13, color: Colors.black87)),
          IconButton(
            icon: const Icon(Icons.chevron_left),
            onPressed: currentPage > 0
                ? () => setState(() {
                      currentPage--;
                      _selectedCustomerIds.clear(); // Clear selections on page navigation
                    })
                : null,
            color: const Color.fromARGB(255, 1, 129, 91),
            disabledColor: Colors.grey[400],
          ),
          IconButton(
            icon: const Icon(Icons.chevron_right),
            onPressed: (currentPage + 1) < totalPages
                ? () => setState(() {
                      currentPage++;
                      _selectedCustomerIds.clear(); // Clear selections on page navigation
                    })
                : null,
            color: const Color.fromARGB(255, 1, 129, 91),
            disabledColor: Colors.grey[400],
          ),
        ],
      ),
    );
  }
   Widget _buildCompanyFilterDropdown() {
    return Container(
      height: 40,
      padding: const EdgeInsets.symmetric(horizontal: 5),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: Colors.white, width: 0.8),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: _companyFilter,
          dropdownColor: Colors.white,
          icon: const Icon(Icons.arrow_drop_down, color: Colors.white, size: 24),
          selectedItemBuilder: (BuildContext context) {
            return <String>['all', 'person', 'company'].map<Widget>((String itemValue) {
              return Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  itemValue.toUpperCase(),
                  style: const TextStyle(
                    color: Colors.white,
                    fontFamily: 'Arial',
                    fontSize: 14,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              );
            }).toList();
          },
          items: const [
            DropdownMenuItem(value: 'all', child: Text('All', style: TextStyle(color: Colors.black, fontFamily: 'Arial'))),
            DropdownMenuItem(value: 'person', child: Text('Person', style: TextStyle(color: Colors.black, fontFamily: 'Arial'))),
            DropdownMenuItem(value: 'company', child: Text('Company', style: TextStyle(color: Colors.black, fontFamily: 'Arial'))),
          ],
          onChanged: (value) {
            if (value != null) {
              setState(() {
                _companyFilter = value;
                currentPage = 0;
                _selectedCustomerIds.clear();
              });
            }
          },
        ),
      ),
    );
  }
Widget _buildCreditCustomersButton() {
    return ElevatedButton.icon(
      onPressed: () {
        Navigator.push(
          context,
          MaterialPageRoute(builder: (context) => const CreditCustomersPage()),
        );
      },
      style: ElevatedButton.styleFrom(
        foregroundColor: Colors.black, // Text/icon color
        backgroundColor: Colors.white, // Match dropdown background
        elevation: 0,
        side: const BorderSide(color: Colors.grey), // Match dropdown border
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(6), // Slight curve like dropdown
        ),
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 10),
        minimumSize: const Size(180, 48), // Match dropdown height
      ),
      icon: const Icon(Icons.credit_score, size: 20, color: Color.fromARGB(255, 4, 83, 63)),
      label: const Text(
        'Credit Customers',
        style: TextStyle(
          color: Color.fromARGB(255, 4, 83, 63),
          fontSize: 15,
          fontWeight: FontWeight.bold,
          fontFamily: 'Arial',
        ),
      ),
    );
  }


}
