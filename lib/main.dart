import 'package:flutter/material.dart';
import 'pages/logo_page.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized(); // Required for async storage checks
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'LCO Link',
      theme: ThemeData(
        fontFamily: 'Sora',
        useMaterial3: true,
      ),
      home: const LogoPage(), // Always start here
    );
  }
}