import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'app_data.dart';
import 'login_verification.dart';
import 'login_page.dart';
import 'dashboard_entry_page.dart';

class LogoPage extends StatefulWidget {
  final Widget? nextScreen;

  const LogoPage({super.key, this.nextScreen});

  @override
  State<LogoPage> createState() => _LogoPageState();
}

class _LogoPageState extends State<LogoPage> with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _heightAnimation;
  late Animation<double> _logoSizeAnimation;
  late Animation<double> _logoTopAnimation;

  Color _backgroundColor = const Color(0xFFFFD600);
  Widget? _targetScreen;

  @override
  void initState() {
    super.initState();

    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
    );

    // Check storage immediately. The decision to animate or not happens inside.
    _checkStorageAndDecide();

    // Only used if the animation actually runs (for Login/Verification flows)
    _controller.addStatusListener((status) {
      if (status == AnimationStatus.completed) {
        Navigator.pushReplacement(
          context,
          PageRouteBuilder(
            pageBuilder: (_, __, ___) => widget.nextScreen ?? _targetScreen ?? const LoginVerification(),
            transitionDuration: Duration.zero,
          ),
        );
      }
    });
  }

  Future<void> _checkStorageAndDecide() async {
    // 1. If manually redirected (e.g., from Verification -> Login), we MUST animate.
    if (widget.nextScreen != null) {
      _targetScreen = widget.nextScreen;
      _startAnimation();
      return;
    }

    // 2. Load Data
    await AppData().loadData();

    // 3. DECISION LOGIC
    if (AppData().authToken.isNotEmpty) {
      // CASE A: User is LOGGED IN.
      // STOP! Do not animate here. The DashboardEntryPage will handle the animation.
      // Navigate immediately with no transition to create a seamless handoff.
      if (mounted) {
        Navigator.pushReplacement(
          context,
          PageRouteBuilder(
            pageBuilder: (_, __, ___) => const DashboardEntryPage(),
            transitionDuration: Duration.zero,
          ),
        );
      }
    } else {
      // CASE B: User is NOT Logged In.
      // We need to animate the logo to the Header position, then show Login/Verify.
      if (AppData().companyCode.isNotEmpty) {
        _targetScreen = LoginPage(companyCode: AppData().companyCode);
      } else {
        _targetScreen = const LoginVerification();
      }
      // Trigger the animation
      _startAnimation();
    }
  }

  void _startAnimation() {
    // Standard delay before animation starts (for splash effect)
    Timer(const Duration(seconds: 1), () {
      if (mounted) {
        setState(() {
          _backgroundColor = const Color(0xFFFFF0A1);
        });
        _controller.forward();
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    double screenHeight = MediaQuery.of(context).size.height;

    // Animations setup (Used only for Login/Verify flows)
    _heightAnimation = Tween<double>(begin: screenHeight + 300.0, end: 210.0)
        .animate(CurvedAnimation(parent: _controller, curve: Curves.easeInOutCubic));

    _logoSizeAnimation = Tween<double>(begin: 150.0, end: 70.0)
        .animate(CurvedAnimation(parent: _controller, curve: Curves.easeInOutCubic));

    double startPos = (screenHeight / 2) - (150 / 2);
    _logoTopAnimation = Tween<double>(begin: startPos, end: 70.0)
        .animate(CurvedAnimation(parent: _controller, curve: Curves.easeInOutCubic));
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
      backgroundColor: _backgroundColor,
      body: Stack(
        children: [
          AnimatedBuilder(
            animation: _controller,
            builder: (context, child) {
              return ClipPath(
                clipper: LogoCurveClipper(),
                child: Container(
                  width: double.infinity,
                  height: _heightAnimation.value,
                  color: const Color(0xFFFFD600),
                ),
              );
            },
          ),
          AnimatedBuilder(
            animation: _controller,
            builder: (context, child) {
              return Positioned(
                top: _logoTopAnimation.value,
                left: 0,
                right: 0,
                child: Center(
                  child: SizedBox(
                    width: _logoSizeAnimation.value,
                    height: _logoSizeAnimation.value,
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

class LogoCurveClipper extends CustomClipper<Path> {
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
  bool shouldReclip(CustomClipper<Path> oldClipper) => true;
}