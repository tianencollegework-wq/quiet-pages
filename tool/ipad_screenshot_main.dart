import 'package:flutter/material.dart';
import 'package:qingjiaowei/app.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    const MaterialApp(debugShowCheckedModeBanner: false, home: AppShell()),
  );
}
