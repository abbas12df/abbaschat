import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class GlobalAppConfig {
  final bool maintenanceMode;
  final String maintenanceMessage;
  final bool registrationEnabled;
  final bool messagingEnabled;
  final String minAppVersion;

  const GlobalAppConfig({
    this.maintenanceMode = false,
    this.maintenanceMessage = 'التطبيق قيد الصيانة حالياً، يرجى المحاولة لاحقاً.',
    this.registrationEnabled = true,
    this.messagingEnabled = true,
    this.minAppVersion = '1.0.0',
  });

  factory GlobalAppConfig.fromMap(Map<String, dynamic>? data) {
    if (data == null) return const GlobalAppConfig();
    return GlobalAppConfig(
      maintenanceMode: data['maintenanceMode'] == true,
      maintenanceMessage: (data['maintenanceMessage'] as String?)?.isNotEmpty == true
          ? data['maintenanceMessage'] as String
          : 'التطبيق قيد الصيانة حالياً، يرجى المحاولة لاحقاً.',
      registrationEnabled: data['registrationEnabled'] != false,
      messagingEnabled: data['messagingEnabled'] != false,
      minAppVersion: (data['minAppVersion'] as String?) ?? '1.0.0',
    );
  }
}

final globalAppConfigProvider = StreamProvider<GlobalAppConfig>((ref) {
  return FirebaseFirestore.instance
      .collection('app_config')
      .doc('global')
      .snapshots()
      .map((snap) => GlobalAppConfig.fromMap(snap.data()))
      .handleError((_) => const GlobalAppConfig());
});

class MaintenanceScreen extends StatelessWidget {
  final String message;
  const MaintenanceScreen({super.key, required this.message});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.build_circle_outlined, size: 72, color: Colors.orange),
              const SizedBox(height: 16),
              const Text(
                'وضع الصيانة',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 10),
              Text(
                message,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 15, color: Colors.grey),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

