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
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
    systemNavigationBarColor: Colors.transparent,
    systemNavigationBarIconBrightness: Brightness.light,
    systemNavigationBarContrastEnforced: false,
    systemStatusBarContrastEnforced: false,
  ));
  runApp(const KiyamulLeylApp());
}

/// Material'in varsayılan yazı stilindeki satır yüksekliği (1.43) ve harf aralığı (0.25)
/// CSS'teki "normal" ile uyuşmaz; bu sarmalayıcı onları sıfırlar.
class PlainText extends StatelessWidget {
  final Widget child;
  final double? height;
  const PlainText({super.key, required this.child, this.height});
  @override
  Widget build(BuildContext context) => DefaultTextStyle(
        style: TextStyle(
          fontFamily: 'serif',
          fontFamilyFallback: const ['Noto Serif', 'Times New Roman'],
          fontSize: 16,
          color: Colors.white,
          height: height,
          letterSpacing: 0,
        ),
        child: child,
      );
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
      // Tasarım px değerleriyle çizildiği için telefonun yazı boyutu ayarı uygulanmaz.
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.noScaling),
        child: child!,
      ),
      home: const HomePage(),
    );
  }
}
