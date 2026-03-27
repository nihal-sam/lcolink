import 'dart:async';
import 'dart:convert';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart' hide TextDirection;

import 'customer_list_page.dart';
import 'transaction_details_page.dart';
import 'app_data.dart';
import 'login_page.dart';
import 'customer_detail_page.dart';

class DashboardPage extends StatefulWidget {
  const DashboardPage({super.key});

  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  late ScrollController _scrollController;

  // --- HEADER CONFIG ---
  final double _maxHeaderHeight = 180.0;
  final double _minHeaderHeight = 80.0;
  final double _curveInset = 40.0;

  int _selectedIndex = 0;
  final Color _iconColor = const Color(0xFFFFD600);

  // Data
  Map<String, dynamic> _homeData = {};
  List<dynamic> _collectionBooks = [];
  List<dynamic> _complaintBooks = [];
  List<dynamic> _transactions = [];
  String? _nextPageUrl;
  String _greetingText = "Good Afternoon, User! Welcome to our LCOLink.";

  bool _isInitialLoading = true;
  bool _isLoadingMore = false;
  bool _hasError = false;

  // --- SEARCH STATE VARIABLES ---
  bool _isSearchExpanded = false;
  bool _isSearchClosing = false;
  final TextEditingController _instantSearchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  Timer? _searchDebounce;
  List<dynamic> _searchResults = [];
  bool _isInstantSearching = false;

  @override
  void initState() {
    super.initState();
    SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.dark,
    ));

    _scrollController = ScrollController();
    _scrollController.addListener(_scrollListener);
    _loadAllData();
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _instantSearchController.dispose();
    _searchFocusNode.dispose();
    _scrollController.removeListener(_scrollListener);
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollListener() {
    if (_scrollController.position.pixels >= _scrollController.position.maxScrollExtent - 500 &&
        !_isLoadingMore && !_isInitialLoading && _nextPageUrl != null) {
      _fetchMoreTransactions();
    }
  }

  Future<void> _loadAllData() async {
    setState(() { _isInitialLoading = true; _hasError = false; });
    await AppData().loadData();
    if (AppData().authToken.isEmpty) { _handleSessionExpired("Auth Missing"); return; }
    try {
      await Future.wait([_fetchHomeData(), _fetchTransactionsInitial()]);
      if (mounted) setState(() => _isInitialLoading = false);
    } catch (e) {
      if (mounted) setState(() { _isInitialLoading = false; _hasError = true; });
    }
  }

  Future<void> _fetchHomeData() async {
    final url = Uri.parse("https://beta.lcolink.in/api/homedata");
    try {
      final response = await http.get(url, headers: _getHeaders());
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data['error'] == false) {
          if (mounted) {
            setState(() {
              _homeData = data['data'] ?? {};
              String rawGreeting = data['data']['greetings'] ?? "";
              if (rawGreeting.isNotEmpty) _greetingText = rawGreeting;
              _collectionBooks = data['data']['collection_books'] ?? [];
              _complaintBooks = data['data']['complaint_books'] ?? [];
            });
          }
        }
      }
    } catch (e) { print("Home Data Error: $e"); }
  }

  Future<void> _fetchTransactionsInitial() async {
    final url = Uri.parse("https://beta.lcolink.in/api/home_recent");
    final response = await http.get(url, headers: _getHeaders());
    if (response.statusCode == 200) {
      final data = jsonDecode(response.body);
      if (data['error'] == false) {
        if (mounted) {
          setState(() {
            _transactions = data['data'] ?? [];
            _nextPageUrl = data['next_url'];
          });
        }
      }
    } else if (response.statusCode == 401) {
      _handleSessionExpired("Session Expired");
    }
  }

  Future<void> _fetchMoreTransactions() async {
    if (_nextPageUrl == null) return;
    setState(() => _isLoadingMore = true);

    await Future.delayed(const Duration(milliseconds: 800));

    String urlStr = _nextPageUrl!;
    if (!urlStr.startsWith("http")) {
      urlStr = "https://beta.lcolink.in" + (urlStr.startsWith("/") ? "" : "/") + urlStr;
    }
    try {
      final response = await http.get(Uri.parse(urlStr), headers: _getHeaders());
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data['error'] == false) {
          if (mounted) {
            setState(() {
              List<dynamic> newItems = data['data'] ?? [];
              _transactions.addAll(newItems);
              _nextPageUrl = data['next_url'];
              _isLoadingMore = false;
            });
          }
        }
      } else {
        setState(() => _isLoadingMore = false);
      }
    } catch (e) {
      setState(() => _isLoadingMore = false);
    }
  }

  Map<String, String> _getHeaders() {
    return {
      "Content-Type": "application/json",
      "Accept": "application/json",
      "token": AppData().authToken,
    };
  }

  String _formatDate(String dateStr) {
    try {
      DateTime date = DateTime.parse(dateStr);
      return DateFormat('MMM dd, yyyy • hh:mm a').format(date);
    } catch (e) { return dateStr; }
  }

  Future<void> _handleSessionExpired(String msg) async {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg), backgroundColor: Colors.red));
    await AppData().logout();
    Navigator.pushAndRemoveUntil(context, MaterialPageRoute(builder: (c) => const LoginPage()), (r) => false);
  }

  Future<void> _handleLogout() async {
    await AppData().logout();
    Navigator.pushAndRemoveUntil(context, MaterialPageRoute(builder: (c) => const LoginPage()), (r) => false);
  }

  void _openAddressBook({bool autoOpenSearch = false, String? bookFilter}) {
    Navigator.push(context, MaterialPageRoute(builder: (context) => CustomerListPage(bookFilter: bookFilter)));
  }

  void _showGreetingModal() {
    showDialog(
      context: context,
      builder: (c) => Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 20),
              decoration: const BoxDecoration(color: Color(0xFFFFD600), borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
              child: const Row(children: [Icon(Icons.waving_hand_rounded, color: Colors.white, size: 28), SizedBox(width: 15), Text("Welcome!", style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Colors.white, fontFamily: 'Sora'))]),
            ),
            Padding(
              padding: const EdgeInsets.all(25),
              child: Column(children: [
                const Icon(Icons.account_circle, size: 50, color: Colors.grey),
                const SizedBox(height: 15),
                Text(AppData().userName, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, fontFamily: 'Sora')),
                const SizedBox(height: 10),
                Text(_greetingText, textAlign: TextAlign.center, style: const TextStyle(fontSize: 14, color: Colors.black54, fontFamily: 'Sora', height: 1.5)),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
              child: SizedBox(width: double.infinity, child: ElevatedButton(onPressed: () => Navigator.pop(context), style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFFFD600), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)), padding: const EdgeInsets.symmetric(vertical: 12)), child: const Text("Have a great day!", style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold)))),
            )
          ],
        ),
      ),
    );
  }

  void _showCollectionModal() {
    showDialog(
        context: context,
        builder: (c) => Dialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text("Select Book", style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, fontFamily: 'Sora')),
                const SizedBox(height: 15),
                if (_collectionBooks.isEmpty)
                  const Padding(padding: EdgeInsets.all(20.0), child: Text("No Books Available", style: TextStyle(color: Colors.grey)))
                else
                  SizedBox(
                    height: 300,
                    child: ListView.separated(
                        shrinkWrap: true, itemCount: _collectionBooks.length, separatorBuilder: (c, i) => const Divider(),
                        itemBuilder: (ctx, i) {
                          final item = _collectionBooks[i];
                          String bookName = item['name'] ?? "";
                          return ListTile(
                            leading: const Icon(Icons.menu_book, color: Colors.deepPurple),
                            title: Text(bookName, style: const TextStyle(fontWeight: FontWeight.bold, fontFamily: 'Sora')),
                            subtitle: Text("Due: ${item['due_users']} | Total: ${item['total_users']}", style: const TextStyle(fontFamily: 'Sora', fontSize: 12)),
                            onTap: () { Navigator.pop(context); _openAddressBook(bookFilter: bookName); },
                          );
                        }
                    ),
                  ),
                const SizedBox(height: 10),
                TextButton(onPressed: () => Navigator.pop(context), child: const Text("Close", style: TextStyle(color: Colors.black)))
              ],
            ),
          ),
        )
    );
  }

  void _showComplaintModal() {
    showDialog(
        context: context,
        builder: (c) => Dialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
            child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text("Complaint Books", style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, fontFamily: 'Sora')),
                      const SizedBox(height: 15),
                      if (_complaintBooks.isEmpty)
                        const Padding(padding: EdgeInsets.all(20.0), child: Text("No Data Available", style: TextStyle(color: Colors.grey)))
                      else
                        SizedBox(
                          height: 300,
                          child: ListView.separated(
                              shrinkWrap: true, itemCount: _complaintBooks.length, separatorBuilder: (c, i) => const Divider(),
                              itemBuilder: (ctx, i) {
                                final item = _complaintBooks[i];
                                return ListTile(
                                    leading: const Icon(Icons.report_problem, color: Colors.redAccent),
                                    title: Text(item['name'] ?? item['book'] ?? "Unknown", style: const TextStyle(fontWeight: FontWeight.bold, fontFamily: 'Sora')),
                                    trailing: Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4), decoration: BoxDecoration(color: Colors.redAccent.withOpacity(0.1), borderRadius: BorderRadius.circular(8)), child: Text("${item['complaints'] ?? 0}", style: const TextStyle(color: Colors.redAccent, fontWeight: FontWeight.bold)))
                                );
                              }
                          ),
                        ),
                      const SizedBox(height: 10),
                      TextButton(onPressed: () => Navigator.pop(context), child: const Text("Close", style: TextStyle(color: Colors.black)))
                    ]
                )
            )
        )
    );
  }

  Future<void> _fetchFullCustomerAndNavigate(Map<String, dynamic> searchItem, String code, String name) async {
    FocusScope.of(context).unfocus();
    setState(() => _isInstantSearching = true);

    try {
      final url = Uri.parse("https://beta.lcolink.in/api/customer/list?search=$code");
      final response = await http.get(url, headers: _getHeaders());

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data['error'] == false) {

          Map<String, dynamic> fullCustomerData = searchItem;

          if (data['data'] is List && data['data'].isNotEmpty) {
            try {
              fullCustomerData = data['data'].firstWhere((c) => c['id'] == searchItem['id']);
            } catch (e) {
              fullCustomerData = data['data'][0];
            }
          } else if (data['data'] is Map) {
            fullCustomerData = data['data'];
          }

          if (mounted) {
            setState(() {
              _isInstantSearching = false;
              _isSearchExpanded = false;
            });
            Navigator.push(context, MaterialPageRoute(builder: (_) => CustomerDetailPage(customerData: fullCustomerData)));
            return;
          }
        }
      }
    } catch (e) {
      print("Error fetching from list API: $e");
    }

    if (mounted) {
      setState(() {
        _isInstantSearching = false;
        _isSearchExpanded = false;
      });

      Map<String, dynamic> fallbackData = {
        'id': searchItem['id'],
        'code': code,
        'name': name,
        'mobile': searchItem['mobile'] ?? 'N/A',
        'accounts': searchItem['accounts'] ?? []
      };
      Navigator.push(context, MaterialPageRoute(builder: (_) => CustomerDetailPage(customerData: fallbackData)));
    }
  }

  Future<void> _closeSearchPanel() async {
    if (!_isSearchExpanded || _isSearchClosing) return;

    FocusScope.of(context).unfocus();

    setState(() {
      _isSearchClosing = true;
      _isSearchExpanded = false;
    });

    await Future.delayed(const Duration(milliseconds: 400));

    if (mounted) {
      setState(() {
        _isSearchClosing = false;
        _instantSearchController.clear();
        _searchResults.clear();
      });
    }
  }

  void _onSearchChanged(String query) {
    setState(() {});
    if (_searchDebounce?.isActive ?? false) {
      _searchDebounce!.cancel();
    }
    if (query.trim().length >= 2) {
      _searchDebounce = Timer(const Duration(milliseconds: 600), () {
        _fetchSearchResults(query.trim());
      });
    } else {
      setState(() {
        _searchResults = [];
        _isInstantSearching = false;
      });
    }
  }

  Future<void> _fetchSearchResults(String query) async {
    setState(() => _isInstantSearching = true);
    try {
      final url = Uri.parse("https://beta.lcolink.in/api/customer/search?search=$query");
      final response = await http.get(url, headers: _getHeaders());

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data['error'] == false) {
          if (mounted) {
            setState(() {
              _searchResults = data['data'] ?? [];
            });
          }
        }
      }
    } catch (e) {
      print("Search API Error: $e");
    }
    if (mounted) setState(() => _isInstantSearching = false);
  }

  // =========================================================================
  // 👉 REUSABLE HELPER FOR SUBTITLES
  // =========================================================================
  Widget _buildBookSubtitle(String dueStr, String totalStr) {
    return RichText(
      textAlign: TextAlign.center,
      text: TextSpan(
        style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, fontFamily: 'Sora', color: Colors.grey),
        children: [
          TextSpan(text: dueStr, style: const TextStyle(color: Colors.red, fontSize: 15)),
          const TextSpan(text: "  |  ", style: TextStyle(color: Colors.grey, fontSize: 12)),
          TextSpan(text: totalStr, style: const TextStyle(color: Colors.blue, fontSize: 15)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      key: _scaffoldKey,
      backgroundColor: const Color(0xFFFFF0A1),
      resizeToAvoidBottomInset: false,

      drawer: Drawer(
        width: MediaQuery.of(context).size.width * 0.65,
        backgroundColor: Colors.white,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.only(topRight: Radius.circular(25), bottomRight: Radius.circular(25))),
        child: Column(
          children: [
            Container(
                width: double.infinity, padding: const EdgeInsets.fromLTRB(20, 60, 20, 30),
                decoration: const BoxDecoration(color: Color(0xFFFFD600), borderRadius: BorderRadius.only(topRight: Radius.circular(25))),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  CircleAvatar(radius: 30, backgroundColor: Colors.white, child: Text(AppData().userName.isNotEmpty ? AppData().userName[0] : "U", style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold, color: Color(0xFFFFD600)))),
                  const SizedBox(height: 15),
                  Text(AppData().userName, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, fontFamily: 'Sora')),
                  const SizedBox(height: 4),
                  Text(AppData().companyTitle.toUpperCase(), style: const TextStyle(fontSize: 11, color: Colors.black54, fontFamily: 'Sora'))
                ])
            ),
            Expanded(child: ListView(padding: const EdgeInsets.symmetric(vertical: 10), children: [
              _buildDrawerItem(icon: Icons.description, title: "Summary", onTap: (){Navigator.pop(context);}),
              _buildDrawerItem(icon: Icons.person_outline, title: "My Profile", onTap: (){Navigator.pop(context);}),
              _buildDrawerItem(icon: Icons.account_balance_wallet_outlined, title: "Wallet", onTap: (){Navigator.pop(context);}),
              const Divider(color: Colors.grey, height: 20, indent: 20, endIndent: 20),
              _buildDrawerItem(icon: Icons.history, title: "History", onTap: (){Navigator.pop(context);}),
              _buildDrawerItem(icon: Icons.person_add_outlined, title: "New Customer", onTap: (){Navigator.pop(context);}),
              _buildDrawerItem(icon: Icons.report_problem_outlined, title: "Complaints", onTap: (){Navigator.pop(context);}),
              const Divider(color: Colors.grey, height: 20, indent: 20, endIndent: 20),
              _buildDrawerItem(icon: Icons.notifications_none, title: "Notifications", onTap: (){Navigator.pop(context);}),
              _buildDrawerItem(icon: Icons.lock_outline, title: "Change Password", onTap: (){Navigator.pop(context);}),
              const Divider(color: Colors.grey, height: 20, indent: 20, endIndent: 20),
              _buildDrawerItem(icon: Icons.power_settings_new, title: "Logout", onTap: (){Navigator.pop(context); _handleLogout();}, isRed: true)
            ]))
          ],
        ),
      ),

      body: Stack(
        children: [
          // --- THE SCROLLING BODY ---
          RepaintBoundary(
            child: GestureDetector(
              onTap: _closeSearchPanel,
              child: ListView(
                controller: _scrollController,
                padding: EdgeInsets.zero,
                children: [
                  SizedBox(height: _maxHeaderHeight - _curveInset),

                  if (_isInitialLoading)
                    _buildQuickServicesShimmer()
                  else
                    _buildQuickServices(),

                  const SizedBox(height: 30),

                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20.0),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text("Recent Transactions", style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, fontFamily: 'Sora')),
                        if (!_isInitialLoading) Text("${_transactions.length} items", style: const TextStyle(fontSize: 12, color: Colors.grey)),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),

                  if (_isInitialLoading)
                    _buildShimmerList(count: 5)
                  else if (_hasError)
                    _buildErrorState()
                  else
                    ListView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: _transactions.length + (_isLoadingMore ? 1 : 0),
                      padding: EdgeInsets.zero,
                      itemBuilder: (context, index) {
                        if (index < _transactions.length) {
                          return _buildTransactionItem(_transactions[index]);
                        } else {
                          return _buildShimmerItem();
                        }
                      },
                    ),

                  const SizedBox(height: 100),
                ],
              ),
            ),
          ),

          // --- OPTIMIZED GPU-DRIVEN HEADER ---
          AnimatedBuilder(
            animation: _scrollController,
            builder: (context, child) {
              double offset = _scrollController.hasClients ? _scrollController.offset : 0.0;
              if (offset < 0) offset = 0;

              double shrinkRange = _maxHeaderHeight - _minHeaderHeight;
              double progress = (offset / shrinkRange).clamp(0.0, 1.0);
              double currentHeaderHeight = (_maxHeaderHeight - offset).clamp(_minHeaderHeight, _maxHeaderHeight).toDouble();

              double logoTopPos = 50.0 - (45.0 * progress);
              double logoOpacity = (1.0 - (progress * 3.0)).clamp(0.0, 1.0);

              double textBottomPadding = 30.0 - (20.0 * progress);
              String fullTitle = AppData().companyTitle.isNotEmpty ? AppData().companyTitle.toUpperCase() : "COMPANY";
              String displayTitle = fullTitle;

              if (progress > 0.8 && fullTitle.length > 10) {
                displayTitle = "${fullTitle.substring(0, 10)}...";
              }

              return Positioned(
                top: 0, left: 0, right: 0, height: currentHeaderHeight,
                child: ClipPath(
                  clipper: DashboardCurveClipper(progress: progress),
                  child: Container(
                    color: const Color(0xFFFFD600),
                    child: Stack(
                      children: [
                        Positioned(top: logoTopPos, left: 0, right: 0, child: Opacity(opacity: logoOpacity, child: Center(child: SizedBox(width: 70, height: 70, child: Hero(tag: 'companyLogo', child: Image.asset('assets/logo.png', fit: BoxFit.contain)))))),
                        Positioned(
                          left: 20, right: 20, bottom: textBottomPadding,
                          child: SizedBox(
                            height: 38,
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                SizedBox(
                                    width: MediaQuery.of(context).size.width * 0.45,
                                    child: GreetingAnimationWidget(
                                      fullGreeting: _greetingText,
                                      onTap: _showGreetingModal,
                                    )
                                ),
                                Container(
                                  constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.40),
                                  child: Text(
                                      displayTitle,
                                      maxLines: 1,
                                      overflow: TextOverflow.visible,
                                      textAlign: TextAlign.right,
                                      style: const TextStyle(
                                          fontSize: 16,
                                          fontWeight: FontWeight.bold,
                                          color: Colors.white,
                                          fontFamily: 'Sora',
                                          letterSpacing: 1.0
                                      )
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),

          // --- BOTTOM NAV & SEARCH PANEL ---
          Positioned(
            bottom: 0, left: 0, right: 0,
            child: Padding(
              padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
              child: Stack(
                alignment: Alignment.bottomCenter,
                children: [

                  // Bottom Nav Bar sliding animation
                  AnimatedSlide(
                    duration: const Duration(milliseconds: 400),
                    curve: Curves.easeOutCubic,
                    offset: _isSearchExpanded ? const Offset(0, 1.5) : Offset.zero,
                    child: AnimatedOpacity(
                      duration: const Duration(milliseconds: 300),
                      opacity: _isSearchExpanded ? 0.0 : 1.0,
                      child: IgnorePointer(
                        ignoring: _isSearchExpanded,
                        child: _buildBottomNavBar(),
                      ),
                    ),
                  ),

                  // Search Panel sliding animation
                  AnimatedSlide(
                    duration: const Duration(milliseconds: 400),
                    curve: Curves.easeOutCubic,
                    offset: _isSearchExpanded ? Offset.zero : const Offset(0, 1.2),
                    child: AnimatedOpacity(
                      duration: const Duration(milliseconds: 300),
                      opacity: _isSearchExpanded ? 1.0 : 0.0,
                      child: IgnorePointer(
                        ignoring: !_isSearchExpanded,
                        child: _buildSearchPanel(),
                      ),
                    ),
                  ),

                ],
              ),
            ),
          )
        ],
      ),
    );
  }

  Widget _buildSearchPanel() {
    return Container(
      key: const ValueKey('search_panel'),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.15), blurRadius: 20, offset: const Offset(0, -5))],
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
              decoration: const BoxDecoration(
                color: Color(0xFF007AFF),
                borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
              ),
              child: Row(
                children: [
                  TweenAnimationBuilder<double>(
                    tween: Tween<double>(begin: 0.0, end: (_isSearchExpanded && !_isSearchClosing) ? 1.0 : 0.0),
                    duration: const Duration(milliseconds: 400),
                    curve: Curves.easeOutCubic,
                    builder: (context, value, child) {
                      double xOffset = (MediaQuery.of(context).size.width / 2 - 35) * (1 - value);
                      double yOffset = 30.0 * (1 - value);
                      return Transform.translate(
                        offset: Offset(xOffset, yOffset),
                        child: Transform.scale(
                          scale: 1.0 + (0.8 * (1 - value)),
                          child: Container(
                            decoration: BoxDecoration(color: const Color(0xFF007AFF).withOpacity(1 - value), shape: BoxShape.circle),
                            padding: EdgeInsets.all(4 * (1 - value)),
                            child: child,
                          ),
                        ),
                      );
                    },
                    child: const Icon(Icons.search, color: Colors.white, size: 22),
                  ),
                  const SizedBox(width: 8),
                  const Text("Search", style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, fontFamily: 'Sora', color: Colors.white)),
                  const Spacer(),
                  GestureDetector(
                    onTap: _closeSearchPanel,
                    child: const Icon(Icons.logout_rounded, color: Colors.white, size: 26),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 15),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: TextField(
                controller: _instantSearchController,
                focusNode: _searchFocusNode,
                autofocus: false,
                readOnly: !_isSearchExpanded,
                onChanged: _onSearchChanged,
                style: const TextStyle(fontFamily: 'Sora', fontSize: 14, fontWeight: FontWeight.bold),
                decoration: InputDecoration(
                  hintText: "Enter Code or Name...",
                  hintStyle: const TextStyle(fontSize: 13, fontFamily: 'Sora', color: Colors.black38, fontWeight: FontWeight.normal),
                  prefixIcon: null,
                  suffixIcon: _instantSearchController.text.isNotEmpty
                      ? GestureDetector(
                    onTap: () {
                      _instantSearchController.clear();
                      _onSearchChanged('');
                      _searchFocusNode.requestFocus();
                    },
                    child: const Icon(Icons.close, color: Colors.black, size: 20),
                  ) : null,
                  filled: true,
                  fillColor: Colors.grey.shade50,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: Colors.grey.shade300, width: 2.0)),
                  enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: Colors.grey.shade300, width: 2.0)),
                  focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0xFFFFD600), width: 2.0)),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: AnimatedSize(
                  duration: const Duration(milliseconds: 300),
                  curve: Curves.easeOutCubic,
                  alignment: Alignment.topCenter,
                  child: Container(
                    constraints: BoxConstraints(minHeight: 220, maxHeight: MediaQuery.of(context).size.height * 0.35),
                    child: _isInstantSearching
                        ? ListView.separated(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      itemCount: 3,
                      separatorBuilder: (context, index) => const Divider(height: 1, color: Colors.black12),
                      itemBuilder: (context, index) {
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    ShimmerWidget.rectangular(height: 14, width: MediaQuery.of(context).size.width * 0.4),
                                    const SizedBox(height: 8),
                                    const ShimmerWidget.rectangular(height: 11, width: 100),
                                  ],
                                ),
                              ),
                              const ShimmerWidget.circular(width: 24, height: 24),
                            ],
                          ),
                        );
                      },
                    )
                        : _searchResults.isEmpty && _instantSearchController.text.isNotEmpty
                        ? const Center(child: Text("No customers found", style: TextStyle(fontFamily: 'Sora', color: Colors.black54)))
                        : _searchResults.isEmpty && _instantSearchController.text.isEmpty
                        ? Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.person_search_rounded, size: 50, color: Colors.black26),
                          const SizedBox(height: 12),
                          const Text("Type a code or name to begin searching...", style: TextStyle(fontFamily: 'Sora', fontSize: 13, color: Colors.black54)),
                        ],
                      ),
                    )
                        : ListView.separated(
                      shrinkWrap: true,
                      physics: const BouncingScrollPhysics(),
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      itemCount: _searchResults.length,
                      separatorBuilder: (context, index) => const Divider(height: 1, color: Colors.black12),
                      itemBuilder: (context, index) {
                        final item = _searchResults[index];
                        String searchStr = item['search']?.toString() ?? "";
                        List<String> parts = searchStr.split('-');
                        String code = parts.isNotEmpty ? parts[0].trim() : "";
                        String name = parts.length > 1 ? parts.sublist(1).join('-').trim() : "Unknown";

                        return ListTile(
                          contentPadding: const EdgeInsets.symmetric(vertical: 4, horizontal: 8),
                          title: Text(name, style: const TextStyle(fontWeight: FontWeight.bold, fontFamily: 'Sora', fontSize: 14)),
                          subtitle: Padding(
                            padding: const EdgeInsets.only(top: 4.0),
                            child: Text("Code: $code", style: const TextStyle(fontFamily: 'Sora', fontSize: 11, color: Colors.black54, fontWeight: FontWeight.bold)),
                          ),
                          trailing: Container(
                            padding: const EdgeInsets.all(6),
                            decoration: BoxDecoration(color: Colors.white, shape: BoxShape.circle, boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.05), blurRadius: 4)]),
                            child: const Icon(Icons.arrow_forward_ios, size: 12, color: Colors.black54),
                          ),
                          onTap: () {
                            _fetchFullCustomerAndNavigate(item, code, name);
                          },
                        );
                      },
                    ),
                  ),
                )
            ),
            const SizedBox(height: 10),
          ],
        ),
      ),
    );
  }

  // --- REUSABLE WIDGETS ---
  Widget _buildDrawerItem({required IconData icon, required String title, required VoidCallback onTap, bool isRed = false}) {
    return ListTile(leading: Icon(icon, color: isRed ? Colors.red : _iconColor, size: 24), title: Text(title, style: TextStyle(fontFamily: 'Sora', fontWeight: FontWeight.w600, fontSize: 14, color: isRed ? Colors.red : Colors.black87)), onTap: onTap, dense: true, visualDensity: VisualDensity.compact);
  }

  Widget _buildQuickServicesShimmer() {
    return Container(
      width: double.infinity, padding: const EdgeInsets.fromLTRB(20, 60, 20, 10),
      decoration: BoxDecoration(color: Colors.white, borderRadius: const BorderRadius.only(bottomLeft: Radius.circular(20), bottomRight: Radius.circular(20)), boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.05), blurRadius: 10, offset: const Offset(0, -2))]),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const ShimmerWidget.rectangular(height: 20, width: 150),
        const SizedBox(height: 20),
        Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
          _buildQuickShimmerItem(), _buildQuickShimmerItem(), _buildQuickShimmerItem(), _buildQuickShimmerItem(),
        ])
      ]),
    );
  }

  Widget _buildQuickShimmerItem() {
    return const Column(children: [ ShimmerWidget.circular(width: 40, height: 40), SizedBox(height: 8), ShimmerWidget.rectangular(height: 10, width: 50) ]);
  }

  // =========================================================================
  // 👉 UPDATED: FULLY DYNAMIC QUICK SERVICES (Pulls Books 1 & 2 Dynamically)
  // =========================================================================
  Widget _buildQuickServices() {
    List<Widget> quickItems = [];

    // --- SLOT 1: First Book (Or Default) ---
    if (_collectionBooks.isNotEmpty) {
      String bookName1 = _collectionBooks[0]['name'] ?? "Book";
      String dueStr1 = "${_collectionBooks[0]['due_users'] ?? 0}";
      String totalStr1 = "${_collectionBooks[0]['total_users'] ?? 0}";

      quickItems.add(_buildQuickAccessItem(
          Icons.menu_book_rounded,
          bookName1,
          _buildBookSubtitle(dueStr1, totalStr1),
          const Color(0xFF1E88E5), // Blue
              () => _openAddressBook(bookFilter: bookName1)
      ));
    } else {
      quickItems.add(_buildQuickAccessItem(
          Icons.menu_book_rounded,
          "Address Book",
          _buildBookSubtitle("0", "0"),
          const Color(0xFF1E88E5),
              () => _openAddressBook(bookFilter: "Address Book")
      ));
    }

    // --- SLOT 2: Second Book (Or Default) ---
    if (_collectionBooks.length > 1) {
      String bookName2 = _collectionBooks[1]['name'] ?? "Book";
      String dueStr2 = "${_collectionBooks[1]['due_users'] ?? 0}";
      String totalStr2 = "${_collectionBooks[1]['total_users'] ?? 0}";

      quickItems.add(_buildQuickAccessItem(
          Icons.import_contacts_rounded, // Similar but distinct book icon
          bookName2,
          _buildBookSubtitle(dueStr2, totalStr2),
          const Color(0xFF43A047), // Green
              () => _openAddressBook(bookFilter: bookName2)
      ));
    } else {
      quickItems.add(_buildQuickAccessItem(
          Icons.receipt_long_rounded,
          "My Reports",
          null,
          const Color(0xFF43A047),
              () {}
      ));
    }

    // --- SLOT 3: Collection (Static) ---
    quickItems.add(_buildQuickAccessItem(
        Icons.collections_bookmark,
        "Collection",
        null,
        Colors.deepPurple,
        _showCollectionModal
    ));

    // --- SLOT 4: Complaint (Static) ---
    quickItems.add(_buildQuickAccessItem(
        Icons.report_problem,
        "Complaint",
        null,
        Colors.redAccent,
        _showComplaintModal
    ));

    return RepaintBoundary(
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(20, 60, 20, 10),
        decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: const BorderRadius.only(bottomLeft: Radius.circular(20), bottomRight: Radius.circular(20)),
            boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.05), blurRadius: 10, offset: const Offset(0, -2))]
        ),
        child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text("Quick Services", style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, fontFamily: 'Sora')),
              const SizedBox(height: 20),
              Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: quickItems.map((widget) => Expanded(child: widget)).toList()
              )
            ]
        ),
      ),
    );
  }

  Widget _buildQuickAccessItem(IconData icon, String title, Widget? subtitleWidget, Color color, VoidCallback onTap) {
    return GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque, // Ensures the whole column is clickable
        child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.start,
            children: [
              // 👉 1. FIXED HEIGHT TITLE: Forces all 4 icons to align perfectly in a row!
              SizedBox(
                height: 30, // Enough space for 2 lines of text
                child: Center(
                  child: Text(
                      title,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                          fontFamily: 'Sora',
                          color: Colors.black87,
                          height: 1.2
                      )
                  ),
                ),
              ),
              const SizedBox(height: 6),

              // 👉 2. THE ICON
              Icon(icon, color: color, size: 36),
              const SizedBox(height: 8),

              // 👉 3. BOTTOM SPACE FIX: If there is no subtitle, add empty space so heights match!
              subtitleWidget ?? const SizedBox(height: 16),
            ]
        )
    );
  }

  Widget _buildErrorState() { return Center(child: Column(children: [const Icon(Icons.error, size: 40, color: Colors.grey), ElevatedButton(onPressed: _loadAllData, child: const Text("Retry"))])); }

  Widget _buildTransactionItem(Map<String, dynamic> data) {
    String type = data['type'] ?? "Unknown";
    String status = data['status'] ?? "";
    String credit = data['credit'] ?? "0";
    double creditVal = double.tryParse(credit) ?? 0.0;
    String amount = creditVal > 0 ? "+$credit" : "-${data['debit']}";
    Color amtColor = creditVal > 0 ? Colors.green : Colors.red;
    String date = _formatDate(data['created_at'] ?? "");
    String refId = (data['detail'] != null && data['detail']['referid'] != null) ? "Ref: ${data['detail']['referid']}" : "Ref: ${data['id']}";

    return RepaintBoundary(
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.03), blurRadius: 5, offset: const Offset(0, 2))]),
        child: Row(
          children: [
            CircleAvatar(backgroundColor: Colors.blue.shade50, radius: 20, child: Icon(type.toLowerCase() == 'settled' ? Icons.check_circle : Icons.payment, color: Colors.blue, size: 20)),
            const SizedBox(width: 15),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(type.toUpperCase(), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, fontFamily: 'Sora')),
              const SizedBox(height: 4),
              Text(date, style: const TextStyle(fontSize: 10, color: Colors.grey, fontFamily: 'Sora')),
              Text(refId, style: const TextStyle(fontSize: 10, color: Colors.grey, fontFamily: 'Sora')),
            ])),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text(amount, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, fontFamily: 'Sora', color: amtColor)),
              const SizedBox(height: 4),
              Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3), decoration: BoxDecoration(color: Colors.grey.shade100, borderRadius: BorderRadius.circular(4)), child: Text(status, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Colors.black54)))
            ])
          ],
        ),
      ),
    );
  }

  Widget _buildShimmerList({int count = 5}) {
    return Column(children: List.generate(count, (index) => _buildShimmerItem()));
  }

  Widget _buildShimmerItem() {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
      child: const Row(children: [
        ShimmerWidget.circular(width: 40, height: 40),
        SizedBox(width: 15),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [ShimmerWidget.rectangular(height: 12, width: 120), SizedBox(height: 6), ShimmerWidget.rectangular(height: 10, width: 80), SizedBox(height: 4), ShimmerWidget.rectangular(height: 10, width: 60)])),
        ShimmerWidget.rectangular(height: 14, width: 60),
      ]),
    );
  }

  Widget _buildBottomNavBar() {
    return Stack(
      alignment: Alignment.topCenter,
      clipBehavior: Clip.none,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 30),
          child: Container(
            width: double.infinity,
            decoration: BoxDecoration(boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.15), blurRadius: 10, offset: const Offset(0, -5))]),
            child: ClipPath(
              clipper: CustomMenuClipper(),
              child: Container(
                height: 80,
                color: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 40),
                alignment: Alignment.topCenter,
                child: Padding(
                  padding: const EdgeInsets.only(top: 15.0),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      IconButton(
                          icon: Icon(Icons.home_filled, color: _selectedIndex == 0 ? const Color(0xFFFFD600) : Colors.grey, size: 32),
                          onPressed: () => setState(() => _selectedIndex = 0)
                      ),
                      IconButton(
                          icon: Icon(Icons.menu, color: _selectedIndex == 1 ? const Color(0xFFFFD600) : Colors.grey, size: 32),
                          onPressed: () { _scaffoldKey.currentState?.openDrawer(); setState(() => _selectedIndex = 1); }
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),

        Positioned(
          top: 0,
          child: FloatingActionButton(
            heroTag: 'search_fab_hero',
            onPressed: () {
              setState(() {
                _isSearchExpanded = true;
                _isSearchClosing = false;
              });

              Future.delayed(const Duration(milliseconds: 50), () {
                if (mounted) _searchFocusNode.requestFocus();
              });
            },
            backgroundColor: const Color(0xFF007AFF),
            elevation: 4.0,
            shape: const CircleBorder(),
            child: const Icon(Icons.search, color: Colors.white, size: 30),
          ),
        ),
      ],
    );
  }
}

class GreetingAnimationWidget extends StatefulWidget {
  final String fullGreeting;
  final VoidCallback onTap;
  const GreetingAnimationWidget({super.key, required this.fullGreeting, required this.onTap});
  @override State<GreetingAnimationWidget> createState() => _GreetingAnimationWidgetState();
}

class _GreetingAnimationWidgetState extends State<GreetingAnimationWidget> with TickerProviderStateMixin {
  int _state = 0;
  late AnimationController _scrollController;
  late Animation<Offset> _scrollAnimation;
  late AnimationController _waveController;
  late Animation<double> _waveAnimation;
  late AnimationController _nameAppearController;
  late Animation<Offset> _nameSlideAnimation;
  late Animation<double> _nameFadeAnimation;

  @override void initState() {
    super.initState();
    _scrollController = AnimationController(vsync: this, duration: const Duration(seconds: 13));
    _scrollAnimation = Tween<Offset>(begin: const Offset(0.0, 0), end: const Offset(-2.0, 0)).animate(CurvedAnimation(parent: _scrollController, curve: Curves.linear));
    _waveController = AnimationController(vsync: this, duration: const Duration(milliseconds: 800));
    _waveAnimation = Tween<double>(begin: -0.06, end: 0.06).animate(CurvedAnimation(parent: _waveController, curve: Curves.easeInOut));
    _nameAppearController = AnimationController(vsync: this, duration: const Duration(milliseconds: 600));
    _nameSlideAnimation = Tween<Offset>(begin: const Offset(0, 0.4), end: Offset.zero).animate(CurvedAnimation(parent: _nameAppearController, curve: Curves.easeOutBack));
    _nameFadeAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(CurvedAnimation(parent: _nameAppearController, curve: Curves.easeOut));
    _startSequence();
  }

  void _startSequence() async {
    await Future.delayed(const Duration(seconds: 1));
    if(!mounted) return;
    await _scrollController.forward();
    if(!mounted) return;
    await Future.delayed(const Duration(seconds: 1));
    if(!mounted) return;
    setState(() => _state = 2);
    _nameAppearController.forward();
    _waveController.repeat(reverse: true);
  }

  @override void dispose() { _scrollController.dispose(); _waveController.dispose(); _nameAppearController.dispose(); super.dispose(); }

  @override Widget build(BuildContext context) {
    String name = AppData().userName;
    return Stack(
      alignment: Alignment.centerLeft,
      children: [
        AnimatedOpacity(
          duration: const Duration(milliseconds: 300),
          opacity: _state < 2 ? 1.0 : 0.0,
          child: ClipRect(
            child: SlideTransition(
              position: _scrollAnimation,
              child: Text(widget.fullGreeting, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: Colors.white, fontFamily: 'Sora'), softWrap: false, overflow: TextOverflow.visible, maxLines: 1),
            ),
          ),
        ),
        if (_state == 2)
          FadeTransition(
            opacity: _nameFadeAnimation,
            child: SlideTransition(
              position: _nameSlideAnimation,
              child: GestureDetector(
                onTap: widget.onTap,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    RotationTransition(turns: _waveAnimation, alignment: Alignment.bottomCenter, child: Transform.rotate(angle: -0.4, child: const Icon(Icons.waving_hand_rounded, color: Colors.white, size: 24))),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                      decoration: BoxDecoration(color: Colors.white.withOpacity(0.15), borderRadius: BorderRadius.circular(20), border: Border.all(color: Colors.white.withOpacity(0.3), width: 1)),
                      child: Text(name, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Colors.white, fontFamily: 'Sora', letterSpacing: 0.5), maxLines: 1, overflow: TextOverflow.ellipsis),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class ShimmerWidget extends StatefulWidget { final double width; final double height; final ShapeBorder shapeBorder; const ShimmerWidget.rectangular({super.key, this.width = double.infinity, required this.height}) : shapeBorder = const RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(6))); const ShimmerWidget.circular({super.key, required this.width, required this.height}) : shapeBorder = const CircleBorder(); @override State<ShimmerWidget> createState() => _ShimmerWidgetState(); }
class _ShimmerWidgetState extends State<ShimmerWidget> with SingleTickerProviderStateMixin { late AnimationController _controller; late Animation<double> _animation; @override void initState() { super.initState(); _controller = AnimationController(vsync: this, duration: const Duration(milliseconds: 1500))..repeat(); _animation = Tween<double>(begin: -1.0, end: 2.0).animate(CurvedAnimation(parent: _controller, curve: Curves.easeInOutSine)); } @override void dispose() { _controller.dispose(); super.dispose(); } @override Widget build(BuildContext context) { return AnimatedBuilder(animation: _controller, builder: (context, child) { return Container(width: widget.width, height: widget.height, decoration: ShapeDecoration(shape: widget.shapeBorder, gradient: LinearGradient(begin: Alignment.centerLeft, end: Alignment.centerRight, stops: [0.0, 0.5 + (_animation.value * 0.5), 1.0], colors: [Colors.grey[300]!, Colors.grey[100]!, Colors.grey[300]!], transform: _SlidingGradientTransform(slidePercent: _animation.value)))); }); } }
class _SlidingGradientTransform extends GradientTransform { const _SlidingGradientTransform({required this.slidePercent}); final double slidePercent; @override Matrix4? transform(Rect bounds, {TextDirection? textDirection}) { return Matrix4.translationValues(bounds.width * slidePercent, 0.0, 0.0); } }

class DashboardCurveClipper extends CustomClipper<Path> {
  final double progress;
  DashboardCurveClipper({required this.progress});

  @override Path getClip(Size size) {
    var path = Path();
    double curveDepth = 40.0 * (1 - progress);
    if (curveDepth < 0) curveDepth = 0;
    path.lineTo(0, size.height - curveDepth);
    double bump = 20.0 * (1 - progress);
    var controlPoint = Offset(size.width / 2, size.height + bump);
    var endPoint = Offset(size.width, size.height - curveDepth);
    path.quadraticBezierTo(controlPoint.dx, controlPoint.dy, endPoint.dx, endPoint.dy);
    path.lineTo(size.width, 0); path.lineTo(0, 0); path.close();
    return path;
  }
  @override bool shouldReclip(DashboardCurveClipper oldClipper) => oldClipper.progress != progress;
}

class CustomMenuClipper extends CustomClipper<Path> { @override Path getClip(Size size) { final path = Path(); double notchCenter = size.width / 2; double notchRadius = 35.0; path.moveTo(0, 0); path.lineTo(notchCenter - notchRadius, 0); path.arcToPoint(Offset(notchCenter + notchRadius, 0), radius: Radius.circular(notchRadius), clockwise: false); path.lineTo(size.width, 0); path.lineTo(size.width, size.height); path.lineTo(0, size.height); path.close(); return path; } @override bool shouldReclip(CustomClipper<Path> oldClipper) => false; }