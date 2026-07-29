import 'package:flutter/material.dart';

import 'screens/map_screen.dart';

void main() {
  runApp(const GpxNavApp());
}

class GpxNavApp extends StatelessWidget {
  const GpxNavApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'GPX Nav',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorSchemeSeed: Colors.blue,
        useMaterial3: true,
      ),
      home: const MapScreen(),
    );
  }
}
