import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'home_page.dart';

const bg1 = Color(0xFF1C2A56);
const bg2 = Color(0xFF2A4180);
const bg3 = Color(0xFF35509A);
const bg4 = Color(0xFF24356E);

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: bg1,
    statusBarIconBrightness: Brightness.light,
    systemNavigationBarColor: bg1,
    systemNavigationBarIconBrightness: Brightness.light,
  ));
  runApp(const KiyamulLeylApp());
}

class KiyamulLeylApp extends StatelessWidget {
  const KiyamulLeylApp({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: "Kıyâmü'l-Leyl",
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: bg1,
        fontFamily: 'serif',
        fontFamilyFallback: const ['Noto Serif', 'Times New Roman'],
        useMaterial3: true,
      ),
      home: const HomePage(),
    );
  }
}
