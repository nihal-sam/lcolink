import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'customer_detail_page.dart';
import 'app_data.dart';

class CustomerListPage extends StatefulWidget {
  final String? bookFilter;

  const CustomerListPage({
    super.key,
    this.bookFilter,
  });

  @override
  State<CustomerListPage> createState() => _CustomerListPageState();
}

class _CustomerListPageState extends State<CustomerListPage> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  final GlobalKey _codeButtonKey = GlobalKey(); // Used to position the code dropdown

  // Data & State
  List<dynamic> _allCustomers = [];
  List<dynamic> _filteredCustomers = [];
  bool _isLoading = true;
  bool _hasError = false;

  // Search Bar State
  bool _showFilterBar = false; // Controls the entire yellow bar
  bool _isSearchExpanded = false; // Controls the search input specifically
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = "";

  // Highlight State (To track the last clicked customer)
  int? _lastViewedId;

  // --- Quick Filters ---
  String? _quickStatusFilter;
  List<String> _selectedCodes = []; // Multi-Select Code Filter

  // --- Drawer Filters ---
  String? _selectedName;
  String? _selectedMobile;
  String? _selectedStreet;

  // Dropdown Data Sources
  List<String> _availableNames = [];
  List<String> _availableMobiles = [];
  List<String> _availableStreets = [];
  List<String> _availableCodes = [];

  @override
  void initState() {
    super.initState();
    SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.dark,
    ));

    _fetchCustomers();
  }

  // --- FETCHING DATA ---
  Future<void> _fetchCustomers() async {
    setState(() { _isLoading = true; _hasError = false; });

    String bookToFetch = widget.bookFilter ?? "GARDEN";
    String encodedBook = Uri.encodeComponent(bookToFetch);

    final Uri url = Uri.parse("https://beta.lcolink.in/api/customer/list?book=$encodedBook");

    try {
      final response = await http.get(url, headers: {
        "Content-Type": "application/json",
        "Accept": "application/json",
        "token": AppData().authToken,
      });

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data['error'] == false) {
          if (mounted) {
            setState(() {
              _allCustomers = data['data'] ?? [];
              _filteredCustomers = _allCustomers;
              _populateFilterDropdowns();
              _isLoading = false;
            });
          }
        } else {
          _handleError();
        }
      } else {
        _handleError();
      }
    } catch (e) {
      _handleError();
    }
  }

  void _populateFilterDropdowns() {
    Set<String> names = {};
    Set<String> mobiles = {};
    Set<String> streets = {};
    Set<String> codes = {};

    for (var item in _allCustomers) {
      if (item['name'] != null && item['name'].toString().isNotEmpty) names.add(item['name'].toString());
      if (item['mobile'] != null && item['mobile'].toString().isNotEmpty) mobiles.add(item['mobile'].toString());
      if (item['street'] != null && item['street'].toString().isNotEmpty) streets.add(item['street'].toString());
      if (item['code'] != null && item['code'].toString().isNotEmpty) codes.add(item['code'].toString());
    }

    _availableNames = names.toList()..sort();
    _availableMobiles = mobiles.toList()..sort();
    _availableStreets = streets.toList()..sort();
    _availableCodes = codes.toList()..sort();
  }

  void _handleError() {
    if (mounted) setState(() { _isLoading = false; _hasError = true; });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  // --- DEEP VALUE EXTRACTOR FOR SEARCH ---
  String _extractAllValues(dynamic data) {
    if (data == null) return "";
    if (data is String) return "$data ";
    if (data is num || data is bool) return "${data.toString()} ";
    if (data is Iterable) {
      return data.map((e) => _extractAllValues(e)).join("");
    }
    if (data is Map) {
      return data.values.map((v) => _extractAllValues(v)).join("");
    }
    return "";
  }

  // --- FILTER LOGIC (INSTANT SEARCH) ---
  void _performSearch() {
    setState(() {
      String query = _searchQuery.toLowerCase().trim();
      List<String> searchTerms = query.isNotEmpty ? query.split(RegExp(r'\s+')) : [];

      _filteredCustomers = _allCustomers.where((item) {
        final String name = (item['name'] ?? "").toString();
        final String mobile = (item['mobile'] ?? "").toString();
        final String status = (item['status'] ?? "").toString();
        final String street = (item['street'] ?? "").toString();
        final String code = (item['code'] ?? "").toString();

        // 1. Text Search (Omni-Search)
        bool matchesQuery = true;
        if (searchTerms.isNotEmpty) {
          String searchableString = _extractAllValues(item).toLowerCase();
          for (String term in searchTerms) {
            if (!searchableString.contains(term)) {
              matchesQuery = false;
              break;
            }
          }
        }

        // 2. Quick Status Filter
        bool matchesQuickStatus = true;
        if (_quickStatusFilter == "Active") {
          matchesQuickStatus = status.toLowerCase() == "active";
        } else if (_quickStatusFilter == "Non-Active") {
          matchesQuickStatus = status.toLowerCase() != "active";
        }

        // 3. Multi-Select Code Filter
        bool matchesQuickCode = _selectedCodes.isEmpty || _selectedCodes.contains(code);

        // 4. Drawer Filters
        bool matchesName = _selectedName == null || name == _selectedName;
        bool matchesMobile = _selectedMobile == null || mobile == _selectedMobile;
        bool matchesStreet = _selectedStreet == null || street == _selectedStreet;

        return matchesQuery && matchesQuickStatus && matchesQuickCode && matchesName && matchesMobile && matchesStreet;
      }).toList();
    });
  }

  void _applyDrawerFilters() {
    _performSearch();
    Navigator.pop(context); // Close Drawer
  }

  void _resetFilters() {
    setState(() {
      _selectedName = null;
      _selectedMobile = null;
      _selectedStreet = null;
      _quickStatusFilter = null;
      _selectedCodes.clear();
      _searchController.clear();
      _searchQuery = "";
      _isSearchExpanded = false;
      _filteredCustomers = _allCustomers;
    });
    Navigator.pop(context);
  }

  // --- CUSTOM DROPDOWN MULTI-SELECT OVERLAY FOR CODE ---
  void _showCodeDropdownOverlay() {
    final RenderBox? box = _codeButtonKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null) return;

    final Offset position = box.localToGlobal(Offset.zero);

    showDialog(
        context: context,
        barrierColor: Colors.transparent, // Tapping anywhere outside closes it
        builder: (context) {
          return Stack(
            children: [
              Positioned(
                top: position.dy + box.size.height + 8,
                right: 15,
                width: 180,
                child: Material(
                  color: Colors.white,
                  elevation: 10,
                  shadowColor: Colors.black.withOpacity(0.3),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  child: StatefulBuilder(
                      builder: (context, setDropdownState) {
                        bool isAllSelected = _selectedCodes.length == _availableCodes.length && _availableCodes.isNotEmpty;

                        return Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            // --- "ALL" SELECTOR BUTTON ---
                            InkWell(
                              onTap: () {
                                setDropdownState(() {
                                  if (isAllSelected) {
                                    _selectedCodes.clear();
                                  } else {
                                    _selectedCodes = List.from(_availableCodes);
                                  }
                                });
                                setState(() {}); // Update main UI icon
                                _performSearch(); // Apply instantly
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                                decoration: BoxDecoration(
                                    color: isAllSelected ? const Color(0xFFFFD600).withOpacity(0.4) : Colors.grey.shade50,
                                    border: Border(bottom: BorderSide(color: Colors.grey.shade300)),
                                    borderRadius: const BorderRadius.only(topLeft: Radius.circular(12), topRight: Radius.circular(12))
                                ),
                                child: Row(
                                  children: [
                                    Text(
                                        "All Codes",
                                        style: TextStyle(
                                            fontFamily: 'Sora',
                                            fontSize: 14,
                                            fontWeight: isAllSelected ? FontWeight.bold : FontWeight.normal,
                                            color: isAllSelected ? Colors.black : Colors.black87
                                        )
                                    ),
                                    const Spacer(),
                                    if (isAllSelected)
                                      const Icon(Icons.check, color: Colors.black, size: 18),
                                  ],
                                ),
                              ),
                            ),

                            // --- INDIVIDUAL OPTIONS LIST (Instantly applies) ---
                            Container(
                              constraints: const BoxConstraints(maxHeight: 250),
                              child: ListView.builder(
                                shrinkWrap: true,
                                padding: const EdgeInsets.symmetric(vertical: 4),
                                itemCount: _availableCodes.length,
                                itemBuilder: (context, index) {
                                  String code = _availableCodes[index];
                                  bool isSelected = _selectedCodes.contains(code);

                                  return InkWell(
                                    onTap: () {
                                      setDropdownState(() {
                                        if (isSelected) _selectedCodes.remove(code);
                                        else _selectedCodes.add(code);
                                      });
                                      setState(() {}); // Update main UI icon
                                      _performSearch(); // Apply instantly
                                    },
                                    child: AnimatedContainer(
                                      duration: const Duration(milliseconds: 200),
                                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                                      decoration: BoxDecoration(
                                        color: isSelected ? const Color(0xFFFFD600).withOpacity(0.4) : Colors.transparent,
                                      ),
                                      child: Row(
                                        children: [
                                          Text(
                                              code,
                                              style: TextStyle(
                                                  fontFamily: 'Sora',
                                                  fontSize: 14,
                                                  fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                                                  color: isSelected ? Colors.black : Colors.black87
                                              )
                                          ),
                                        ],
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),
                          ],
                        );
                      }
                  ),
                ),
              ),
            ],
          );
        }
    );
  }

  // --- ICONS ONLY: STATUS DROPDOWN ---
  Widget _buildStatusFilterIcon() {
    bool hasStatus = _quickStatusFilter != null && _quickStatusFilter != "All";

    return PopupMenuButton<String>(
      onSelected: (val) {
        setState(() => _quickStatusFilter = val == "All" ? null : val);
        _performSearch();
      },
      color: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      itemBuilder: (context) => ["All", "Active", "Non-Active"].map((String item) => PopupMenuItem<String>(
        value: item,
        child: Text(item, style: TextStyle(
          fontFamily: 'Sora',
          fontSize: 13,
          fontWeight: _quickStatusFilter == item || (_quickStatusFilter == null && item == "All") ? FontWeight.bold : FontWeight.normal,
          color: _quickStatusFilter == item || (_quickStatusFilter == null && item == "All") ? Colors.black : Colors.black87,
        )),
      )).toList(),
      child: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
            color: hasStatus ? Colors.white : Colors.white.withOpacity(0.2),
            borderRadius: BorderRadius.circular(8)
        ),
        child: Icon(Icons.toggle_on, color: hasStatus ? const Color(0xFFFFD600) : Colors.white, size: 20),
      ),
    );
  }

  // --- ICONS ONLY: MULTI-SELECT CODE BUTTON ---
  Widget _buildCodeFilterIcon() {
    bool hasSelection = _selectedCodes.isNotEmpty;

    return GestureDetector(
      key: _codeButtonKey,
      onTap: _showCodeDropdownOverlay,
      child: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
            color: hasSelection ? Colors.white : Colors.white.withOpacity(0.2),
            borderRadius: BorderRadius.circular(8)
        ),
        child: Icon(Icons.qr_code_2, color: hasSelection ? const Color(0xFFFFD600) : Colors.white, size: 20),
      ),
    );
  }

  // --- SMART FILTER HEADER ROW ---
  Widget _buildFilterHeader() {
    bool hasActiveSearch = _searchQuery.isNotEmpty && !_isSearchExpanded;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOutCubic,
      height: _showFilterBar ? 60 : 0,
      color: const Color(0xFFFFD600),
      padding: const EdgeInsets.fromLTRB(15, 0, 10, 15),
      child: _showFilterBar ? Row(
          children: [

            // 1. ISOLATED SEARCH AREA (With 'X' always visible outside the white box!)
            AnimatedContainer(
              duration: const Duration(milliseconds: 300),
              curve: Curves.easeOutCubic,
              width: _isSearchExpanded ? 200 : 36, // Expands to fixed width
              height: 38,
              child: _isSearchExpanded
                  ? Row(
                children: [
                  // The White Search Bar
                  Expanded(
                    child: Container(
                      height: 38,
                      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)),
                      child: TextField(
                        controller: _searchController,
                        autofocus: true,
                        onChanged: (val) {
                          setState(() => _searchQuery = val);
                          _performSearch();
                        },
                        style: const TextStyle(fontSize: 14, fontFamily: 'Sora'),
                        decoration: const InputDecoration(
                          hintText: "Search anything...",
                          border: InputBorder.none,
                          isDense: true,
                          contentPadding: EdgeInsets.symmetric(horizontal: 15, vertical: 10),
                        ),
                      ),
                    ),
                  ),
                  // The 'X' Button ALWAYS visible when search bar is open!
                  GestureDetector(
                    onTap: () {
                      _searchController.clear();
                      setState(() {
                        _searchQuery = "";
                        _isSearchExpanded = false; // Collapses fully back to icon
                        _performSearch();
                      });
                    },
                    child: const Padding(
                      padding: EdgeInsets.only(left: 8),
                      child: Icon(Icons.close, color: Colors.white, size: 22),
                    ),
                  ),
                ],
              )
                  : GestureDetector(
                onTap: () {
                  setState(() {
                    _isSearchExpanded = true;
                  });
                },
                child: Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                      color: hasActiveSearch ? Colors.white : Colors.white.withOpacity(0.2),
                      borderRadius: BorderRadius.circular(8)
                  ),
                  child: Icon(Icons.search, color: hasActiveSearch ? const Color(0xFFFFD600) : Colors.white, size: 20),
                ),
              ),
            ),

            const SizedBox(width: 8),

            // 2. RIGHT SIDE ICONS (Always perfectly aligned)
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                reverse: true, // Forces right alignment cleanly
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    // Status Filter Icon
                    _buildStatusFilterIcon(),
                    const SizedBox(width: 8),

                    // Multi-Select Code Overlay Icon
                    _buildCodeFilterIcon(),
                    const SizedBox(width: 8),

                    // Drawer Trigger Icon (Changed to 3-dotted icon)
                    GestureDetector(
                      onTap: () => _scaffoldKey.currentState?.openDrawer(),
                      child: Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                            color: Colors.white.withOpacity(0.2),
                            borderRadius: BorderRadius.circular(8)
                        ),
                        child: const Icon(Icons.more_vert, color: Colors.white, size: 20), // <--- NEW ICON HERE
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ]
      ) : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    String title = widget.bookFilter ?? "GARDEN";

    return Scaffold(
      key: _scaffoldKey,
      backgroundColor: const Color(0xFFFFF0A1),

      // --- OLD DRAWER (FILTERS) ---
      drawer: Drawer(
        width: MediaQuery.of(context).size.width * 0.85,
        backgroundColor: Colors.white,
        shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.only(topRight: Radius.circular(20), bottomRight: Radius.circular(20))
        ),
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.fromLTRB(20, 60, 20, 20),
              color: const Color(0xFFFFD600),
              width: double.infinity,
              child: const Row(
                children: [
                  Icon(Icons.filter_alt, color: Colors.white, size: 28),
                  SizedBox(width: 15),
                  Text("Filters", style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: Colors.white, fontFamily: 'Sora')),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  _buildLabel("Filter by Name"),
                  DropdownButtonFormField<String>(
                    value: _selectedName,
                    isExpanded: true,
                    decoration: _inputDecoration("Select Name"),
                    items: _availableNames.map((val) => DropdownMenuItem(value: val, child: Text(val, overflow: TextOverflow.ellipsis))).toList(),
                    onChanged: (val) => setState(() => _selectedName = val),
                  ),
                  const SizedBox(height: 20),

                  _buildLabel("Filter by Mobile"),
                  DropdownButtonFormField<String>(
                    value: _selectedMobile,
                    isExpanded: true,
                    decoration: _inputDecoration("Select Mobile"),
                    items: _availableMobiles.map((val) => DropdownMenuItem(value: val, child: Text(val))).toList(),
                    onChanged: (val) => setState(() => _selectedMobile = val),
                  ),
                  const SizedBox(height: 20),

                  _buildLabel("Filter by Street"),
                  DropdownButtonFormField<String>(
                    value: _selectedStreet,
                    isExpanded: true,
                    decoration: _inputDecoration("Select Street"),
                    items: _availableStreets.map((val) => DropdownMenuItem(value: val, child: Text(val, overflow: TextOverflow.ellipsis))).toList(),
                    onChanged: (val) => setState(() => _selectedStreet = val),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(20),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _resetFilters,
                      style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 15), side: const BorderSide(color: Colors.grey), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
                      child: const Text("Reset", style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold, fontFamily: 'Sora')),
                    ),
                  ),
                  const SizedBox(width: 15),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: _applyDrawerFilters,
                      style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFFFD600), padding: const EdgeInsets.symmetric(vertical: 15), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
                      child: const Text("Submit", style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontFamily: 'Sora')),
                    ),
                  ),
                ],
              ),
            )
          ],
        ),
      ),

      appBar: AppBar(
        backgroundColor: const Color(0xFFFFD600),
        elevation: 0,
        centerTitle: true,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios, color: Colors.white, size: 20),
          onPressed: () => Navigator.pop(context),
        ),
        // --- CUSTOM BOOK ICON & TITLE HEADER ---
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.menu_book_rounded, color: Color(0xFF007AFF), size: 22), // Matching Dashboard Blue
            const SizedBox(width: 8),
            Text(
              title,
              style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold, fontFamily: 'Sora'),
            ),
          ],
        ),
        actions: [
          // Filter Icon to Toggle Search Bar Area
          Padding(
            padding: const EdgeInsets.only(right: 15.0),
            child: IconButton(
              icon: Icon(_showFilterBar ? Icons.filter_list_off : Icons.filter_list, color: Colors.white, size: 26),
              onPressed: () {
                setState(() {
                  _showFilterBar = !_showFilterBar;
                });
              },
            ),
          ),
        ],
      ),

      body: Column(
        children: [
          // Filter Bar
          _buildFilterHeader(),

          // --- CUSTOMER LIST ---
          Expanded(child: _buildBody()),
        ],
      ),
    );
  }

  Widget _buildBody() {
    if (_isLoading) {
      return _buildShimmerList();
    }
    else if (_hasError) {
      return _buildErrorState();
    }
    else if (_filteredCustomers.isEmpty) {
      return const Center(child: Text("No records found", style: TextStyle(fontFamily: 'Sora', color: Colors.grey)));
    }
    else {
      return ListView.separated(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 100),
        itemCount: _filteredCustomers.length,
        separatorBuilder: (context, index) => const SizedBox(height: 12),
        itemBuilder: (context, index) {
          final Map<String, dynamic> item = Map<String, dynamic>.from(_filteredCustomers[index]);
          return _buildCustomerCard(item);
        },
      );
    }
  }

  Widget _buildLabel(String text) => Padding(padding: const EdgeInsets.only(bottom: 8.0, left: 4.0), child: Text(text, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, fontFamily: 'Sora')));
  InputDecoration _inputDecoration(String hint) => InputDecoration(hintText: hint, filled: true, fillColor: Colors.grey[100], border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none), contentPadding: const EdgeInsets.symmetric(horizontal: 15, vertical: 15));

  Widget _buildErrorState() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.error_outline, size: 50, color: Colors.grey),
          const SizedBox(height: 10),
          const Text("Something went wrong", style: TextStyle(color: Colors.grey, fontFamily: 'Sora')),
          const SizedBox(height: 10),
          ElevatedButton(
            onPressed: _fetchCustomers,
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFFFD600)),
            child: const Text("Retry", style: TextStyle(color: Colors.black)),
          )
        ],
      ),
    );
  }

  Widget _buildCustomerCard(Map<String, dynamic> item) {
    String name = item['name'] ?? "Unknown";
    String code = item['code'] ?? "-";
    String mobile = item['mobile'] ?? "-";
    String status = item['status'] ?? "Unknown";
    String address = "${item['detail']?['door'] ?? ''}, ${item['street'] ?? ''}".replaceAll(RegExp(r'^, | , '), '');
    int currentId = item['id'];

    bool isActive = status.toLowerCase() == "active";
    Color statusBg = isActive ? Colors.green.shade50 : Colors.red.shade50;
    Color statusColor = isActive ? Colors.green : Colors.red;

    // --- HIGHLIGHT LOGIC ---
    bool isHighlighted = _lastViewedId == currentId;

    return GestureDetector(
      onTap: () async {
        setState(() {
          _lastViewedId = currentId;
        });

        await Navigator.push(
            context,
            MaterialPageRoute(builder: (context) => CustomerDetailPage(customerData: item))
        );
      },
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.03), blurRadius: 10, offset: const Offset(0, 2))],
          border: isHighlighted ? Border.all(color: const Color(0xFFFFD600), width: 2.5) : null,
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              color: isHighlighted ? const Color(0xFFFFD600).withOpacity(0.2) : Colors.transparent,
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                        name,
                        style: const TextStyle(fontSize: 14.0, fontWeight: FontWeight.bold, fontFamily: 'Sora', color: Colors.black87),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(color: statusBg, borderRadius: BorderRadius.circular(20)),
                    child: Text(status.toUpperCase(), style: TextStyle(color: statusColor, fontSize: 10, fontWeight: FontWeight.bold, fontFamily: 'Sora')),
                  ),
                ],
              ),
            ),

            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Column(
                children: [
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                            color: Colors.blue.shade50,
                            borderRadius: BorderRadius.circular(6)
                        ),
                        child: const Icon(Icons.qr_code_2, size: 18, color: Colors.blueAccent),
                      ),
                      const SizedBox(width: 8),
                      Text("Code: $code", style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, fontFamily: 'Sora', color: Colors.grey[800])),

                      const Spacer(),

                      const Icon(Icons.phone_android, size: 16, color: Colors.grey),
                      const SizedBox(width: 4),
                      Text(mobile, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, fontFamily: 'Sora', color: Colors.grey[700])),
                    ],
                  ),
                  const SizedBox(height: 8),
                    Row(
                      children: [
                        const Icon(Icons.location_on_outlined, size: 14, color: Colors.grey),
                        const SizedBox(width: 4),
                        Expanded(child: Text(address, style: TextStyle(fontSize: 11, fontFamily: 'Sora', color: Colors.grey[600]), maxLines: 1, overflow: TextOverflow.ellipsis)),
                      ],
                    ),

                  ],
                ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildShimmerList() {
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 100),
      itemCount: 10,
      separatorBuilder: (context, index) => const SizedBox(height: 12),
      itemBuilder: (context, index) => const ShimmerContactCard(),
    );
  }
}

class ShimmerContactCard extends StatelessWidget {
  const ShimmerContactCard({super.key});
  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
      child: const Row(
        children: [
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [ShimmerWidget.rectangular(height: 14, width: 140), SizedBox(height: 10), Row(children: [ShimmerWidget.circular(width: 12, height: 12), SizedBox(width: 4), ShimmerWidget.rectangular(height: 12, width: 80)])])),
          ShimmerWidget.rectangular(height: 20, width: 60),
        ],
      ),
    );
  }
}

class ShimmerWidget extends StatefulWidget {
  final double width;
  final double height;
  final ShapeBorder shapeBorder;
  const ShimmerWidget.rectangular({super.key, this.width = double.infinity, required this.height}) : shapeBorder = const RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(6)));
  const ShimmerWidget.circular({super.key, required this.width, required this.height}) : shapeBorder = const CircleBorder();
  @override
  State<ShimmerWidget> createState() => _ShimmerWidgetState();
}

class _ShimmerWidgetState extends State<ShimmerWidget> with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _animation;
  @override
  void initState() { super.initState(); _controller = AnimationController(vsync: this, duration: const Duration(milliseconds: 1500))..repeat(); _animation = Tween<double>(begin: -1.0, end: 2.0).animate(CurvedAnimation(parent: _controller, curve: Curves.easeInOutSine)); }
  @override
  void dispose() { _controller.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(animation: _controller, builder: (context, child) {
      return Container(width: widget.width, height: widget.height, decoration: ShapeDecoration(shape: widget.shapeBorder, gradient: LinearGradient(begin: Alignment.centerLeft, end: Alignment.centerRight, stops: [0.0, 0.5 + (_animation.value * 0.5), 1.0], colors: [Colors.grey[300]!, Colors.grey[100]!, Colors.grey[300]!], transform: _SlidingGradientTransform(slidePercent: _animation.value))));
    });
  }
}

class _SlidingGradientTransform extends GradientTransform {
  const _SlidingGradientTransform({required this.slidePercent});
  final double slidePercent;
  @override
  Matrix4? transform(Rect bounds, {TextDirection? textDirection}) { return Matrix4.translationValues(bounds.width * slidePercent, 0.0, 0.0); }
}