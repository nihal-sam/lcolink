import 'dart:convert';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart' hide TextDirection;
import 'package:isar/isar.dart';
import 'package:path_provider/path_provider.dart';
import 'app_data.dart';
import 'customer_log_model.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'login_page.dart';

class CustomerDetailPage extends StatefulWidget {
  final Map<String, dynamic> customerData;
  const CustomerDetailPage({super.key, required this.customerData});
  @override
  State<CustomerDetailPage> createState() => _CustomerDetailPageState();
}

class _CustomerDetailPageState extends State<CustomerDetailPage> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  final ScrollController _logScrollController = ScrollController();
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _topSearchFocusNode = FocusNode();
  Isar? _isar;

  // --- DATA FETCHING & UI STATES ---
  bool _isLoadingOlder = false;
  bool _isLoadingNewer = false;
  bool _showNoMoreOlder = false;
  bool _showNoMoreNewer = false;
  Timer? _olderMessageTimer;
  Timer? _newerMessageTimer;
  bool _showNewDataLoaded = false;
  Timer? _newDataMessageTimer;
  Set<int> _highlightedNewLogIds = {};

  final GlobalKey _createdDateKey = GlobalKey();
  final GlobalKey _filterButtonKey = GlobalKey();
  List<Map<String, dynamic>> _customerLogs = [];
  final Set<int> _existingLogIds = {};

  bool _showFilterBar = false;
  String _searchQuery = "";
  bool _isSearchExpanded = false;
  List<String> _selectedFilters = [];
  List<String> _availableFilters = [];
  DateTimeRange? _filterDateRange;

  bool _isLoadingLogs = true;
  bool _hasLogError = false;
  bool _isPaying = false;
  bool _isFetchingNetwork = false;
  int? _beforeId;
  int? _afterId;
  bool _serverReturnedNullBefore = false;
  bool _serverReturnedNullAfter = false;

  late int _customerId;
  double _totalDues = 0.0;

  bool _isInfoExpanded = false;
  bool _isDetailsExpanded = false;
  bool _isRequestExpanded = false;
  String? _activeRequestForm;

  // ==========================================
  // --- MULTI-ACCOUNT STATE VARIABLES ---
  // ==========================================
  Map<String, List<Map<String, dynamic>>> _accountBills = {};
  Map<String, int> _advanceMonths = {};
  Map<String, TextEditingController> _concessionControllers = {};
  Map<String, bool> _showAdjustments = {};
  String? _activeSmartcard;

  // --- GLOBAL (BOTTOM BOX) CONTROLLERS & TOGGLES ---
  final TextEditingController _globalDiscountController = TextEditingController();
  final TextEditingController _globalBalanceController = TextEditingController();
  final TextEditingController _globalRemarksController = TextEditingController();

  bool _showGlobalDiscountBox = false;
  bool _showGlobalRemarkBox = false;

  // --- BACKUP STATE VARIABLES ---
  Map<String, List<Map<String, dynamic>>> _backupBills = {};
  Map<String, int> _backupAdvanceMonths = {};
  Map<String, String> _backupConcession = {};
  String _backupGlobalDiscount = "";
  String _backupGlobalBalance = "";
  String _backupGlobalRemarks = "";

  List<dynamic> _duesAccounts = [];
  bool _isLoadingDues = false;
  bool _isDuesFetched = false;

  final GlobalKey _discountBoxKey = GlobalKey();
  final GlobalKey _remarksBoxKey = GlobalKey();
  final Map<String, GlobalKey> _accountKeys = {};

  void _scrollToKey(GlobalKey key) {
    Future.delayed(const Duration(milliseconds: 300), () {
      if (key.currentContext != null) {
        Scrollable.ensureVisible(
          key.currentContext!,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOutCubic,
          alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        );
      }
    });
  }

  @override
  void initState() {
    super.initState();
    _customerId = int.tryParse(widget.customerData['id']?.toString() ?? "0") ?? 0;
    _calculateTotalDues();
    _fetchPaymentDues();
    SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(statusBarColor: Colors.transparent, statusBarIconBrightness: Brightness.light));
    _topSearchFocusNode.addListener(() { if (mounted) setState(() {}); });
    _logScrollController.addListener(_onScroll);
    _initDataStrategy();
  }

  @override
  void dispose() {
    _logScrollController.removeListener(_onScroll);
    _logScrollController.dispose();
    _searchController.dispose();
    _topSearchFocusNode.dispose();
    _olderMessageTimer?.cancel();
    _newerMessageTimer?.cancel();
    _newDataMessageTimer?.cancel();

    for (var c in _concessionControllers.values) { c.dispose(); }
    _globalDiscountController.dispose();
    _globalBalanceController.dispose();
    _globalRemarksController.dispose();
    super.dispose();
  }

  // ==========================================
  // --- MULTI-ACCOUNT LOGIC & MATH ---
  // ==========================================
  double _getAccountTotal(String smartcard) {
    List<Map<String, dynamic>> bills = _accountBills[smartcard] ?? [];
    double totalBills = bills.where((b) => b['selected'] == true).fold(0.0, (sum, item) => sum + item['amount']);

    double concession = double.tryParse(_concessionControllers[smartcard]?.text ?? "0") ?? 0.0;
    double advanceAmount = ((_advanceMonths[smartcard] ?? 0) * 300.0) - concession;
    if (advanceAmount < 0) advanceAmount = 0;

    return totalBills + advanceAmount;
  }

  double get _calculatedGrandTotal {
    double grandTotal = 0.0;
    for (var smartcard in _accountBills.keys) {
      grandTotal += _getAccountTotal(smartcard);
    }

    double globalDisc = double.tryParse(_globalDiscountController.text) ?? 0.0;
    double globalBal = double.tryParse(_globalBalanceController.text) ?? 0.0;

    double finalTotal = grandTotal - (globalDisc + globalBal);
    return finalTotal > 0 ? finalTotal : 0.0;
  }

  int get _selectedGrandDuesCount {
    int count = 0;
    for (var bills in _accountBills.values) {
      count += bills.where((b) => b['selected'] == true).length;
    }
    return count;
  }

  void _toggleBillSelection(String smartcard, int index) {
    var bills = _accountBills[smartcard] ?? [];
    int lastSelectedIndex = -1;
    for (int i = 0; i < bills.length; i++) {
      if (bills[i]['selected']) lastSelectedIndex = i;
    }

    setState(() {
      if (bills[index]['selected']) {
        if (index == lastSelectedIndex) bills[index]['selected'] = false;
        else ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Please clear newer dues first.", style: TextStyle(fontFamily: 'Sora')), duration: Duration(seconds: 1)));
      } else {
        if (index == lastSelectedIndex + 1) bills[index]['selected'] = true;
        else ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Please select older dues first.", style: TextStyle(fontFamily: 'Sora')), duration: Duration(seconds: 1)));
      }
    });
  }

  Future<void> _fetchPaymentDues() async {
    setState(() => _isLoadingDues = true);
    try {
      final url = Uri.parse("https://beta.lcolink.in/api/payment/$_customerId/payables");
      final response = await http.get(url, headers: {"Content-Type": "application/json", "token": AppData().authToken});

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data['error'] == false && data['data'] != null) {
          final dataMap = data['data'] ?? {};
          final postpaid = dataMap['postpaid'] ?? [];
          final prepaid = dataMap['prepaid'] ?? [];
          final purchases = dataMap['purchases'] ?? [];

          List<dynamic> combinedAccounts = [];

          for(var p in postpaid) combinedAccounts.add(p);
          for(var p in prepaid) combinedAccounts.add(p);

          // Map purchases
          for(var pur in purchases) {
             List<dynamic> mappedDues = [];
             double purchaseTotal = 0.0;
             final details = pur['detail'] ?? {};
             
             if (details is Map) {
                details.forEach((key, value) {
                   if (value is Map && value.containsKey('product')) {
                      double itemAmt = double.tryParse(value['amount']?.toString() ?? "0") ?? 0.0;
                      purchaseTotal += itemAmt;
                      mappedDues.add({
                         "monthYear": value['product']?.toString() ?? "Product",
                         "amount": itemAmt.toString(),
                         "acc_type": "PURCHASE",
                         "id": value['id'] ?? key,
                      });
                   }
                });
             }
             
             combinedAccounts.add({
                "account_id": pur['id'],
                "smartcard": pur['receipt']?.toString() ?? "Purchase",
                "acc_type": "PURCHASE",
                "amount": purchaseTotal.toString(),
                "dues": mappedDues,
             });
          }

          double total = 0.0;

          if (mounted) {
            setState(() {
              _duesAccounts = combinedAccounts;
              for (var acc in combinedAccounts) {
                String sc = acc['smartcard']?.toString() ?? "Unknown";
                total += double.tryParse(acc['amount']?.toString() ?? "0") ?? 0.0;

                _advanceMonths[sc] ??= 0;
                _concessionControllers[sc] ??= TextEditingController();
                _showAdjustments[sc] ??= false;

                List<Map<String, dynamic>> loadedBills = [];
                final dues = acc['dues'] ?? [];

                for (var due in dues) {
                  double amt = double.tryParse(due['amount']?.toString() ?? "0") ?? 0.0;
                  loadedBills.add({
                    "month": "${due['monthYear']}",
                    "amount": amt,
                    "selected": true,
                    "acc_type": due['acc_type'] ?? acc['acc_type'],
                    "id": due['id']
                  });
                }
                _accountBills[sc] = loadedBills;
              }
              _totalDues = total;
              _isDuesFetched = true;
              _isLoadingDues = false;

              if (_isDetailsExpanded) _backupCurrentPaymentState();
            });
          }
        }
      }
    } catch (e) {
      if (mounted) setState(() => _isLoadingDues = false);
    }
  }

  void _backupCurrentPaymentState() {
    _backupBills.clear(); _backupAdvanceMonths.clear(); _backupConcession.clear();
    _backupGlobalDiscount = _globalDiscountController.text;
    _backupGlobalBalance = _globalBalanceController.text;
    _backupGlobalRemarks = _globalRemarksController.text;

    for (var sc in _accountBills.keys) {
      _backupBills[sc] = _accountBills[sc]!.map((b) => Map<String, dynamic>.from(b)).toList();
      _backupAdvanceMonths[sc] = _advanceMonths[sc] ?? 0;
      _backupConcession[sc] = _concessionControllers[sc]?.text ?? "";
    }
  }

  void _openPaymentDetails() {
    if (!_isDuesFetched && !_isLoadingDues) _fetchPaymentDues();
    _backupCurrentPaymentState();
    setState(() { _isDetailsExpanded = true; _isRequestExpanded = false; });
  }

  void _cancelPaymentDetails() {
    setState(() {
      _globalDiscountController.text = _backupGlobalDiscount;
      _globalBalanceController.text = _backupGlobalBalance;
      _globalRemarksController.text = _backupGlobalRemarks;

      _showGlobalDiscountBox = false;
      _showGlobalRemarkBox = false;

      for (var sc in _backupBills.keys) {
        _accountBills[sc] = _backupBills[sc]!.map((b) => Map<String, dynamic>.from(b)).toList();
        _advanceMonths[sc] = _backupAdvanceMonths[sc] ?? 0;
        _concessionControllers[sc]?.text = _backupConcession[sc] ?? "";
        _showAdjustments[sc] = false;
      }
      _isDetailsExpanded = false;
    });
  }

  Future<void> _submitPayment() async {
    if (_calculatedGrandTotal <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Total amount is 0!", style: TextStyle(fontFamily: 'Sora')), backgroundColor: Colors.orange));
      return;
    }

    setState(() => _isPaying = true);

    try {
      Map<String, dynamic> postpaidPayload = {};
      List<Map<String, dynamic>> prepaidPayload = [];
      List<Map<String, dynamic>> purchasesPayload = [];

      double totalDiscount = double.tryParse(_globalDiscountController.text) ?? 0.0;
      double totalAdjBalance = double.tryParse(_globalBalanceController.text) ?? 0.0;

      for (var acc in _duesAccounts) {
        String sc = acc['smartcard']?.toString() ?? "Unknown";
        String acid = acc['account_id']?.toString() ?? acc['acid']?.toString() ?? acc['id']?.toString() ?? "";
        String accType = acc['acc_type']?.toString().toLowerCase() ?? "";

        int months = _advanceMonths[sc] ?? 0;
        double concession = double.tryParse(_concessionControllers[sc]?.text ?? "0") ?? 0.0;
        double advanceAmount = (months * 300.0) - concession;
        if (advanceAmount < 0) advanceAmount = 0.0;

        List<Map<String, dynamic>> bills = _accountBills[sc] ?? [];
        List<Map<String, String>> accountPostpaidDues = [];
        double accountPrepaidDues = 0.0;
        double accountPurchaseDues = 0.0;
        List<dynamic> selectedPurchaseItemIds = [];

        for (var bill in bills) {
          if (bill['selected'] == true) {
            if (accType.contains("prepaid")) {
              accountPrepaidDues += bill['amount'];
            } else if (accType.contains("purchase")) {
              accountPurchaseDues += bill['amount'];
              selectedPurchaseItemIds.add(bill['id']);
            } else {
              accountPostpaidDues.add({
                "month": bill['month'].toString(),
                "amount": bill['amount'].toString(),
                "concession": "0"
              });
            }
          }
        }

        if (accType.contains("prepaid")) {
          double totalPrepaid = accountPrepaidDues + advanceAmount;
          if (totalPrepaid > 0 && acid.isNotEmpty) {
            prepaidPayload.add({
              "id": int.tryParse(acid) ?? acid,
              "amount": totalPrepaid.toStringAsFixed(2)
            });
          }
        } else if (accType.contains("purchase")) {
          if (accountPurchaseDues > 0 && acid.isNotEmpty) {
            purchasesPayload.add({
              "id": int.tryParse(acid) ?? acid,
              "amount": accountPurchaseDues.toStringAsFixed(2),
              "items": selectedPurchaseItemIds
            });
          }
        } else {
          // --- PERFECT POSTPAID PAYLOAD STRUCTURE (Nested Dues & Advance) ---
          Map<String, dynamic> postpaidAccountData = {};

          if (accountPostpaidDues.isNotEmpty) {
            postpaidAccountData["dues"] = accountPostpaidDues;
          }
          if (months > 0) {
            postpaidAccountData["advance"] = {
              "months": months,
              "amount": advanceAmount.toStringAsFixed(2),
              "concession": concession.toStringAsFixed(2)
            };
          }

          if (postpaidAccountData.isNotEmpty && acid.isNotEmpty) {
            postpaidPayload[acid] = postpaidAccountData;
          }
        }
      }

      String finalRemarks = _globalRemarksController.text.trim();
      if (finalRemarks.isEmpty) finalRemarks = "combined payment";

      Map<String, dynamic> requestPayload = {
        "method": "Cash",
        "balance_paid": "0.00",
        "postpaid": postpaidPayload,
        "prepaid": prepaidPayload,
        "purchases": purchasesPayload,
        "discount": totalDiscount.toStringAsFixed(2),
        "balance": totalAdjBalance.toStringAsFixed(2),
        "remarks": finalRemarks
      };

      final url = Uri.parse("https://beta.lcolink.in/api/payment/$_customerId");
      final response = await http.post(
        url,
        headers: {
          "Content-Type": "application/json",
          "token": AppData().authToken
        },
        body: jsonEncode(requestPayload),
      );

      var data;
      try { data = jsonDecode(response.body); } catch (e) { data = null; }

      if (response.statusCode == 200 && data != null && (data['error'] == false || data['error'] == "false")) {
        setState(() => _isPaying = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(data['message'] ?? "Payment Successful!", style: const TextStyle(fontFamily: 'Sora')), backgroundColor: Colors.green));

        setState(() {
          _isDetailsExpanded = false;
          _showGlobalDiscountBox = false;
          _showGlobalRemarkBox = false;
          _globalDiscountController.clear();
          _globalBalanceController.clear();
          _globalRemarksController.clear();
          for (var sc in _accountBills.keys) {
            _showAdjustments[sc] = false;
            _concessionControllers[sc]?.clear();
            _advanceMonths[sc] = 0;
          }
        });

        _fetchPaymentDues();
      } else {
        setState(() => _isPaying = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(data != null ? data['message'] : "Server Error", style: const TextStyle(fontFamily: 'Sora')), backgroundColor: Colors.red));
      }
    } catch (e) {
      setState(() => _isPaying = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Connection Error: $e", style: const TextStyle(fontFamily: 'Sora')), backgroundColor: Colors.red));
    }
  }

  Future<void> _reversePayment(int paymentId, BuildContext modalContext) async {
    try {
      final url = Uri.parse("https://beta.lcolink.in/api/payment/reverse/$paymentId");
      final response = await http.post(
        url,
        headers: {
          "Content-Type": "application/json",
          "token": AppData().authToken
        },
        body: jsonEncode({"remarks": "Checking Cancel"}),
      );

      var data;
      try { data = jsonDecode(response.body); } catch (e) { data = null; }

      if (response.statusCode == 200 && data != null && (data['error'] == false || data['error'] == "false")) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(data['message'] ?? "Payment Reversed Successfully", style: const TextStyle(fontFamily: 'Sora')), backgroundColor: Colors.green));
        Navigator.pop(modalContext);
        
        setState(() {
          _isLoadingLogs = true;
          _customerLogs.clear();
          _existingLogIds.clear();
          _afterId = null;
          _beforeId = null;
        });
        _fetchLogs(isInitial: true);
        _fetchPaymentDues();
      } else {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(data != null ? data['message'] : "Failed to reverse payment", style: const TextStyle(fontFamily: 'Sora')), backgroundColor: Colors.red));
      }
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Connection Error: $e", style: const TextStyle(fontFamily: 'Sora')), backgroundColor: Colors.red));
    }
  }

  // ==========================================
  // --- GENERAL HELPER METHODS ---
  // ==========================================
  void _triggerNoMoreOlderData() {
    if (mounted) {
      setState(() { _isLoadingOlder = false; _showNoMoreOlder = true; });
      _olderMessageTimer?.cancel();
      _olderMessageTimer = Timer(const Duration(seconds: 2), () { if (mounted) setState(() => _showNoMoreOlder = false); });
    }
  }

  void _triggerNoMoreNewerData() {
    if (mounted) {
      setState(() { _isLoadingNewer = false; _showNoMoreNewer = true; });
      _newerMessageTimer?.cancel();
      _newerMessageTimer = Timer(const Duration(seconds: 2), () { if (mounted) setState(() => _showNoMoreNewer = false); });
    }
  }

  void _triggerNewDataLoaded() {
    if (mounted) {
      setState(() => _showNewDataLoaded = true);
      _newDataMessageTimer?.cancel();
      _newDataMessageTimer = Timer(const Duration(seconds: 2), () { if (mounted) setState(() => _showNewDataLoaded = false); });
    }
  }

  void _calculateTotalDues() {
    double total = 0.0;
    List<dynamic> accounts = widget.customerData['accounts'] ?? [];
    for (var acc in accounts) total += double.tryParse(acc['amount']?.toString() ?? "0") ?? 0.0;
    setState(() { _totalDues = total; });
  }

  String _formatDateTime(String? dateStr) {
    if (dateStr == null || dateStr.isEmpty) return "N/A";
    try {
      DateTime parsedDate = DateTime.parse(dateStr).toLocal();
      return DateFormat('dd MMM yyyy • hh:mm a').format(parsedDate);
    } catch (e) { return dateStr; }
  }

  void _updateFilterDropdowns() {
    Set<String> filters = {};
    for (var log in _customerLogs) {
      if (log['type'] != null && log['type'].toString().trim().isNotEmpty) filters.add(log['type'].toString().trim().toUpperCase());
      if (log['action'] != null && log['action'].toString().trim().isNotEmpty) filters.add(log['action'].toString().trim().toUpperCase());
    }
    _availableFilters = filters.toList()..sort();
  }

  String _extractAllValues(dynamic data) {
    if (data == null) return "";
    if (data is String) return "$data ";
    if (data is num || data is bool) return "${data.toString()} ";
    if (data is Iterable) return data.map((e) => _extractAllValues(e)).join("");
    if (data is Map) return data.values.map((v) => _extractAllValues(v)).join("");
    return "";
  }

  bool _passesFilter(Map<String, dynamic> log) {
    if (_searchQuery.isNotEmpty) {
      String searchableString = _extractAllValues(log).toLowerCase();
      List<String> searchTerms = _searchQuery.trim().split(RegExp(r'\s+'));
      for (String term in searchTerms) { if (!searchableString.contains(term)) return false; }
    }
    if (_selectedFilters.isNotEmpty) {
      String t = log['type']?.toString().toUpperCase() ?? "UNKNOWN";
      String a = log['action']?.toString().toUpperCase() ?? "UNKNOWN";
      if (!_selectedFilters.contains(t) && !_selectedFilters.contains(a)) return false;
    }
    if (_filterDateRange != null) {
      String? cDateStr = log['created_at'];
      if (cDateStr == null) return false;
      try {
        DateTime cDate = DateTime.parse(cDateStr).toLocal();
        DateTime start = DateTime(_filterDateRange!.start.year, _filterDateRange!.start.month, _filterDateRange!.start.day);
        DateTime end = DateTime(_filterDateRange!.end.year, _filterDateRange!.end.month, _filterDateRange!.end.day, 23, 59, 59);
        if (cDate.isBefore(start) || cDate.isAfter(end)) return false;
      } catch (e) { return false; }
    }
    return true;
  }

  List<Map<String, dynamic>> get _filteredLogs => _customerLogs.where((log) => _passesFilter(log)).toList();

  void _onScroll() {
    if (!_logScrollController.hasClients || _isFetchingNetwork) return;
    double maxScroll = _logScrollController.position.maxScrollExtent;
    double currentScroll = _logScrollController.position.pixels;
    if (currentScroll >= maxScroll - 50) { if (!_isLoadingOlder) _fetchLogs(loadOlder: true); }
    if (currentScroll <= 50) { if (!_isLoadingNewer) _fetchLogs(loadNewer: true); }
  }

  Future<void> _initDataStrategy() async {
    if (kIsWeb) { await _fetchLogs(isInitial: true); return; }
    try {
      if (Isar.getInstance() != null) _isar = Isar.getInstance()!;
      else {
        final dir = await getApplicationDocumentsDirectory();
        _isar = await Isar.open([CustomerLogModelSchema], directory: dir.path);
      }
    } catch (e) { print("⚠️ ISAR WARNING: $e"); }
    bool hasLocalData = await _loadLogsFromIsar();
    if (hasLocalData && _afterId != null) await _fetchLogs(loadNewer: true, isSilent: false);
    else await _fetchLogs(isInitial: true);
  }

  Future<bool> _loadLogsFromIsar() async {
    if (_isar == null) return false;
    try {
      final offlineLogs = await _isar!.customerLogModels.filter().userIdEqualTo(_customerId).sortByCreatedAtDesc().findAll();
      if (offlineLogs.isNotEmpty) {
        if (mounted) {
          setState(() {
            _customerLogs = offlineLogs.map((e) => Map<String, dynamic>.from(jsonDecode(e.rawJson!))).toList();
            _isLoadingLogs = false; _hasLogError = false; _existingLogIds.clear();
            for (var log in _customerLogs) _existingLogIds.add(int.tryParse(log['id']?.toString() ?? "0") ?? 0);
            _afterId = int.tryParse(_customerLogs.first['id']?.toString() ?? "0");
            _beforeId = int.tryParse(_customerLogs.last['id']?.toString() ?? "0");
            _serverReturnedNullAfter = true; _serverReturnedNullBefore = true;
            _updateFilterDropdowns();
          });
        }
        return true;
      }
    } catch (e) { print("Error loading Isar data: $e"); }
    return false;
  }

  Future<bool> _fetchLogs({bool isInitial = false, bool loadOlder = false, bool loadNewer = false, bool isSilent = false, int? forceBeforeId, int? forceAfterId}) async {
    if (loadOlder && !isSilent) setState(() => _isLoadingOlder = true);
    if (loadNewer && !isSilent) setState(() => _isLoadingNewer = true);
    _isFetchingNetwork = true;
    String urlStr = "https://beta.lcolink.in/api/customer/log/$_customerId";

    int? activeBeforeId = forceBeforeId ?? _beforeId;
    if (loadOlder && activeBeforeId == null && _customerLogs.isNotEmpty) activeBeforeId = int.tryParse(_customerLogs.last['id']?.toString() ?? "0");
    int? activeAfterId = forceAfterId ?? _afterId;
    if (loadNewer && activeAfterId == null && _customerLogs.isNotEmpty) activeAfterId = int.tryParse(_customerLogs.first['id']?.toString() ?? "0");

    if (loadOlder && activeBeforeId != null) urlStr += "?before_id=$activeBeforeId";
    else if (loadNewer && activeAfterId != null) urlStr += "?after_id=$activeAfterId";
    else if (!isInitial) {
      _isFetchingNetwork = false;
      if (loadOlder) _triggerNoMoreOlderData();
      if (loadNewer) _triggerNoMoreNewerData();
      return false;
    }

    try {
      final response = await http.get(Uri.parse(urlStr), headers: { "Content-Type": "application/json", "token": AppData().authToken });
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data['error'] != true && data['error'] != "true") {
          List<dynamic> rawApiLogs = data['data'] ?? [];
          List<Map<String, dynamic>> uniqueLogs = [];
          for (var item in rawApiLogs) {
            Map<String, dynamic> log = Map<String, dynamic>.from(item);
            int logId = int.tryParse(log['id']?.toString() ?? "0") ?? 0;
            if (!_existingLogIds.contains(logId)) {
              if (loadOlder) log['fetch_status'] = "Before (ID: $activeBeforeId)";
              else if (loadNewer) log['fetch_status'] = "After (ID: $activeAfterId)";
              else log['fetch_status'] = "Initial Load";
              uniqueLogs.add(log);
              _existingLogIds.add(logId);
            }
          }

          if (mounted) {
            setState(() {
              if (uniqueLogs.isNotEmpty) {
                uniqueLogs.sort((a, b) {
                  int idA = int.tryParse(a['id']?.toString() ?? "0") ?? 0;
                  int idB = int.tryParse(b['id']?.toString() ?? "0") ?? 0;
                  return idB.compareTo(idA);
                });

                if (loadOlder) {
                  _customerLogs.addAll(uniqueLogs);
                } else if (loadNewer) {
                  _customerLogs.insertAll(0, uniqueLogs);
                  _highlightedNewLogIds.clear();
                  for (var log in uniqueLogs) {
                    int logId = int.tryParse(log['id']?.toString() ?? "0") ?? 0;
                    if (logId > 0) _highlightedNewLogIds.add(logId);
                  }
                  if (!isSilent) {
                    _triggerNewDataLoaded();
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (_logScrollController.hasClients) _logScrollController.animateTo(0.0, duration: const Duration(milliseconds: 300), curve: Curves.easeOutCubic);
                    });
                  }
                } else {
                  _customerLogs = uniqueLogs;
                }
                _updateFilterDropdowns();
              }

              if (loadOlder) {
                _beforeId = data['before_id'];
                if (uniqueLogs.isEmpty && !isSilent) _triggerNoMoreOlderData();
                else _isLoadingOlder = false;
              } else if (loadNewer) {
                _afterId = data['after_id'];
                if (uniqueLogs.isEmpty && !isSilent) _triggerNoMoreNewerData();
                else _isLoadingNewer = false;
              } else {
                if (data['before_id'] != null) _beforeId = data['before_id'];
                else if (uniqueLogs.isNotEmpty) _beforeId = int.tryParse(uniqueLogs.last['id']?.toString() ?? "0");
                if (data['after_id'] != null) _afterId = data['after_id'];
                else if (uniqueLogs.isNotEmpty) _afterId = int.tryParse(uniqueLogs.first['id']?.toString() ?? "0");
                _isLoadingLogs = false; _hasLogError = false;
              }
            });
          }
          if (!kIsWeb && _isar != null && uniqueLogs.isNotEmpty) _saveToIsarBackground(uniqueLogs);
          _isFetchingNetwork = false;
          return true;
        }
      }
    } catch (e) { print("API Fetch Error: $e"); }

    if (mounted) {
      setState(() {
        _isLoadingOlder = false; _isLoadingNewer = false;
        if (isInitial && _customerLogs.isEmpty) { _isLoadingLogs = false; _hasLogError = true; }
      });
    }
    _isFetchingNetwork = false;
    return false;
  }

  Future<void> _saveToIsarBackground(List<Map<String, dynamic>> apiLogs) async {
    if (_isar == null) return;
    try {
      await _isar!.writeTxn(() async {
        for (var item in apiLogs) {
          final logModel = CustomerLogModel()
            ..logId = int.tryParse(item['id']?.toString() ?? "0")
            ..userId = int.tryParse(item['user']?.toString() ?? "0")
            ..type = item['type']?.toString()
            ..action = item['action']?.toString()
            ..rawJson = jsonEncode(item)
            ..createdAt = DateTime.tryParse(item['created_at'] ?? "");
          await _isar!.customerLogModels.put(logModel);
        }
      });
    } catch (e) { print("Error saving to Isar: $e"); }
  }

  // ==========================================
  // --- UI BUILDING METHODS ---
  // ==========================================
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      key: _scaffoldKey,
      backgroundColor: const Color(0xFFFFF0A1),
      resizeToAvoidBottomInset: false,
      body: Column(
        children: [
          Container(color: const Color(0xFFFFD600), child: SafeArea(bottom: false, child: _buildAnimatedHeader())),
          Expanded(
            child: Stack(
              children: [
                GestureDetector(
                  onTap: () {
                    if (_isDetailsExpanded || _isRequestExpanded) {
                      if (_isDetailsExpanded) _cancelPaymentDetails();
                      setState(() { _isRequestExpanded = false; });
                      FocusScope.of(context).unfocus();
                    }
                  },
                  behavior: HitTestBehavior.opaque,
                  child: SizedBox(
                    width: double.infinity, height: double.infinity,
                    child: Column(children: [_buildFilterHeader(), Expanded(child: _buildLogsList())]),
                  ),
                ),
                Positioned.fill(
                  child: IgnorePointer(
                    ignoring: !_isInfoExpanded,
                    child: AnimatedSlide(
                      duration: const Duration(milliseconds: 400), curve: Curves.easeOutCubic,
                      offset: _isInfoExpanded ? Offset.zero : const Offset(0, -0.1),
                      child: AnimatedOpacity(
                        duration: const Duration(milliseconds: 300), opacity: _isInfoExpanded ? 1.0 : 0.0,
                        child: Container(color: const Color(0xFFFFF0A1), width: double.infinity, height: double.infinity, child: _buildTransactionDetailsView()),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  bottom: 0, left: 0, right: 0,
                  child: _isInfoExpanded ? const SizedBox(width: double.infinity, height: 0) : _buildPremiumPaymentPanel(),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPremiumPaymentPanel() {
    double screenHeight = MediaQuery.of(context).size.height;
    double keyboardHeight = MediaQuery.of(context).viewInsets.bottom;
    double topHeaderHeight = MediaQuery.of(context).padding.top + 60.0;
    double maxAvailableHeight = screenHeight - keyboardHeight - topHeaderHeight;
    double targetExpandedHeight = screenHeight * 0.85;
    double finalExpandedHeight = keyboardHeight > 0 ? maxAvailableHeight : (targetExpandedHeight > maxAvailableHeight ? maxAvailableHeight : targetExpandedHeight);

    bool isExpanded = _isDetailsExpanded || _isRequestExpanded;

    return Container(
      width: double.infinity,
      padding: EdgeInsets.only(bottom: keyboardHeight),
      decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
          boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.12), blurRadius: 20, offset: const Offset(0, -3))]
      ),
      child: SafeArea(
        top: false,
        child: AnimatedSize(
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOutCubic,
          alignment: Alignment.bottomCenter,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: isExpanded ? finalExpandedHeight : double.infinity,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_isDetailsExpanded && _activeRequestForm == null)
                  const Padding(
                    padding: EdgeInsets.fromLTRB(16, 16, 16, 8),
                    child: Center(child: Text("PAYMENT DETAIL", style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.grey, fontFamily: 'Sora', letterSpacing: 1.2))),
                  ),

                if (_isRequestExpanded && _activeRequestForm == null)
                  const Padding(
                    padding: EdgeInsets.fromLTRB(16, 16, 16, 8),
                    child: Center(child: Text("REQUEST DETAIL", style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.grey, fontFamily: 'Sora', letterSpacing: 1.2))),
                  ),

                Flexible(
                  fit: FlexFit.loose,
                  child: SingleChildScrollView(
                    physics: const BouncingScrollPhysics(),
                    child: _activeRequestForm != null
                        ? _buildRequestForm()
                        : Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (_isDetailsExpanded) ...[
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            child: _isLoadingDues
                                ? const Padding(padding: EdgeInsets.all(20.0), child: Center(child: CircularProgressIndicator(color: Color(0xFFFFD600))))
                                : _duesAccounts.isEmpty
                                ? const Padding(padding: EdgeInsets.all(20.0), child: Text("No pending dues found.", style: TextStyle(color: Colors.grey, fontFamily: 'Sora', fontWeight: FontWeight.bold)))
                                : Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                ..._duesAccounts.map((acc) {
                                  String sc = acc['smartcard']?.toString() ?? "Unknown";
                                  String type = acc['acc_type']?.toString() ?? "Unknown";
                                  return _buildAccountPaymentSection(sc, type);
                                }).toList(),
                              ],
                            ),
                          ),

                          // --- NEW: TOGGLE BUTTONS FOR BOXES ---
                          if (!_isLoadingDues && _duesAccounts.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                              child: Wrap(
                                spacing: 10,
                                children: [
                                  if (!_showGlobalDiscountBox)
                                    ActionChip(
                                      onPressed: () {
                                        setState(() => _showGlobalDiscountBox = true);
                                        _scrollToKey(_discountBoxKey);
                                      },
                                      avatar: const Icon(Icons.discount_outlined, size: 14, color: Colors.blue),
                                      label: const Text("Discount / Balance", style: TextStyle(fontSize: 11, fontFamily: 'Sora', color: Colors.blue, fontWeight: FontWeight.bold)),
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                      side: BorderSide(color: Colors.blue.shade200),
                                      backgroundColor: Colors.blue.shade50,
                                      padding: const EdgeInsets.all(4),
                                    ),
                                  if (!_showGlobalRemarkBox)
                                    ActionChip(
                                      onPressed: () {
                                        setState(() => _showGlobalRemarkBox = true);
                                        _scrollToKey(_remarksBoxKey);
                                      },
                                      avatar: const Icon(Icons.notes, size: 14, color: Colors.orange),
                                      label: const Text("Remarks", style: TextStyle(fontSize: 11, fontFamily: 'Sora', color: Colors.orange, fontWeight: FontWeight.bold)),
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                      side: BorderSide(color: Colors.orange.shade200),
                                      backgroundColor: Colors.orange.shade50,
                                      padding: const EdgeInsets.all(4),
                                    ),
                                ],
                              ),
                            ),

                          // --- 1. SEPARATE DISCOUNT & BALANCE BOX (Hidden by Default) ---
                          AnimatedSize(
                            duration: const Duration(milliseconds: 300),
                            curve: Curves.easeOutCubic,
                            child: (!_isLoadingDues && _duesAccounts.isNotEmpty && _showGlobalDiscountBox)
                                ? Container(
                                key: _discountBoxKey,
                                margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                                padding: const EdgeInsets.all(16),
                                decoration: BoxDecoration(
                                  color: Colors.blue.shade50.withOpacity(0.4),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: Colors.blue.shade100, width: 1.5),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                      children: [
                                        const Text("Discounts & Balances", style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.black87, fontFamily: 'Sora')),
                                        GestureDetector(
                                          onTap: () {
                                            setState(() {
                                              _showGlobalDiscountBox = false;
                                              _globalDiscountController.clear();
                                              _globalBalanceController.clear();
                                            });
                                          },
                                          child: const Icon(Icons.close, size: 18, color: Colors.black54),
                                        )
                                      ],
                                    ),
                                    const SizedBox(height: 12),
                                    Row(
                                      children: [
                                        Expanded(
                                          child: TextField(
                                            controller: _globalDiscountController,
                                            keyboardType: TextInputType.number,
                                            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, fontFamily: 'Sora'),
                                            decoration: InputDecoration(
                                                labelText: "Discount",
                                                labelStyle: const TextStyle(fontSize: 11, color: Colors.grey),
                                                prefixText: "₹ ",
                                                isDense: true,
                                                contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
                                                filled: true,
                                                fillColor: Colors.white,
                                                border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide(color: Colors.grey.shade300))
                                            ),
                                            onChanged: (_) => setState((){}),
                                          ),
                                        ),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: TextField(
                                            controller: _globalBalanceController,
                                            keyboardType: TextInputType.number,
                                            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, fontFamily: 'Sora'),
                                            decoration: InputDecoration(
                                                labelText: "Balance",
                                                labelStyle: const TextStyle(fontSize: 11, color: Colors.grey),
                                                prefixText: "₹ ",
                                                isDense: true,
                                                contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
                                                filled: true,
                                                fillColor: Colors.white,
                                                border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide(color: Colors.grey.shade300))
                                            ),
                                            onChanged: (_) => setState((){}),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                )
                            )
                                : const SizedBox.shrink(),
                          ),

                          // --- 2. SEPARATE REMARKS BOX (Hidden by Default) ---
                          AnimatedSize(
                            duration: const Duration(milliseconds: 300),
                            curve: Curves.easeOutCubic,
                            child: (!_isLoadingDues && _duesAccounts.isNotEmpty && _showGlobalRemarkBox)
                                ? Container(
                                key: _remarksBoxKey,
                                margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                                padding: const EdgeInsets.all(16),
                                decoration: BoxDecoration(
                                  color: Colors.orange.shade50.withOpacity(0.4),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: Colors.orange.shade100, width: 1.5),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                      children: [
                                        const Text("Payment Remarks", style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.black87, fontFamily: 'Sora')),
                                        GestureDetector(
                                          onTap: () {
                                            setState(() {
                                              _showGlobalRemarkBox = false;
                                              _globalRemarksController.clear();
                                            });
                                          },
                                          child: const Icon(Icons.close, size: 18, color: Colors.black54),
                                        )
                                      ],
                                    ),
                                    const SizedBox(height: 10),
                                    TextField(
                                      controller: _globalRemarksController,
                                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, fontFamily: 'Sora'),
                                      decoration: InputDecoration(
                                          hintText: "Enter payment remarks...",
                                          hintStyle: TextStyle(color: Colors.grey.shade400, fontSize: 12),
                                          isDense: true,
                                          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                                          filled: true,
                                          fillColor: Colors.white,
                                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide(color: Colors.grey.shade300))
                                      ),
                                    )
                                  ],
                                )
                            )
                                : const SizedBox.shrink(),
                          ),

                          const SizedBox(height: 8),
                        ],

                        if (_isRequestExpanded) ...[
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            child: Column(
                              children: [
                                _buildRequestRow('Customer Info', Icons.person, Colors.blue),
                                _buildRequestRow('Account Info', Icons.manage_accounts_rounded, Colors.blue),
                                _buildRequestRow('Change Package', Icons.published_with_changes_rounded, Colors.green),
                              ],
                            ),
                          ),
                          const SizedBox(height: 6), const Divider(height: 1, color: Colors.black12),
                        ],
                      ],
                    ),
                  ),
                ),

                if (_isDetailsExpanded && _activeRequestForm == null)
                  Container(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                    decoration: BoxDecoration(color: Colors.white, border: Border(top: BorderSide(color: Colors.grey.shade200, width: 1.5))),
                    child: Row(
                      children: [
                        Expanded(child: TextButton(onPressed: _cancelPaymentDetails, style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 14)), child: const Text("CANCEL", style: TextStyle(color: Colors.black54, fontWeight: FontWeight.bold, fontFamily: 'Sora', letterSpacing: 0.5)))),
                        const SizedBox(width: 12),
                        Expanded(
                          child: ElevatedButton(
                            onPressed: _isPaying ? null : _submitPayment,
                            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFFFD600), padding: const EdgeInsets.symmetric(vertical: 14), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)), elevation: 0),
                            child: _isPaying
                                ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(color: Colors.black87, strokeWidth: 2))
                                : const Row(mainAxisAlignment: MainAxisAlignment.center, children: [Icon(Icons.payments_rounded, color: Colors.black87, size: 20), SizedBox(width: 8), Text("PAY NOW", style: TextStyle(color: Colors.black87, fontWeight: FontWeight.w900, fontSize: 14, fontFamily: 'Sora', letterSpacing: 0.5))]),
                          ),
                        ),
                      ],
                    ),
                  ),

                if (!_isDetailsExpanded && _activeRequestForm == null)
                  Container(
                    padding: const EdgeInsets.all(16),
                    child: _isRequestExpanded
                        ? Row(
                      children: [
                        Expanded(flex: 2, child: TextButton(onPressed: () => setState(() => _isRequestExpanded = false), style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 14)), child: const Text("CANCEL", style: TextStyle(color: Colors.black54, fontWeight: FontWeight.bold, fontFamily: 'Sora', letterSpacing: 0.5)))),
                        const SizedBox(width: 12),
                        Expanded(flex: 3, child: Container(constraints: const BoxConstraints(minHeight: 64), alignment: Alignment.centerRight, padding: const EdgeInsets.only(right: 8.0), child: const Text("Select Request Type", style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900, color: Colors.black87, fontFamily: 'Sora')))),
                      ],
                    )
                        : Row(
                      children: [
                        GestureDetector(onTap: () => setState(() { _isRequestExpanded = true; _isDetailsExpanded = false; }), child: Container(padding: const EdgeInsets.fromLTRB(0, 12, 12, 12), child: const Icon(Icons.more_vert, color: Colors.black87, size: 28))),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Container(
                            constraints: const BoxConstraints(minHeight: 64), alignment: Alignment.centerRight,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
                                  decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: Colors.grey.shade300), boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.04), blurRadius: 8, offset: const Offset(0, 4))]),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      GestureDetector(
                                        onTap: () { if (!_isDetailsExpanded) _openPaymentDetails(); },
                                        behavior: HitTestBehavior.opaque,
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Text("₹ ${_calculatedGrandTotal.toStringAsFixed(1)}", style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: Colors.black, fontFamily: 'Sora', height: 1.2)),
                                            const SizedBox(height: 2),
                                            Row(mainAxisSize: MainAxisSize.min, children: [const Icon(Icons.info_outline_rounded, color: Colors.grey, size: 16), const SizedBox(width: 4), Text("$_selectedGrandDuesCount Dues", style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.black54, fontFamily: 'Sora'))]),
                                          ],
                                        ),
                                      ),
                                      if (_calculatedGrandTotal > 0) ...[
                                        const SizedBox(width: 16),
                                        GestureDetector(
                                          onTap: _isPaying ? null : () { _submitPayment(); },
                                          child: AnimatedContainer(
                                              duration: const Duration(milliseconds: 300), padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                                              decoration: BoxDecoration(color: const Color(0xFFFFD600), borderRadius: BorderRadius.circular(8), boxShadow: [BoxShadow(color: const Color(0xFFFFD600).withOpacity(0.5), blurRadius: 6, offset: const Offset(0, 3))]),
                                              child: _isPaying ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(color: Colors.black87, strokeWidth: 2)) : const Column(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.payments_rounded, color: Colors.black87, size: 18), SizedBox(height: 2), Text("PAY", style: TextStyle(fontSize: 10, fontWeight: FontWeight.w900, color: Colors.black87, fontFamily: 'Sora', letterSpacing: 0.5))])
                                          ),
                                        ),
                                      ]
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildAccountPaymentSection(String smartcard, String type) {
    List<Map<String, dynamic>> bills = _accountBills[smartcard] ?? [];
    double accountTotal = _getAccountTotal(smartcard);
    
    // Completely hide the generic account box if no dues and no balance
    if (bills.isEmpty && accountTotal <= 0) {
      return const SizedBox.shrink();
    }

    _accountKeys[smartcard] ??= GlobalKey();

    bool isActive = _activeSmartcard == smartcard;
    bool isPostpaid = type.toLowerCase().contains('postpaid');
    bool isPrepaid = type.toLowerCase().contains('prepaid');

    bool isCollapsed = bills.isEmpty && !(isPostpaid && (_showAdjustments[smartcard] ?? false));

    return GestureDetector(
      key: _accountKeys[smartcard],
      onTap: () {
        setState(() {
          _activeSmartcard = smartcard;
        });
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 300),
        margin: const EdgeInsets.only(bottom: 16),
        decoration: BoxDecoration(
          color: isCollapsed ? (isActive ? const Color(0xFFFFF8E1) : Colors.grey.shade50) : Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
              color: isActive ? const Color(0xFFFFD600) : Colors.grey.shade300,
              width: isActive ? 2.0 : 1.5
          ),
          boxShadow: isActive
              ? [BoxShadow(color: const Color(0xFFFFD600).withOpacity(0.3), blurRadius: 8, offset: const Offset(0, 4))]
              : [BoxShadow(color: Colors.black.withOpacity(0.02), blurRadius: 4, offset: const Offset(0, 2))],
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              decoration: BoxDecoration(
                  color: isActive ? const Color(0xFFFFF8E1) : Colors.grey.shade50,
                  borderRadius: isCollapsed 
                      ? BorderRadius.circular(14) 
                      : const BorderRadius.vertical(top: Radius.circular(14))
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    flex: 4,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                          decoration: BoxDecoration(color: Colors.orange.shade100, borderRadius: BorderRadius.circular(4)),
                          child: Text(type, style: TextStyle(fontSize: 8, fontWeight: FontWeight.bold, color: Colors.orange.shade900, fontFamily: 'Sora')),
                        ),
                        const SizedBox(height: 6),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.credit_card, size: 14, color: isActive ? Colors.orange : Colors.blueGrey),
                            const SizedBox(width: 6),
                            Expanded(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: Text(smartcard, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, fontFamily: 'Sora', color: isActive ? Colors.black87 : Colors.black54)),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),

                  Expanded(
                    flex: 3,
                    child: Center(
                      // --- GEAR ICON ONLY SHOWS FOR POSTPAID ---
                      child: (isPostpaid && !(_showAdjustments[smartcard] ?? false))
                          ? GestureDetector(
                        onTap: () {
                          setState(() {
                            _activeSmartcard = smartcard;
                            _showAdjustments[smartcard] = true;
                          });
                          _scrollToKey(_accountKeys[smartcard]!);
                        },
                        child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                            decoration: BoxDecoration(
                                color: Colors.orange.shade50,
                                shape: BoxShape.circle,
                                border: Border.all(color: Colors.orange.shade200)
                            ),
                            child: const Icon(Icons.tune, size: 16, color: Colors.orange)
                        ),
                      )
                          : const SizedBox.shrink(),
                    ),
                  ),

                  Expanded(
                    flex: 3,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (bills.isEmpty && accountTotal <= 0)
                          const Text("No pending dues", style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.black54, fontFamily: 'Sora'))
                        else
                          Text("₹ ${accountTotal.toStringAsFixed(1)}", style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w900, color: Colors.black, fontFamily: 'Sora')),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            AnimatedSize(
              duration: const Duration(milliseconds: 250),
              curve: Curves.easeOut,
              child: (bills.isEmpty && !(isPostpaid && (_showAdjustments[smartcard] ?? false)))
                  ? const SizedBox.shrink()
                  : Column(
                      children: [
                        const Divider(height: 1, color: Colors.black12),
                        Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            children: [
                              if (bills.isNotEmpty)
                                ...List.generate(bills.length, (index) => _buildInteractiveBillRow(smartcard, index, bills[index])),
                              if (isPostpaid && (_showAdjustments[smartcard] ?? false))
                                _buildAdvancePaymentBox(smartcard),
                            ],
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

  // --- ADVANCE PAYMENT BOX ---
  Widget _buildAdvancePaymentBox(String smartcard) {
    int months = _advanceMonths[smartcard] ?? 0;
    double concession = double.tryParse(_concessionControllers[smartcard]?.text ?? "0") ?? 0.0;
    double advanceAmount = (months * 300.0) - concession;
    if (advanceAmount < 0) advanceAmount = 0;

    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF8E1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFFFD600), width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text("Advance Payment", style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.grey, fontFamily: 'Sora')),
              GestureDetector(
                onTap: () => setState(() => _showAdjustments[smartcard] = false),
                child: const Icon(Icons.close, size: 18, color: Colors.black54),
              )
            ],
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(8), border: Border.all(color: Colors.grey.shade300)),
                child: Row(
                  children: [
                    GestureDetector(onTap: () { if(months>0) setState(()=> _advanceMonths[smartcard] = months - 1); }, child: const Icon(Icons.remove_circle, color: Colors.red, size: 24)),
                    const SizedBox(width: 8), Text("$months", style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)), const SizedBox(width: 8),
                    GestureDetector(onTap: () => setState(()=> _advanceMonths[smartcard] = months + 1), child: const Icon(Icons.add_circle, color: Colors.green, size: 24)),
                  ],
                ),
              ),
              const SizedBox(width: 6), const Text("x300", style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.black54)),
              const SizedBox(width: 12),
              SizedBox(
                width: 95,
                child: TextField(
                  controller: _concessionControllers[smartcard],
                  keyboardType: TextInputType.number,
                  inputFormatters: [LengthLimitingTextInputFormatter(5)],
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                  decoration: InputDecoration(
                      labelText: "Concession",
                      labelStyle: const TextStyle(fontSize: 10, color: Colors.grey),
                      prefixText: "-₹ ",
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                      filled: true,
                      fillColor: Colors.white,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide(color: Colors.grey.shade300))
                  ),
                  onChanged: (_) => setState((){}),
                ),
              ),
              const Spacer(),
              Text("₹ ${advanceAmount.toStringAsFixed(1)}", style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w900, color: Colors.black, fontFamily: 'Sora')),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildInteractiveBillRow(String smartcard, int index, Map<String, dynamic> bill) {
    bool isSelected = bill['selected'];
    return GestureDetector(
      onTap: () => _toggleBillSelection(smartcard, index),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 250), margin: const EdgeInsets.only(bottom: 6), padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(color: isSelected ? const Color(0xFFFFF8E1) : Colors.white, borderRadius: BorderRadius.circular(10), border: Border.all(color: isSelected ? const Color(0xFFFFD600) : Colors.grey.shade300, width: isSelected ? 1.5 : 1)),
        child: Row(
          children: [
            AnimatedSwitcher(duration: const Duration(milliseconds: 200), child: Icon(Icons.payments_rounded, key: ValueKey(isSelected), color: isSelected ? Colors.orange : Colors.grey.shade300, size: 18)),
            const SizedBox(width: 12),
            Text(bill['month'], style: TextStyle(fontSize: 12, fontWeight: isSelected ? FontWeight.bold : FontWeight.w500, color: isSelected ? Colors.black87 : Colors.grey.shade500, fontFamily: 'Sora', decoration: isSelected ? TextDecoration.none : TextDecoration.lineThrough, decorationColor: Colors.grey.shade500)),
            const Spacer(),
            Text("₹ ${bill['amount'].toStringAsFixed(1)}", style: TextStyle(fontSize: 13, fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500, color: isSelected ? Colors.black87 : Colors.grey.shade500, fontFamily: 'Sora', decoration: isSelected ? TextDecoration.none : TextDecoration.lineThrough, decorationColor: Colors.grey.shade500)),
          ],
        ),
      ),
    );
  }

  // ==========================================
  // --- EXISTING UI METHODS (Headers, Dialogs, etc) ---
  // ==========================================

  void _showFilterDropdownOverlay() {
    final RenderBox? box = _filterButtonKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null) return;
    final Offset position = box.localToGlobal(Offset.zero);
    showDialog(context: context, barrierColor: Colors.transparent, builder: (context) {
      return Stack(children: [Positioned(top: position.dy + box.size.height + 8, right: 50, width: 180, child: Material(color: Colors.white, elevation: 10, shadowColor: Colors.black.withOpacity(0.3), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)), child: StatefulBuilder(builder: (context, setDropdownState) {
        bool isAllSelected = _selectedFilters.length == _availableFilters.length && _availableFilters.isNotEmpty;
        return Column(mainAxisSize: MainAxisSize.min, children: [
          InkWell(onTap: () { setDropdownState(() { if (isAllSelected) _selectedFilters.clear(); else _selectedFilters = List.from(_availableFilters); }); setState(() {}); }, child: Container(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12), decoration: BoxDecoration(color: isAllSelected ? const Color(0xFFFFD600).withOpacity(0.4) : Colors.grey.shade50, border: Border(bottom: BorderSide(color: Colors.grey.shade300)), borderRadius: const BorderRadius.only(topLeft: Radius.circular(12), topRight: Radius.circular(12))), child: Row(children: [Text("All Filters", style: TextStyle(fontFamily: 'Sora', fontSize: 14, fontWeight: isAllSelected ? FontWeight.bold : FontWeight.normal, color: isAllSelected ? Colors.black : Colors.black87)), const Spacer(), if (isAllSelected) const Icon(Icons.check, color: Colors.black, size: 18)]))),
          Container(constraints: const BoxConstraints(maxHeight: 250), child: ListView.builder(shrinkWrap: true, padding: const EdgeInsets.symmetric(vertical: 4), itemCount: _availableFilters.length, itemBuilder: (context, index) {
            String filter = _availableFilters[index]; bool isSelected = _selectedFilters.contains(filter);
            return InkWell(onTap: () { setDropdownState(() { if (isSelected) _selectedFilters.remove(filter); else _selectedFilters.add(filter); }); setState(() {}); }, child: AnimatedContainer(duration: const Duration(milliseconds: 200), padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12), decoration: BoxDecoration(color: isSelected ? const Color(0xFFFFD600).withOpacity(0.4) : Colors.transparent), child: Row(children: [ Text(filter, style: TextStyle(fontFamily: 'Sora', fontSize: 14, fontWeight: isSelected ? FontWeight.bold : FontWeight.normal, color: isSelected ? Colors.black : Colors.black87)) ])));
          }))
        ]); })))]); });
  }

  Widget _buildUnifiedFilterIcon() {
    bool hasSelection = _selectedFilters.isNotEmpty;
    return GestureDetector(key: _filterButtonKey, onTap: _showFilterDropdownOverlay, child: Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8), decoration: BoxDecoration(color: hasSelection ? Colors.white : Colors.white.withOpacity(0.2), borderRadius: BorderRadius.circular(8)), child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.receipt_long, color: hasSelection ? const Color(0xFFFFD600) : Colors.white, size: 20), const SizedBox(width: 2), Icon(Icons.arrow_drop_down, color: hasSelection ? const Color(0xFFFFD600) : Colors.white, size: 16)])));
  }

  Future<void> _selectDateRangeWithZoom(BuildContext context) async {
    DateTime? tempStart = _filterDateRange?.start; DateTime? tempEnd = _filterDateRange?.end;
    if (tempStart != null && tempEnd != null && tempStart.isAtSameMomentAs(tempEnd)) tempEnd = null;
    Alignment alignmentOrigin = Alignment.center;
    final RenderBox? box = _createdDateKey.currentContext?.findRenderObject() as RenderBox?;
    if (box != null) { Offset position = box.localToGlobal(Offset.zero); Size size = box.size; Size screenSize = MediaQuery.of(context).size; Offset center = Offset(position.dx + size.width / 2, position.dy + size.height / 2); alignmentOrigin = Alignment((center.dx / screenSize.width) * 2 - 1, (center.dy / screenSize.height) * 2 - 1); }
    await showGeneralDialog(context: context, barrierDismissible: true, barrierLabel: "Date Range Picker", barrierColor: Colors.black54, transitionDuration: const Duration(milliseconds: 400), pageBuilder: (context, anim1, anim2) => const SizedBox(), transitionBuilder: (context, anim1, anim2, child) {
      return ScaleTransition(alignment: alignmentOrigin, scale: CurvedAnimation(parent: anim1, curve: Curves.easeOutCubic), child: FadeTransition(opacity: CurvedAnimation(parent: anim1, curve: Curves.easeOut), child: StatefulBuilder(builder: (context, setModalState) {
        bool isRangeSelected = tempEnd != null && tempStart != tempEnd;
        return Dialog(backgroundColor: const Color(0xFFFFF0A1), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)), insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24), child: Padding(padding: const EdgeInsets.all(15), child: Column(mainAxisSize: MainAxisSize.min, children: [
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [const SizedBox(width: 32), const Text("Select Date", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, fontFamily: 'Sora', color: Colors.black87)), GestureDetector(onTap: () => Navigator.pop(context), child: Container(padding: const EdgeInsets.all(6), decoration: const BoxDecoration(color: Colors.transparent, shape: BoxShape.circle), child: const Icon(Icons.close, color: Colors.black87, size: 24)))]),
          const SizedBox(height: 12),
          AnimatedSize(duration: const Duration(milliseconds: 300), curve: Curves.easeOutCubic, child: isRangeSelected ? Row(mainAxisAlignment: MainAxisAlignment.center, children: [_buildDateChip(tempStart, "From Date"), Container(width: 30, height: 3, margin: const EdgeInsets.symmetric(horizontal: 8), decoration: BoxDecoration(color: const Color(0xFFFFD600), borderRadius: BorderRadius.circular(2))), _buildDateChip(tempEnd, "To Date")]) : _buildDateChip(tempStart, "Selected Date", isWide: true)),
          const SizedBox(height: 12),
          Container(padding: const EdgeInsets.all(12), decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.05), blurRadius: 10)]), child: CustomRangeCalendar(initialStart: tempStart, initialEnd: tempEnd, onChanged: (newStart, newEnd) { setModalState(() { tempStart = newStart; tempEnd = newEnd; }); })),
          const SizedBox(height: 15),
          Row(children: [Expanded(child: TextButton(onPressed: () { setModalState(() { tempStart = null; tempEnd = null; }); }, child: const Text("RESET", style: TextStyle(color: Colors.black54, fontWeight: FontWeight.bold, fontFamily: 'Sora')))), const SizedBox(width: 10), Expanded(child: ElevatedButton(onPressed: (tempStart != null) ? () { setState(() { _filterDateRange = DateTimeRange(start: tempStart!, end: tempEnd ?? tempStart!); }); Navigator.pop(context); } : null, style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFFFD600), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)), elevation: 0, padding: const EdgeInsets.symmetric(vertical: 12)), child: const Text("APPLY", style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold, fontFamily: 'Sora'))))])
        ]))); }))); });
  }

  Widget _buildDateChip(DateTime? date, String label, {bool isWide = false}) {
    return Column(children: [Text(label, style: const TextStyle(fontSize: 10, color: Colors.black54, fontFamily: 'Sora', fontWeight: FontWeight.w600)), const SizedBox(height: 4), Container(width: isWide ? 150 : 100, alignment: Alignment.center, padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8), decoration: BoxDecoration(color: date != null ? const Color(0xFFFFD600).withOpacity(0.3) : Colors.white, borderRadius: BorderRadius.circular(8), border: Border.all(color: date != null ? const Color(0xFFFFD600) : Colors.black12, width: 1.5)), child: Text(date != null ? DateFormat('dd MMM yy').format(date) : "--", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: date != null ? Colors.black : Colors.black38, fontFamily: 'Sora')))]);
  }

  Widget _buildDateFilter() {
    DateTimeRange? selectedRange = _filterDateRange; String dateText = "";
    if (selectedRange != null) { String startStr = DateFormat('dd/MM/yy').format(selectedRange.start); String endStr = DateFormat('dd/MM/yy').format(selectedRange.end); dateText = startStr == endStr ? startStr : "$startStr - $endStr"; }
    return GestureDetector(key: _createdDateKey, onTap: () => _selectDateRangeWithZoom(context), onLongPress: () { setState(() { _filterDateRange = null; }); ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Date Filter Cleared", style: TextStyle(fontFamily: 'Sora')), duration: Duration(seconds: 1))); }, child: AnimatedContainer(duration: const Duration(milliseconds: 300), curve: Curves.easeOutCubic, padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8), decoration: BoxDecoration(color: selectedRange != null ? Colors.white : Colors.white.withOpacity(0.2), borderRadius: BorderRadius.circular(8)), child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.calendar_month, color: selectedRange != null ? const Color(0xFFFFD600) : Colors.white, size: 20), AnimatedSize(duration: const Duration(milliseconds: 300), curve: Curves.easeOutCubic, child: (_isSearchExpanded || selectedRange == null) ? const SizedBox.shrink() : Row(mainAxisSize: MainAxisSize.min, children: [const SizedBox(width: 6), Text(dateText, style: const TextStyle(color: Colors.black87, fontSize: 12, fontWeight: FontWeight.bold, fontFamily: 'Sora')), const SizedBox(width: 6), GestureDetector(onTap: () { setState(() { _filterDateRange = null; }); }, child: const Icon(Icons.close, color: Colors.red, size: 16))]))])));
  }

  Widget _buildRequestRow(String title, IconData icon, Color iconColor) {
    return GestureDetector(onTap: () { setState(() { _activeRequestForm = title; _isRequestExpanded = false; }); }, child: Container(margin: const EdgeInsets.only(bottom: 10), padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14), decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: Colors.grey.shade300, width: 1.5), boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.02), blurRadius: 4, offset: const Offset(0, 2))]), child: Row(children: [Container(padding: const EdgeInsets.all(6), decoration: BoxDecoration(color: iconColor.withOpacity(0.1), shape: BoxShape.circle), child: Icon(icon, color: iconColor, size: 18)), const SizedBox(width: 14), Text(title, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w900, color: Colors.black87, fontFamily: 'Sora')), const Spacer(), Icon(Icons.arrow_forward_ios_rounded, color: Colors.grey.shade400, size: 14)])));
  }

  Widget _buildFilterHeader() {
    bool hasActiveSearch = _searchQuery.isNotEmpty && !_isSearchExpanded;
    return AnimatedContainer(duration: const Duration(milliseconds: 300), curve: Curves.easeOutCubic, height: _showFilterBar ? 60 : 0, color: const Color(0xFFFFD600), padding: const EdgeInsets.fromLTRB(15, 0, 10, 15), child: _showFilterBar ? Row(children: [AnimatedContainer(duration: const Duration(milliseconds: 300), curve: Curves.easeOutCubic, width: _isSearchExpanded ? 220 : 36, height: 38, child: _isSearchExpanded ? Row(children: [Expanded(child: Container(height: 38, decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)), child: TextField(controller: _searchController, focusNode: _topSearchFocusNode, autofocus: true, onChanged: (val) => setState(() => _searchQuery = val.toLowerCase()), style: const TextStyle(fontSize: 14, fontFamily: 'Sora'), decoration: const InputDecoration(hintText: "Search...", border: InputBorder.none, isDense: true, contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10))))), GestureDetector(onTap: () { _searchController.clear(); setState(() { _searchQuery = ""; _isSearchExpanded = false; }); }, child: const Padding(padding: EdgeInsets.only(left: 6), child: Icon(Icons.close, color: Colors.white, size: 22)))]) : GestureDetector(onTap: () { setState(() { _isSearchExpanded = true; }); }, child: Container(width: 36, height: 36, decoration: BoxDecoration(color: hasActiveSearch ? Colors.white : Colors.white.withOpacity(0.2), borderRadius: BorderRadius.circular(8)), child: Icon(Icons.search, color: hasActiveSearch ? const Color(0xFFFFD600) : Colors.white, size: 20)))), const Spacer(), Row(mainAxisAlignment: MainAxisAlignment.end, children: [_buildUnifiedFilterIcon(), const SizedBox(width: 8), _buildDateFilter()])]) : null);
  }

  Widget _buildShiningBadge(String text, {bool isBlue = false}) {
    return Center(child: Container(padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6), decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: isBlue ? [Colors.blueAccent.shade100, Colors.blueAccent.shade700, Colors.blue.shade900] : [Colors.grey.shade700, Colors.black87, Colors.black]), borderRadius: BorderRadius.circular(20), boxShadow: [BoxShadow(color: (isBlue ? Colors.blueAccent : Colors.black).withOpacity(0.4), blurRadius: 8, offset: const Offset(0, 3))]), child: Row(mainAxisSize: MainAxisSize.min, children: [if (isBlue) ...[const Icon(Icons.mark_chat_unread_rounded, color: Colors.white, size: 13), const SizedBox(width: 6)], Text(text, style: const TextStyle(color: Colors.white, fontSize: 10, fontFamily: 'Sora', fontWeight: FontWeight.bold))])));
  }

  Widget _buildLogsList() {
    List<Map<String, dynamic>> activeLogs = _filteredLogs;
    if (_isLoadingLogs && _customerLogs.isEmpty) return _buildFullShimmerList();
    else if (_hasLogError && _customerLogs.isEmpty) return const Center(child: Text("Error fetching data.", style: TextStyle(fontFamily: 'Sora', color: Colors.black54)));
    else if (activeLogs.isEmpty) return const SizedBox.shrink();

    int topIndicatorCount = _isLoadingOlder ? 1 : 0; int bottomIndicatorCount = _isLoadingNewer ? 1 : 0;
    int itemCount = activeLogs.length + topIndicatorCount + bottomIndicatorCount;

    return Stack(
      children: [
        Scrollbar(controller: _logScrollController, thickness: 6, radius: const Radius.circular(20), interactive: true, child: ListView.builder(reverse: true, controller: _logScrollController, physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()), padding: const EdgeInsets.fromLTRB(20, 20, 20, 125), itemCount: itemCount, itemBuilder: (context, index) {
          if (bottomIndicatorCount > 0 && index == 0) return _buildSingleShimmerItem();
          int logIndex = index - bottomIndicatorCount;
          if (logIndex >= 0 && logIndex < activeLogs.length) return _buildLogCard(activeLogs[logIndex]);
          if (topIndicatorCount > 0 && index == itemCount - 1) return _buildSingleShimmerItem();
          return const SizedBox.shrink();
        })),
        Positioned(top: 20, left: 0, right: 0, child: IgnorePointer(child: AnimatedOpacity(duration: const Duration(milliseconds: 300), opacity: _showNoMoreOlder ? 1.0 : 0.0, child: _buildShiningBadge("No older data found", isBlue: false)))),
        Positioned(bottom: 100, left: 0, right: 0, child: IgnorePointer(child: AnimatedOpacity(duration: const Duration(milliseconds: 300), opacity: _showNoMoreNewer ? 1.0 : 0.0, child: _buildShiningBadge("No newer data found", isBlue: false)))),
        Positioned(bottom: 100, left: 0, right: 0, child: IgnorePointer(child: AnimatedOpacity(duration: const Duration(milliseconds: 300), opacity: _showNewDataLoaded ? 1.0 : 0.0, child: _buildShiningBadge("New data has been loaded", isBlue: true)))),
      ],
    );
  }

  Widget _buildLogCard(Map<String, dynamic> log) {
    String type = log['type']?.toString().toUpperCase() ?? "UNKNOWN"; String action = log['action']?.toString().toUpperCase() ?? "";
    String dateFormatted = _formatDateTime(log['created_at']);
    int logId = int.tryParse(log['id']?.toString() ?? "0") ?? 0; bool isNewlyLoaded = _highlightedNewLogIds.contains(logId);
    Map<String, dynamic> detailObj = {}; if (log['detail'] is Map) detailObj = Map<String, dynamic>.from(log['detail']);
    String amount = detailObj['amount']?.toString() ?? ""; bool isCreate = action == "CREATE";
    Color iconColor = isCreate ? Colors.green : Colors.orange;

    return Align(alignment: isCreate ? Alignment.centerLeft : Alignment.centerRight, child: GestureDetector(onTap: () => _showLogDetailModal(log), child: Container(margin: const EdgeInsets.only(bottom: 12), padding: const EdgeInsets.all(12), constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.75), decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.only(topLeft: Radius.circular(isCreate ? 0 : 16), topRight: Radius.circular(isCreate ? 16 : 0), bottomLeft: const Radius.circular(16), bottomRight: const Radius.circular(16)), boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.04), blurRadius: 8, offset: const Offset(0, 3))], border: Border(left: isCreate ? BorderSide(color: iconColor, width: 4) : BorderSide.none, right: !isCreate ? BorderSide(color: iconColor, width: 4) : BorderSide.none)), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Expanded(child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(isCreate ? Icons.add_circle : Icons.edit, color: iconColor, size: 16), const SizedBox(width: 8), Flexible(child: Text("$action $type", style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, fontFamily: 'Sora', color: Colors.grey.shade800), overflow: TextOverflow.ellipsis))])), if (amount.isNotEmpty && amount != "0") Padding(padding: const EdgeInsets.only(left: 8.0), child: Text("₹$amount", style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, fontFamily: 'Sora', color: Colors.black87)))]), const SizedBox(height: 10), Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [const Spacer(), Row(mainAxisSize: MainAxisSize.min, children: [if (isNewlyLoaded) ...[Container(width: 8, height: 8, decoration: const BoxDecoration(color: Colors.blueAccent, shape: BoxShape.circle)), const SizedBox(width: 4), const Text("New", style: TextStyle(fontSize: 10, color: Colors.blueAccent, fontWeight: FontWeight.bold, fontFamily: 'Sora')), const SizedBox(width: 12)], const Icon(Icons.access_time, size: 12, color: Colors.grey), const SizedBox(width: 5), Text(dateFormatted, style: const TextStyle(fontSize: 10, fontFamily: 'Sora', color: Colors.grey, fontWeight: FontWeight.w600))])])]))));
  }

  void _showLogDetailModal(Map<String, dynamic> log) {
    String type = log['type']?.toString().toUpperCase() ?? "UNKNOWN"; String action = log['action']?.toString().toUpperCase() ?? "";
    String createdFormatted = _formatDateTime(log['created_at']); String updatedFormatted = _formatDateTime(log['updated_at']);
    Map<String, dynamic> detailObj = {}; if (log['detail'] is Map) detailObj = Map<String, dynamic>.from(log['detail']);
    String amount = detailObj['amount']?.toString() ?? "0"; String receipt = detailObj['receipt']?.toString() ?? "N/A"; String note = "None";
    if (detailObj['detail'] is Map && detailObj['detail']['note'] != null) note = detailObj['detail']['note'].toString();

    int paymentId = int.tryParse(log['target_id']?.toString() ?? detailObj['id']?.toString() ?? log['id']?.toString() ?? "0") ?? 0;
    bool isPaymentCreate = action == "CREATE" && type.contains("PAYMENT");

    showDialog(context: context, builder: (context) { 
      bool isReversing = false;
      return Dialog(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)), insetPadding: const EdgeInsets.all(20), child: StatefulBuilder(builder: (context, setModalState) { return Container(padding: const EdgeInsets.all(20), decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)), child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Row(children: [Icon(action == "CREATE" ? Icons.add_circle : Icons.edit_note, color: action == "CREATE" ? Colors.green : Colors.orange), const SizedBox(width: 10), Text("$action $type", style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, fontFamily: 'Sora'))]), if (isPaymentCreate && paymentId > 0) IconButton(tooltip: "Reverse Payment", icon: isReversing ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.red)) : const Icon(Icons.undo, color: Colors.red), onPressed: isReversing ? null : () async { setModalState(() => isReversing = true); await _reversePayment(paymentId, context); if (mounted) setModalState(() => isReversing = false); })]), const Divider(height: 25, thickness: 1), _buildModalRow(Icons.currency_rupee, "Amount", "₹$amount", isBold: true), _buildModalRow(Icons.receipt_long, "Receipt No.", receipt), const SizedBox(height: 10), _buildModalRow(Icons.access_time_filled, "Created", createdFormatted), _buildModalRow(Icons.update, "Updated", updatedFormatted), const SizedBox(height: 10), _buildModalRow(Icons.notes, "Note", note), const SizedBox(height: 25), SizedBox(width: double.infinity, child: ElevatedButton(onPressed: () => Navigator.pop(context), style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFFFD600), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)), padding: const EdgeInsets.symmetric(vertical: 12)), child: const Text("Close", style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold, fontFamily: 'Sora'))))])); })); });
  }

  Widget _buildModalRow(IconData icon, String label, String value, {bool isBold = false}) {
    return Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Icon(icon, size: 16, color: Colors.grey), const SizedBox(width: 10), Text("$label:", style: const TextStyle(color: Colors.grey, fontSize: 13, fontFamily: 'Sora')), const SizedBox(width: 10), Expanded(child: Text(value, style: TextStyle(fontWeight: isBold ? FontWeight.bold : FontWeight.normal, fontSize: isBold ? 14 : 13, color: Colors.black87, fontFamily: 'Sora')))]));
  }

  Widget _buildSingleShimmerItem() {
    return Align(
        alignment: Alignment.centerLeft,
        child: Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(16),
            constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.70),
            decoration: const BoxDecoration(color: Colors.white, borderRadius: BorderRadius.only(topLeft: Radius.circular(0), topRight: Radius.circular(16), bottomLeft: Radius.circular(16), bottomRight: Radius.circular(16))),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        ShimmerWidget.rectangular(height: 14, width: 100),
                        ShimmerWidget.rectangular(height: 14, width: 40)
                      ]
                  ),
                  const SizedBox(height: 15),
                  const Align(
                      alignment: Alignment.centerRight,
                      child: ShimmerWidget.rectangular(height: 10, width: 80)
                  )
                ]
            )
        )
    );
  }
  Widget _buildFullShimmerList() { return ListView.builder(padding: const EdgeInsets.fromLTRB(20, 10, 20, 20), itemCount: 4, itemBuilder: (context, index) => _buildSingleShimmerItem()); }

  Widget _buildAnimatedHeader() {
    String rawName = widget.customerData['name']?.toString() ?? "Unknown"; String formattedName = _toTitleCase(rawName);
    return AnimatedContainer(duration: const Duration(milliseconds: 400), curve: Curves.easeOutCubic, padding: const EdgeInsets.only(top: 8, bottom: 12), decoration: const BoxDecoration(color: Color(0xFFFFD600)), child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [Row(children: [IconButton(icon: const Icon(Icons.arrow_back_ios_new, color: Colors.white, size: 20), onPressed: () => Navigator.pop(context)), Expanded(child: SizedBox(width: MediaQuery.of(context).size.width * 0.60, child: Text(formattedName, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.white, fontFamily: 'Sora', height: 1.2)))), AnimatedOpacity(duration: const Duration(milliseconds: 200), opacity: _isInfoExpanded ? 0.0 : 1.0, child: IgnorePointer(ignoring: _isInfoExpanded, child: IconButton(icon: Icon(_showFilterBar ? Icons.filter_alt_off : Icons.filter_alt, color: Colors.white), onPressed: () => setState(() => _showFilterBar = !_showFilterBar)))), IconButton(onPressed: () { setState(() { _isInfoExpanded = !_isInfoExpanded; if (_isInfoExpanded) _showFilterBar = false; }); }, icon: AnimatedSwitcher(duration: const Duration(milliseconds: 300), transitionBuilder: (child, animation) => RotationTransition(turns: child.key == const ValueKey('close') ? Tween<double>(begin: 0.5, end: 1).animate(animation) : Tween<double>(begin: -0.5, end: 0).animate(animation), child: FadeTransition(opacity: animation, child: child)), child: _isInfoExpanded ? const Icon(Icons.close, key: ValueKey('close'), color: Colors.white, size: 24) : const Icon(Icons.info_outline_rounded, key: ValueKey('info'), color: Colors.white, size: 24)))]), AnimatedSize(duration: const Duration(milliseconds: 400), curve: Curves.easeOutCubic, alignment: Alignment.topCenter, child: _isInfoExpanded ? Container(width: double.infinity, padding: const EdgeInsets.symmetric(vertical: 6.0), child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [Container(padding: const EdgeInsets.all(4), decoration: BoxDecoration(color: Colors.black.withOpacity(0.05), borderRadius: BorderRadius.circular(4)), child: const Icon(Icons.manage_accounts_rounded, color: Colors.black87, size: 14)), const SizedBox(width: 8), const Text("Account Details", style: TextStyle(color: Colors.black87, fontSize: 13.0, fontWeight: FontWeight.w800, fontFamily: 'Sora', letterSpacing: 0.5))])) : const SizedBox(width: double.infinity, height: 0))]));
  }

  Widget _buildRequestForm() {
    bool isPackageEdit = _activeRequestForm == 'Change Package'; bool isAccountInfoEdit = _activeRequestForm == 'Account Info'; bool isCustomerInfoEdit = _activeRequestForm == 'Customer Info';
    final accountsData = _getMappedAccountsData();
    final transactionData = accountsData.isNotEmpty ? accountsData[0] : {};
    final dynamic packageData = transactionData['package'];
    String currentPackageName = packageData is Map ? (packageData['package']?.toString() ?? "") : ""; String currentPackageDetails = packageData is Map ? (packageData['pack_detail']?.toString() ?? "") : "";
    String currentMso = transactionData['type']?.toString() ?? ""; String currentSmartcard = transactionData['receipt']?.toString() ?? ""; String currentAccountId = transactionData['id']?.toString() ?? ""; String currentCreated = _formatTxnDate(transactionData['created_at']);
    final customer = transactionData['customer'] ?? {}; String currentCustomerName = customer['name']?.toString() ?? ""; String currentCustomerCode = customer['id']?.toString() ?? ""; String currentCustomerMobile = customer['mobile']?.toString() ?? "";

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(child: Text("${_activeRequestForm?.toUpperCase()} ${(isPackageEdit || isAccountInfoEdit || isCustomerInfoEdit) ? 'DETAIL' : 'REQUEST'}", style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.grey, fontFamily: 'Sora', letterSpacing: 1.2))),
          const SizedBox(height: 25),
          if (isPackageEdit) ...[
            const Text("Package Name", style: TextStyle(fontSize: 12, color: Colors.grey, fontFamily: 'Sora', fontWeight: FontWeight.bold)), const SizedBox(height: 8), TextFormField(initialValue: currentPackageName, style: const TextStyle(fontFamily: 'Sora', fontSize: 14, fontWeight: FontWeight.bold), decoration: InputDecoration(hintText: "Enter Package Name...", hintStyle: const TextStyle(fontSize: 13, fontFamily: 'Sora', color: Colors.black38), filled: true, fillColor: Colors.grey.shade50, contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14), border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: Colors.grey.shade300)), enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: Colors.grey.shade300)), focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0xFFFFD600), width: 1.5)))),
            const SizedBox(height: 16), const Text("Package Details", style: TextStyle(fontSize: 12, color: Colors.grey, fontFamily: 'Sora', fontWeight: FontWeight.bold)), const SizedBox(height: 8), TextFormField(initialValue: currentPackageDetails, maxLines: 4, style: const TextStyle(fontFamily: 'Sora', fontSize: 14), decoration: InputDecoration(hintText: "Enter Package Details...", hintStyle: const TextStyle(fontSize: 13, fontFamily: 'Sora', color: Colors.black38), filled: true, fillColor: Colors.grey.shade50, contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14), border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: Colors.grey.shade300)), enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: Colors.grey.shade300)), focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0xFFFFD600), width: 1.5)))),
          ] else if (isAccountInfoEdit) ...[
            const Text("MSO / Type", style: TextStyle(fontSize: 12, color: Colors.grey, fontFamily: 'Sora', fontWeight: FontWeight.bold)), const SizedBox(height: 8), TextFormField(initialValue: currentMso, style: const TextStyle(fontFamily: 'Sora', fontSize: 14, fontWeight: FontWeight.bold), decoration: InputDecoration(prefixIcon: Icon(Icons.router_rounded, color: Colors.grey.shade400, size: 20), hintText: "Enter MSO or Type...", hintStyle: const TextStyle(fontSize: 13, fontFamily: 'Sora', color: Colors.black38), filled: true, fillColor: Colors.white, contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14), border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: Colors.grey.shade300)), enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: Colors.grey.shade300)), focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0xFFFFD600), width: 1.5)))),
            const SizedBox(height: 16), const Text("Smartcard / Ref Number", style: TextStyle(fontSize: 12, color: Colors.grey, fontFamily: 'Sora', fontWeight: FontWeight.bold)), const SizedBox(height: 8), TextFormField(initialValue: currentSmartcard, style: const TextStyle(fontFamily: 'Sora', fontSize: 14, fontWeight: FontWeight.bold), decoration: InputDecoration(prefixIcon: Icon(Icons.credit_card, color: Colors.grey.shade400, size: 20), hintText: "Enter Smartcard Number...", hintStyle: const TextStyle(fontSize: 13, fontFamily: 'Sora', color: Colors.black38), filled: true, fillColor: Colors.white, contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14), border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: Colors.grey.shade300)), enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: Colors.grey.shade300)), focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0xFFFFD600), width: 1.5)))),
            const SizedBox(height: 16),
            Row(children: [Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [const Text("Account ID", style: TextStyle(fontSize: 12, color: Colors.grey, fontFamily: 'Sora', fontWeight: FontWeight.bold)), const SizedBox(height: 8), TextFormField(initialValue: currentAccountId, readOnly: true, style: TextStyle(fontFamily: 'Sora', fontSize: 14, fontWeight: FontWeight.bold, color: Colors.grey.shade700), decoration: InputDecoration(filled: true, fillColor: Colors.grey.shade100, contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14), border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: Colors.grey.shade300)), enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: Colors.grey.shade300)), focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0xFFFFD600), width: 1.5))))])), const SizedBox(width: 12), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [const Text("Created", style: TextStyle(fontSize: 12, color: Colors.grey, fontFamily: 'Sora', fontWeight: FontWeight.bold)), const SizedBox(height: 8), TextFormField(initialValue: currentCreated, readOnly: true, style: TextStyle(fontFamily: 'Sora', fontSize: 14, fontWeight: FontWeight.bold, color: Colors.grey.shade700), decoration: InputDecoration(filled: true, fillColor: Colors.grey.shade100, contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14), border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: Colors.grey.shade300)), enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: Colors.grey.shade300)), focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0xFFFFD600), width: 1.5))))]))]),
          ] else if (isCustomerInfoEdit) ...[
            const Text("Customer Name", style: TextStyle(fontSize: 12, color: Colors.grey, fontFamily: 'Sora', fontWeight: FontWeight.bold)), const SizedBox(height: 8), TextFormField(initialValue: currentCustomerName, style: const TextStyle(fontFamily: 'Sora', fontSize: 14, fontWeight: FontWeight.bold), decoration: InputDecoration(prefixIcon: Icon(Icons.person, color: Colors.grey.shade400, size: 20), hintText: "Enter Customer Name...", hintStyle: const TextStyle(fontSize: 13, fontFamily: 'Sora', color: Colors.black38), filled: true, fillColor: Colors.white, contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14), border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: Colors.grey.shade300)), enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: Colors.grey.shade300)), focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0xFFFFD600), width: 1.5)))),
            const SizedBox(height: 16),
            Row(children: [Expanded(flex: 3, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [const Text("Mobile Number", style: TextStyle(fontSize: 12, color: Colors.grey, fontFamily: 'Sora', fontWeight: FontWeight.bold)), const SizedBox(height: 8), TextFormField(initialValue: currentCustomerMobile, keyboardType: TextInputType.phone, style: const TextStyle(fontFamily: 'Sora', fontSize: 14, fontWeight: FontWeight.bold), decoration: InputDecoration(prefixIcon: Icon(Icons.phone_android, color: Colors.grey.shade400, size: 20), hintText: "Enter Mobile...", hintStyle: const TextStyle(fontSize: 13, fontFamily: 'Sora', color: Colors.black38), filled: true, fillColor: Colors.white, contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14), border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: Colors.grey.shade300)), enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: Colors.grey.shade300)), focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0xFFFFD600), width: 1.5))))])), const SizedBox(width: 12), Expanded(flex: 2, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [const Text("Customer Code", style: TextStyle(fontSize: 12, color: Colors.grey, fontFamily: 'Sora', fontWeight: FontWeight.bold)), const SizedBox(height: 8), TextFormField(initialValue: currentCustomerCode, readOnly: true, style: TextStyle(fontFamily: 'Sora', fontSize: 14, fontWeight: FontWeight.bold, color: Colors.grey.shade700), decoration: InputDecoration(filled: true, fillColor: Colors.grey.shade100, contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14), border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: Colors.grey.shade300)), enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: Colors.grey.shade300)), focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0xFFFFD600), width: 1.5))))]))]),
          ] else ...[
            const Text("Subject", style: TextStyle(fontSize: 12, color: Colors.grey, fontFamily: 'Sora', fontWeight: FontWeight.bold)), const SizedBox(height: 8), TextField(style: const TextStyle(fontFamily: 'Sora', fontSize: 14), decoration: InputDecoration(hintText: "Enter $_activeRequestForm subject...", hintStyle: const TextStyle(fontSize: 13, fontFamily: 'Sora', color: Colors.black38), filled: true, fillColor: Colors.grey.shade50, contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14), border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: Colors.grey.shade300)), enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: Colors.grey.shade300)), focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0xFFFFD600), width: 1.5)))),
            const SizedBox(height: 16), const Text("Description", style: TextStyle(fontSize: 12, color: Colors.grey, fontFamily: 'Sora', fontWeight: FontWeight.bold)), const SizedBox(height: 8), TextField(maxLines: 4, style: const TextStyle(fontFamily: 'Sora', fontSize: 14), decoration: InputDecoration(hintText: "Please describe your request in detail...", hintStyle: const TextStyle(fontSize: 13, fontFamily: 'Sora', color: Colors.black38), filled: true, fillColor: Colors.grey.shade50, contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14), border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: Colors.grey.shade300)), enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: Colors.grey.shade300)), focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0xFFFFD600), width: 1.5)))),
          ],
          const SizedBox(height: 30),
          Row(children: [Expanded(child: TextButton(onPressed: () { setState(() { _activeRequestForm = null; _isRequestExpanded = true; }); }, style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 14)), child: const Text("CANCEL", style: TextStyle(color: Colors.black54, fontWeight: FontWeight.bold, fontFamily: 'Sora', letterSpacing: 0.5)))), const SizedBox(width: 12), Expanded(child: ElevatedButton(onPressed: () { ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("$_activeRequestForm updated successfully!", style: const TextStyle(fontFamily: 'Sora')), backgroundColor: Colors.green)); setState(() { _activeRequestForm = null; _isRequestExpanded = false; }); }, style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFFFD600), padding: const EdgeInsets.symmetric(vertical: 14), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)), elevation: 0), child: const Text("SUBMIT", style: TextStyle(color: Colors.black87, fontWeight: FontWeight.w900, fontSize: 13, fontFamily: 'Sora', letterSpacing: 0.5))))]),
        ],
      ),
    );
  }

  List<Map<String, dynamic>> _getMappedAccountsData() {
    final List<dynamic> accounts = widget.customerData['accounts'] ?? [];
    List<Map<String, dynamic>> mapped = [];
    for (var account in accounts) {
      mapped.add({
        "status": account['status'] ?? "Unknown", "payment": account['amount'] ?? "0.00", "receipt": account['smartcard'] ?? "-",
        "type": account['mso'] ?? "Subscription", "id": account['id'], "created_at": account['created_at'],
        "customer": { "name": widget.customerData['name'], "id": widget.customerData['code'], "mobile": widget.customerData['mobile'] },
        "detail": account['detail'], "package": account['package'], "smartcard": account['smartcard']
      });
    }
    return mapped;
  }

  Widget _buildTransactionDetailsView() {
    final accountsData = _getMappedAccountsData();
    if (accountsData.isEmpty) return const Center(child: Text("No transaction details available.", style: TextStyle(fontFamily: 'Sora', color: Colors.grey)));

    final customer = accountsData[0]['customer'] ?? {};
    final String overallStatus = widget.customerData['status']?.toString() ?? "Pending";
    final transactionData = accountsData[0]; // Fallback for top overview amount

    Color statusColor;
    IconData statusIcon;

    if (overallStatus.toLowerCase() == "active" || overallStatus.toLowerCase() == "success") {
      statusColor = Colors.green;
      statusIcon = Icons.check_circle;
    } else if (overallStatus.toLowerCase() == "f.l" || overallStatus.toLowerCase() == "disconnected") {
      statusColor = Colors.red;
      statusIcon = Icons.cancel;
    } else {
      statusColor = Colors.orange;
      statusIcon = Icons.access_time_filled;
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 140),
      physics: const BouncingScrollPhysics(),
      child: Column(
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 16),
            decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.05), blurRadius: 10, offset: const Offset(0, 4))],
                border: Border.all(color: statusColor.withOpacity(0.2), width: 1.5)
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    const Text("Account Overview", style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, fontFamily: 'Sora', color: Colors.black87)),
                    Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(color: statusColor.withOpacity(0.1), borderRadius: BorderRadius.circular(8)),
                        child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(statusIcon, color: statusColor, size: 12),
                              const SizedBox(width: 4),
                              Text(overallStatus.toUpperCase(), style: TextStyle(color: statusColor, fontWeight: FontWeight.bold, letterSpacing: 0.5, fontSize: 10, fontFamily: 'Sora'))
                            ]
                        )
                    ),
                  ],
                ),

                AnimatedSize(
                  duration: const Duration(milliseconds: 300), curve: Curves.easeOutCubic,
                  child: _isLoadingDues
                      ? const Padding(padding: EdgeInsets.symmetric(vertical: 20), child: Center(child: CircularProgressIndicator(color: Color(0xFFFFD600))))
                      : (_isDuesFetched && _duesAccounts.isNotEmpty)
                      ? Padding(
                    padding: const EdgeInsets.only(top: 16, bottom: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: _duesAccounts.map((acc) {
                        final dues = acc['dues'] ?? [];
                        return Container(
                          margin: const EdgeInsets.only(bottom: 12), padding: const EdgeInsets.all(12), decoration: BoxDecoration(color: Colors.grey.shade50, borderRadius: BorderRadius.circular(12), border: Border.all(color: Colors.grey.shade200)),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Row(children: [const Icon(Icons.credit_card, size: 14, color: Colors.blueGrey), const SizedBox(width: 6), Text("${acc['smartcard']}", style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, fontFamily: 'Sora'))]), Container(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2), decoration: BoxDecoration(color: Colors.orange.shade100, borderRadius: BorderRadius.circular(4)), child: Text("${acc['acc_type']}", style: TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: Colors.orange.shade900, fontFamily: 'Sora')))]),
                              const SizedBox(height: 8),
                              if (dues.isEmpty) const Text("No pending dues", style: TextStyle(fontSize: 11, color: Colors.green, fontWeight: FontWeight.w600, fontFamily: 'Sora'))
                              else Column(children: dues.map<Widget>((due) => Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Text("• ${due['monthYear']}", style: const TextStyle(fontSize: 11, color: Colors.black87, fontFamily: 'Sora')), Text("₹${due['amount']}", style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.redAccent, fontFamily: 'Sora'))]))).toList()),
                              const Padding(padding: EdgeInsets.symmetric(vertical: 6), child: Divider(height: 1, color: Colors.black12)),
                              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [const Text("Account Total:", style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.black54, fontFamily: 'Sora')), Text("₹${acc['amount']}", style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Colors.black, fontFamily: 'Sora'))])
                            ],
                          ),
                        );
                      }).toList(),
                    ),
                  ) : const SizedBox.shrink(),
                ),

                if (_isDuesFetched && _duesAccounts.isNotEmpty)
                  const Divider(height: 16, color: Colors.black12),

                Padding(
                  padding: const EdgeInsets.only(top: 8.0),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      const Text("Total Payment", style: TextStyle(fontSize: 13, color: Colors.grey, fontFamily: 'Sora', fontWeight: FontWeight.bold)),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text("₹ ${_totalDues > 0 ? _totalDues.toStringAsFixed(1) : transactionData['payment']}", style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: statusColor, fontFamily: 'Sora')),
                          const SizedBox(width: 12),
                          GestureDetector(
                              onTap: () { setState(() { _isInfoExpanded = false; }); _openPaymentDetails(); },
                              child: Container(
                                  padding: const EdgeInsets.all(8),
                                  decoration: BoxDecoration(color: Colors.green.withOpacity(0.1), borderRadius: BorderRadius.circular(8)),
                                  child: const Icon(Icons.payments_outlined, size: 18, color: Colors.green)
                              )
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),

          _buildTxnInfoCard(
              "Customer Info",
              [
                _buildTxnRow("Name", customer['name'] ?? "-"),
                _buildTxnRow("Customer Code", "${customer['id'] ?? '-'}"),
                _buildTxnRow("Mobile", "${customer['mobile'] ?? '-'}"),
              ],
              trailing: GestureDetector(
                  onTap: () { setState(() { _isInfoExpanded = false; _isRequestExpanded = true; _activeRequestForm = 'Customer Info'; }); },
                  child: Container(padding: const EdgeInsets.all(8), decoration: BoxDecoration(color: Colors.blue.withOpacity(0.1), borderRadius: BorderRadius.circular(8)), child: const Icon(Icons.edit, size: 16, color: Colors.blue))
              )
          ),
          const SizedBox(height: 15),

          ...accountsData.map((txn) {
             final packageData = txn['package'];
             final detailData = txn['detail'];
             return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                   _buildTxnInfoCard(
                       "Account Info (${txn['receipt'] ?? '-'})",
                       [
                         _buildTxnRow("MSO / Type", txn['type'] ?? "-"),
                         _buildTxnRow("Smartcard / Ref", txn['receipt'] ?? "-"),
                         _buildTxnRow("Account ID", "${txn['id'] ?? '-'}"),
                         _buildTxnRow("Created", _formatTxnDate(txn['created_at']))
                       ],
                       trailing: null
                       // Omitted edit button for dynamic lists to avoid complex activeForm logic
                   ),
                   const SizedBox(height: 15),

                   if (packageData != null && packageData is Map)
                     Padding(
                         padding: const EdgeInsets.only(bottom: 15),
                         child: _buildTxnInfoCard(
                             "Package Details",
                             [
                               _buildTxnRow("Plan Name", packageData['package'] ?? "-", isBold: true),
                               if (packageData['pack_detail'] != null)
                                 Padding(
                                     padding: const EdgeInsets.only(top: 8.0),
                                     child: Text(
                                         packageData['pack_detail'].toString().replaceAll(',', ', '),
                                         style: TextStyle(fontSize: 11, color: Colors.grey[700], height: 1.4, fontFamily: 'Sora')
                                     )
                                 )
                             ],
                             trailing: null
                         )
                     ),

                   if (detailData is Map)
                     Padding(
                         padding: const EdgeInsets.only(bottom: 15),
                         child: _buildTxnDuesBreakdown(detailData)
                     )
                   else
                     const Padding(padding: EdgeInsets.only(bottom: 15), child: Center(child: Text("No allocation details available", style: TextStyle(color: Colors.grey, fontFamily: 'Sora')))),
                   
                   if (txn != accountsData.last)
                     const Divider(height: 30, color: Colors.black12)
                ]
             );
          }),

          const SizedBox(height: 40),
        ],
      ),
    );
  }

  Widget _buildTxnInfoCard(String title, List<Widget> children, {Widget? trailing}) {
    return Container(width: double.infinity, padding: const EdgeInsets.all(16), decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.04), blurRadius: 10, offset: const Offset(0, 4))]), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Text(title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold, fontFamily: 'Sora', color: Colors.black87)), if (trailing != null) trailing]), const SizedBox(height: 12), ...children]));
  }

  Widget _buildTxnRow(String label, String value, {bool isBold = false}) { return Padding(padding: const EdgeInsets.symmetric(vertical: 6.0), child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Text(label, style: const TextStyle(color: Colors.grey, fontSize: 12, fontFamily: 'Sora', fontWeight: FontWeight.w500)), const SizedBox(width: 10), Expanded(child: Text(value, textAlign: TextAlign.right, style: TextStyle(fontWeight: isBold ? FontWeight.bold : FontWeight.w600, fontSize: 13, fontFamily: 'Sora', color: Colors.black87)))])); }

  Widget _buildTxnDuesBreakdown(Map<dynamic, dynamic> detail) {
    List<dynamic> dues = detail['dues'] ?? []; List<dynamic> pays = detail['pays'] ?? []; List<dynamic> cons = detail['cons'] ?? [];
    int count = [dues.length, pays.length, cons.length].reduce((a, b) => a > b ? a : b);
    return Container(
      padding: const EdgeInsets.all(20), decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.05), blurRadius: 10)]),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text("Financial Allocation", style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, fontFamily: 'Sora')), const Divider(height: 25),
          Container(padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8), decoration: BoxDecoration(color: Colors.grey.shade100, borderRadius: BorderRadius.circular(8)), child: const Row(children: [Expanded(flex: 2, child: Text("Dues", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11, fontFamily: 'Sora'))), Expanded(flex: 2, child: Text("Paid", textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11, fontFamily: 'Sora'))), Expanded(flex: 2, child: Text("Cons", textAlign: TextAlign.right, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11, fontFamily: 'Sora')))])),
          const SizedBox(height: 10),
          if (count > 0) ListView.separated(shrinkWrap: true, physics: const NeverScrollableScrollPhysics(), itemCount: count, separatorBuilder: (ctx, i) => const Divider(height: 15, color: Colors.black12), itemBuilder: (context, index) { String d = index < dues.length ? dues[index].toString() : "-"; String p = index < pays.length ? "₹${pays[index]}" : "-"; String c = index < cons.length ? "₹${cons[index]}" : "-"; return Padding(padding: const EdgeInsets.symmetric(horizontal: 4.0, vertical: 4), child: Row(children: [Expanded(flex: 2, child: Text(d, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12, fontFamily: 'Sora'))), Expanded(flex: 2, child: Text(p, textAlign: TextAlign.center, style: const TextStyle(color: Colors.green, fontWeight: FontWeight.bold, fontSize: 12, fontFamily: 'Sora'))), Expanded(flex: 2, child: Text(c, textAlign: TextAlign.right, style: const TextStyle(color: Colors.redAccent, fontSize: 12, fontFamily: 'Sora')))])); })
          else const Center(child: Padding(padding: EdgeInsets.all(10.0), child: Text("No transaction history", style: TextStyle(color: Colors.grey, fontFamily: 'Sora')))),
          if (detail['balance'] != null) Padding(padding: const EdgeInsets.only(top: 15.0), child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [const Text("Current Balance: ", style: TextStyle(fontWeight: FontWeight.bold, fontFamily: 'Sora')), Text("₹${detail['balance']}", style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.red, fontSize: 16, fontFamily: 'Sora'))]))
        ],
      ),
    );
  }

  String _formatTxnDate(String? dateStr) { if (dateStr == null) return "-"; if (dateStr.contains("T")) return dateStr.split("T")[0]; return dateStr; }
}

String _toTitleCase(String text) { if (text.trim().isEmpty) return ""; return text.trim().toLowerCase().split(RegExp(r'\s+')).map((word) { if (word.isEmpty) return ""; return word[0].toUpperCase() + word.substring(1); }).join(' '); }

class CustomRangeCalendar extends StatefulWidget {
  final DateTime? initialStart; final DateTime? initialEnd; final Function(DateTime?, DateTime?) onChanged;
  const CustomRangeCalendar({super.key, this.initialStart, this.initialEnd, required this.onChanged});
  @override State<CustomRangeCalendar> createState() => _CustomRangeCalendarState();
}

class _CustomRangeCalendarState extends State<CustomRangeCalendar> {
  late DateTime _focusedMonth; DateTime? _start; DateTime? _end; final List<String> _weekdays = ['S', 'M', 'T', 'W', 'T', 'F', 'S'];
  @override void initState() { super.initState(); _start = widget.initialStart; _end = widget.initialEnd; _focusedMonth = _start ?? DateTime.now(); _focusedMonth = DateTime(_focusedMonth.year, _focusedMonth.month, 1); }
  void _handleTap(DateTime date) { setState(() { if (_start != null && _end != null) { _start = date; _end = null; } else if (_start != null && _end == null) { if (date.isBefore(_start!)) { _end = _start; _start = date; } else if (DateUtils.isSameDay(date, _start)) { _end = null; } else { _end = date; } } else { _start = date; _end = null; } }); widget.onChanged(_start, _end); }
  @override Widget build(BuildContext context) {
    int daysInMonth = DateUtils.getDaysInMonth(_focusedMonth.year, _focusedMonth.month); int firstWeekday = DateTime(_focusedMonth.year, _focusedMonth.month, 1).weekday; int offset = firstWeekday % 7;
    return Column(mainAxisSize: MainAxisSize.min, children: [Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [IconButton(icon: const Icon(Icons.chevron_left, color: Colors.black87), onPressed: () => setState(() => _focusedMonth = DateTime(_focusedMonth.year, _focusedMonth.month - 1))), Text(DateFormat('MMMM yyyy').format(_focusedMonth), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, fontFamily: 'Sora')), IconButton(icon: const Icon(Icons.chevron_right, color: Colors.black87), onPressed: () => setState(() => _focusedMonth = DateTime(_focusedMonth.year, _focusedMonth.month + 1)))]), Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: _weekdays.map((day) => Expanded(child: Center(child: Text(day, style: const TextStyle(fontSize: 12, color: Colors.grey, fontWeight: FontWeight.bold, fontFamily: 'Sora'))))).toList()), const SizedBox(height: 8), GridView.builder(shrinkWrap: true, physics: const NeverScrollableScrollPhysics(), itemCount: offset + daysInMonth, gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 7, childAspectRatio: 1.2, mainAxisSpacing: 4), itemBuilder: (context, index) { if (index < offset) return const SizedBox.shrink(); int day = index - offset + 1; DateTime date = DateTime(_focusedMonth.year, _focusedMonth.month, day); bool isStart = _start != null && DateUtils.isSameDay(date, _start); bool isEnd = _end != null && DateUtils.isSameDay(date, _end); bool isBetween = _start != null && _end != null && date.isAfter(_start!) && date.isBefore(_end!); BoxDecoration bgDecoration = const BoxDecoration(); if (isBetween) { bgDecoration = BoxDecoration(color: const Color(0xFFFFD600).withOpacity(0.3)); } else if (isStart && _end != null && !_start!.isAtSameMomentAs(_end!)) { bgDecoration = BoxDecoration(color: const Color(0xFFFFD600).withOpacity(0.3), borderRadius: const BorderRadius.only(topLeft: Radius.circular(30), bottomLeft: Radius.circular(30))); } else if (isEnd && _start != null && !_start!.isAtSameMomentAs(_end!)) { bgDecoration = BoxDecoration(color: const Color(0xFFFFD600).withOpacity(0.3), borderRadius: const BorderRadius.only(topRight: Radius.circular(30), bottomRight: Radius.circular(30))); } return GestureDetector(
        onTap: () => _handleTap(date),
        child: Container(
            decoration: bgDecoration,
            child: Center(
                child: Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(shape: BoxShape.circle, color: (isStart || isEnd) ? const Color(0xFFFFD600) : Colors.transparent),
                    child: Center(child: Text(day.toString(), style: TextStyle(fontWeight: (isStart || isEnd) ? FontWeight.bold : FontWeight.normal, color: (isStart || isEnd) ? Colors.black : Colors.black87, fontFamily: 'Sora', fontSize: 13)))
                )
            )
        )
    );
    }
    )]);
  }
}

// ==========================================
// SHIMMER WIDGET CLASSES RESTORED
// ==========================================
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
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: const Duration(milliseconds: 1500))..repeat();
    _animation = Tween<double>(begin: -1.0, end: 2.0).animate(CurvedAnimation(parent: _controller, curve: Curves.easeInOutSine));
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
        animation: _controller,
        builder: (context, child) {
          return Container(
              width: widget.width,
              height: widget.height,
              decoration: ShapeDecoration(
                  shape: widget.shapeBorder,
                  gradient: LinearGradient(
                      begin: Alignment.centerLeft,
                      end: Alignment.centerRight,
                      stops: [0.0, 0.5 + (_animation.value * 0.5), 1.0],
                      colors: [Colors.grey[300]!, Colors.grey[100]!, Colors.grey[300]!],
                      transform: _SlidingGradientTransform(slidePercent: _animation.value)
                  )
              )
          );
        }
    );
  }
}

class _SlidingGradientTransform extends GradientTransform {
  const _SlidingGradientTransform({required this.slidePercent});
  final double slidePercent;

  @override
  Matrix4? transform(Rect bounds, {TextDirection? textDirection}) {
    return Matrix4.translationValues(bounds.width * slidePercent, 0.0, 0.0);
  }
}