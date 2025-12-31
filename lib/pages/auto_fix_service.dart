//auto_fix_service.dart
import 'package:cloud_firestore/cloud_firestore.dart';

class AutoFixService {
  static Future<void> runAutoFix() async {
    print("🔧 AutoFix Started...");

    await _fixGroups();
    await _fixCrops();

    print("✅ AutoFix Completed.");
  }

  // -------------------------------------------------------------
  // FIX 1: Add orderPlaced = true to previously ordered groups
  // -------------------------------------------------------------
  static Future<void> _fixGroups() async {
    final orders = await FirebaseFirestore.instance.collection('orders').get();

    for (var doc in orders.docs) {
      final data = doc.data();
      final groupId = data['groupId'];

      if (groupId != null && groupId.toString().isNotEmpty) {
        await FirebaseFirestore.instance
            .collection('groups')
            .doc(groupId)
            .update({'orderPlaced': true});
      }
    }
  }

  // ----------------------------------------------------------------
  // FIX 2: Mark crops as grouped if they were included in past orders
  // ----------------------------------------------------------------
  static Future<void> _fixCrops() async {
    final orders = await FirebaseFirestore.instance.collection('orders').get();

    for (var doc in orders.docs) {
      final data = doc.data();
      final cropId = data['cropId'];

      if (cropId != null && cropId.toString().isNotEmpty) {
        await FirebaseFirestore.instance.collection('crops').doc(cropId).update(
          {'grouped': true},
        );
      }
    }
  }
}
