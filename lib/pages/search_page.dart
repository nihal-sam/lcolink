import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class SearchPage extends StatefulWidget {
  const SearchPage({super.key});

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final GlobalKey<ScaffoldState> _searchScaffoldKey = GlobalKey<ScaffoldState>();
  final FocusNode _searchFocusNode = FocusNode();

  // --- 4 FILTER STATE VARIABLES ---
  String? _filterArea;
  String? _filterStatus;
  String? _filterPackage;
  String? _filterType;

  @override
  void initState() {
    super.initState();
    SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.dark,
    ));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // 1. Listen to the page transition (Hero animation)
    ModalRoute.of(context)?.animation?.addStatusListener(_onRouteAnimation);
  }

  @override
  void dispose() {
    _searchFocusNode.dispose();
    super.dispose();
  }

  // --- AUTO-OPEN & AUTO-FOCUS LOGIC ---
  void _onRouteAnimation(AnimationStatus status) {
    if (status == AnimationStatus.completed) {
      // Remove listener so it doesn't fire again
      ModalRoute.of(context)?.animation?.removeStatusListener(_onRouteAnimation);

      // 2. Open the Drawer smoothly the moment the page transition finishes
      _searchScaffoldKey.currentState?.openDrawer();

      // 3. Wait for the Drawer to finish sliding open (~300ms), then focus the cursor
      Future.delayed(const Duration(milliseconds: 350), () {
        if (mounted) {
          FocusScope.of(context).requestFocus(_searchFocusNode);
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      key: _searchScaffoldKey,
      backgroundColor: const Color(0xFFFFF0A1),

      // --- APP BAR ---
      appBar: AppBar(
        backgroundColor: const Color(0xFFFFD600),
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new, color: Colors.white),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text(
          "Advanced Search",
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontFamily: 'Sora'),
        ),
      ),

      // --- LEFT-TO-RIGHT DRAWER WITH SEARCH & FILTERS ---
      drawer: Drawer(
        width: MediaQuery.of(context).size.width * 0.85, // Made slightly wider to fit search bar nicely
        backgroundColor: Colors.white,
        shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.only(topRight: Radius.circular(20), bottomRight: Radius.circular(20))
        ),
        child: Column(
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(20, 60, 20, 20),
              color: const Color(0xFFFFD600),
              child: const Row(
                children: [
                  Icon(Icons.search, color: Colors.white, size: 28),
                  SizedBox(width: 10),
                  Text("Search & Filter", style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: Colors.white, fontFamily: 'Sora')),
                ],
              ),
            ),

            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  // --- SEARCH BAR (Moved Inside Drawer) ---
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 2),
                    decoration: BoxDecoration(
                        color: Colors.grey.shade100,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Colors.grey.shade300)
                    ),
                    child: TextField(
                      focusNode: _searchFocusNode, // Connects to our auto-focus logic
                      style: const TextStyle(fontFamily: 'Sora', fontSize: 15),
                      decoration: const InputDecoration(
                        border: InputBorder.none,
                        hintText: "Search name, ID, mobile...",
                        icon: Icon(Icons.search, color: Colors.grey),
                      ),
                    ),
                  ),

                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 20),
                    child: Divider(height: 1),
                  ),

                  // --- FILTERS ---
                  _buildDropdown("Select Area", ["All", "North Zone", "South Zone", "East Zone"], _filterArea, (val) => setState(() => _filterArea = val)),
                  const SizedBox(height: 20),

                  _buildDropdown("Select Status", ["All", "Active", "Inactive", "Pending"], _filterStatus, (val) => setState(() => _filterStatus = val)),
                  const SizedBox(height: 20),

                  _buildDropdown("Select Package", ["All", "Basic", "Standard", "Premium"], _filterPackage, (val) => setState(() => _filterPackage = val)),
                  const SizedBox(height: 20),

                  _buildDropdown("Connection Type", ["All", "Prepaid", "Postpaid", "Corporate"], _filterType, (val) => setState(() => _filterType = val)),
                ],
              ),
            ),

            Padding(
              padding: const EdgeInsets.all(20),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () {
                        setState(() {
                          _filterArea = null;
                          _filterStatus = null;
                          _filterPackage = null;
                          _filterType = null;
                        });
                        Navigator.pop(context);
                      },
                      style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 15),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))
                      ),
                      child: const Text("Reset", style: TextStyle(color: Colors.black, fontFamily: 'Sora', fontWeight: FontWeight.bold)),
                    ),
                  ),
                  const SizedBox(width: 15),
                  Expanded(
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFFFFD600),
                          padding: const EdgeInsets.symmetric(vertical: 15),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))
                      ),
                      onPressed: () => Navigator.pop(context),
                      child: const Text("Search", style: TextStyle(color: Colors.black, fontFamily: 'Sora', fontWeight: FontWeight.bold)),
                    ),
                  ),
                ],
              ),
            )
          ],
        ),
      ),

      // --- BODY ---
      body: const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.manage_search, size: 60, color: Colors.grey),
            SizedBox(height: 15),
            Text("Tap the search icon to begin.", style: TextStyle(color: Colors.grey, fontFamily: 'Sora', fontSize: 16)),
          ],
        ),
      ),

      // --- HERO ANIMATED FLOATING BUTTON ---
      floatingActionButton: FloatingActionButton(
        heroTag: 'search_fab_hero',
        backgroundColor: const Color(0xFF007AFF),
        elevation: 4.0,
        shape: const CircleBorder(),
        onPressed: () {
          // Re-open drawer manually if user closed it
          _searchScaffoldKey.currentState?.openDrawer();

          // Re-focus after it opens
          Future.delayed(const Duration(milliseconds: 350), () {
            if (mounted) FocusScope.of(context).requestFocus(_searchFocusNode);
          });
        },
        // Icon stays as Search, exactly matching Dashboard
        child: const Icon(Icons.search, color: Colors.white, size: 30),
      ),
    );
  }

  Widget _buildDropdown(String hint, List<String> items, String? value, Function(String?) onChanged) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(hint, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, fontFamily: 'Sora', color: Colors.black54)),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          value: value,
          icon: const Icon(Icons.keyboard_arrow_down, color: Colors.grey),
          decoration: InputDecoration(
            filled: true,
            fillColor: Colors.grey.shade100,
            contentPadding: const EdgeInsets.symmetric(horizontal: 15, vertical: 15),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
          ),
          items: items.map((i) => DropdownMenuItem(value: i, child: Text(i, style: const TextStyle(fontFamily: 'Sora', fontSize: 14)))).toList(),
          onChanged: onChanged,
        ),
      ],
    );
  }
}