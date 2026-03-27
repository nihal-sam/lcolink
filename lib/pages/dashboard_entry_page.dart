import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'dashboard_page.dart';

class DashboardEntryPage extends StatefulWidget {
  const DashboardEntryPage({super.key});

  @override
  State<DashboardEntryPage> createState() => _DashboardEntryPageState();
}

class _DashboardEntryPageState extends State<DashboardEntryPage> with SingleTickerProviderStateMixin {
  late AnimationController _controller;

  // Animations
  late Animation<double> _headerHeightAnim;
  late Animation<double> _logoSizeAnim;
  late Animation<double> _logoTopAnim;
  late Animation<double> _contentFadeAnim;

  @override
  void initState() {
    super.initState();
    // 1.5 Seconds for a smooth, visible "reducing" effect
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
    );

    // When animation is done, silently swap to the real Dashboard
    _controller.addStatusListener((status) {
      if (status == AnimationStatus.completed) {
        Navigator.pushReplacement(
          context,
          PageRouteBuilder(
            pageBuilder: (_, __, ___) => const DashboardPage(),
            transitionDuration: Duration.zero,
          ),
        );
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();

    // --- CALCULATE POSITIONS ---
    double screenHeight = MediaQuery.of(context).size.height;

    // START STATE: Full Screen Yellow, Big Logo in Center
    double startHeaderHeight = screenHeight + 300;
    double startLogoSize = 150.0;
    double startLogoTop = (screenHeight / 2) - (startLogoSize / 2);

    // END STATE: Matches Dashboard_Page.dart
    double endHeaderHeight = 210.0;
    double endLogoSize = 70.0;

    // --- UPDATED: Moved UP to 50.0 (Was 70.0) ---
    double endLogoTop = 50.0;

    // --- DEFINE ANIMATIONS ---
    _headerHeightAnim = Tween<double>(begin: startHeaderHeight, end: endHeaderHeight)
        .animate(CurvedAnimation(parent: _controller, curve: Curves.easeInOutCubic));

    _logoSizeAnim = Tween<double>(begin: startLogoSize, end: endLogoSize)
        .animate(CurvedAnimation(parent: _controller, curve: Curves.easeInOutCubic));

    _logoTopAnim = Tween<double>(begin: startLogoTop, end: endLogoTop)
        .animate(CurvedAnimation(parent: _controller, curve: Curves.easeInOutCubic));

    _contentFadeAnim = Tween<double>(begin: 0.0, end: 1.0)
        .animate(CurvedAnimation(parent: _controller, curve: const Interval(0.6, 1.0, curve: Curves.easeIn)));

    // Start immediately
    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.dark,
    ));

    return Scaffold(
      backgroundColor: const Color(0xFFFFF0A1), // Dashboard Cream Background
      body: Stack(
        children: [
          // 1. CONTENT PLACEHOLDER
          FadeTransition(
            opacity: _contentFadeAnim,
            child: Container(color: const Color(0xFFFFF0A1)),
          ),

          // 2. HEADER ANIMATION
          AnimatedBuilder(
            animation: _controller,
            builder: (context, child) {
              return ClipPath(
                clipper: EntryCurveClipper(),
                child: Container(
                  height: _headerHeightAnim.value,
                  width: double.infinity,
                  color: const Color(0xFFFFD600),
                ),
              );
            },
          ),

          // 3. LOGO ANIMATION
          AnimatedBuilder(
            animation: _controller,
            builder: (context, child) {
              return Positioned(
                top: _logoTopAnim.value,
                left: 0,
                right: 0,
                child: Center(
                  child: SizedBox(
                    width: _logoSizeAnim.value,
                    height: _logoSizeAnim.value,
                    child: Hero(
                      tag: 'companyLogo',
                      child: Image.asset('assets/logo.png', fit: BoxFit.contain),
                    ),
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

class EntryCurveClipper extends CustomClipper<Path> {
  @override
  Path getClip(Size size) {
    var path = Path();
    path.lineTo(0, size.height - 50);
    var controlPoint = Offset(size.width / 2, size.height + 20);
    var endPoint = Offset(size.width, size.height - 50);
    path.quadraticBezierTo(controlPoint.dx, controlPoint.dy, endPoint.dx, endPoint.dy);
    path.lineTo(size.width, 0);
    path.lineTo(0, 0);
    path.close();
    return path;
  }
  @override
  bool shouldReclip(CustomClipper<Path> oldClipper) => false;
}