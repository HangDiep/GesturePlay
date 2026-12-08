import 'package:flutter/material.dart';
import 'account/app.dart';
import 'account/api_gateway.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(GesturePlayApp(gateway: ApiAccountGateway()));
}
