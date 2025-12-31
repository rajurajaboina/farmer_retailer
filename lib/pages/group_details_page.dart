//group_details_page.dart
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

class GroupDetailsPage extends StatelessWidget {
  final String groupId;
  const GroupDetailsPage({Key? key, required this.groupId}) : super(key: key);

  /// ✅ Calculate total quantity (members + admin crop)
  Future<double> _calculateCurrentQuantity() async {
    double total = 0.0;

    // 1️⃣ Members contribution
    final membersSnap = await FirebaseFirestore.instance
        .collection('groups')
        .doc(groupId)
        .collection('members')
        .get();

    for (var doc in membersSnap.docs) {
      final data = doc.data();
      final q = data['contributionQty'];
      total += (q is num) ? q.toDouble() : double.tryParse('$q') ?? 0.0;
    }

    // 2️⃣ Admin crop contribution
    final groupDoc = await FirebaseFirestore.instance
        .collection('groups')
        .doc(groupId)
        .get();
    if (groupDoc.exists) {
      final groupData = groupDoc.data() ?? {};
      final adminCropId = groupData['cropId'];
      if (adminCropId != null && adminCropId.toString().isNotEmpty) {
        final adminCropDoc = await FirebaseFirestore.instance
            .collection('crops')
            .doc(adminCropId)
            .get();
        if (adminCropDoc.exists) {
          final cropData = adminCropDoc.data() ?? {};
          final adminQty =
              double.tryParse(cropData['quantity']?.toString() ?? '0') ?? 0.0;
          total += adminQty;
        }
      }
    }
    return total;
  }

  @override
  Widget build(BuildContext context) {
    final groupRef = FirebaseFirestore.instance
        .collection('groups')
        .doc(groupId);

    return Scaffold(
      backgroundColor: Colors.green.shade50,
      appBar: AppBar(
        title: const Text("Group Details"),
        backgroundColor: Colors.green.shade700,
      ),
      body: FutureBuilder<DocumentSnapshot>(
        future: groupRef.get(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (!snapshot.hasData || !snapshot.data!.exists) {
            return const Center(child: Text("Group not found"));
          }

          final group = snapshot.data!.data() as Map<String, dynamic>;
          final groupName = group['groupName'] ?? 'Unnamed';
          final cropName = group['cropName'] ?? '';
          final minPrice = (group['minPriceExpected'] ?? 0).toString();
          final createdOn = (group['createdOn'] as Timestamp?)?.toDate();
          final adminId = group['creatorUid'];

          return Padding(
            padding: const EdgeInsets.all(16),
            child: ListView(
              children: [
                Text(
                  groupName,
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                    color: Colors.green,
                  ),
                ),
                const SizedBox(height: 8),
                Text("Crop: $cropName"),

                // ✅ Current Quantity
                FutureBuilder<double>(
                  future: _calculateCurrentQuantity(),
                  builder: (context, qtySnap) {
                    if (!qtySnap.hasData) {
                      return const Padding(
                        padding: EdgeInsets.only(top: 8.0),
                        child: LinearProgressIndicator(),
                      );
                    }
                    return Text(
                      "Current Quantity: ${qtySnap.data!.toStringAsFixed(2)} kg",
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: Colors.brown,
                      ),
                    );
                  },
                ),
                Text("Min Price: ₹$minPrice/kg"),
                if (createdOn != null)
                  Text("Created On: ${createdOn.toLocal()}"),
                const Divider(height: 30),

                // 🧑‍🌾 Admin Info (Structured)
                FutureBuilder<DocumentSnapshot>(
                  future: FirebaseFirestore.instance
                      .collection('users')
                      .doc(adminId)
                      .get(),
                  builder: (context, adminSnap) {
                    if (!adminSnap.hasData) {
                      return const SizedBox();
                    }

                    final adminData =
                        adminSnap.data!.data() as Map<String, dynamic>? ?? {};
                    final name = adminData['name'] ?? 'Unknown';
                    final phone = adminData['phone'] ?? 'N/A';
                    final legacyAddress = adminData['address'] ?? '';

                    return FutureBuilder<DocumentSnapshot>(
                      future: FirebaseFirestore.instance
                          .collection('groups')
                          .doc(groupId)
                          .get(),
                      builder: (context, groupSnap) {
                        if (!groupSnap.hasData) {
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                "Admin Details",
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              Text("Name: $name"),
                              Text("Phone: $phone"),
                              Text("Address: $legacyAddress"),
                            ],
                          );
                        }

                        final groupData =
                            groupSnap.data!.data() as Map<String, dynamic>? ??
                            {};
                        final adminCropId = groupData['cropId'];

                        if (adminCropId == null ||
                            adminCropId.toString().isEmpty) {
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                "Admin Details",
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              Text("Name: $name"),
                              Text("Phone: $phone"),
                              Text("Address: $legacyAddress"),
                            ],
                          );
                        }

                        // Fetch admin crop to get structured location
                        return FutureBuilder<DocumentSnapshot>(
                          future: FirebaseFirestore.instance
                              .collection('crops')
                              .doc(adminCropId)
                              .get(),
                          builder: (context, cropSnap) {
                            final cropData =
                                cropSnap.data?.data()
                                    as Map<String, dynamic>? ??
                                {};
                            final village = cropData['village'] ?? '';
                            final district = cropData['district'] ?? '';
                            final state = cropData['state'] ?? '';
                            String structuredAddress = '';
                            if (village.isNotEmpty ||
                                district.isNotEmpty ||
                                state.isNotEmpty) {
                              structuredAddress =
                                  "${village.isNotEmpty ? '$village, ' : ''}"
                                  "${district.isNotEmpty ? '$district, ' : ''}"
                                  "${state.isNotEmpty ? state : ''}";
                            }

                            final displayAddress = structuredAddress.isNotEmpty
                                ? structuredAddress
                                : (legacyAddress.isNotEmpty
                                      ? legacyAddress
                                      : 'Address not available');

                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  "Admin Details",
                                  style: TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                Text("Name: $name"),
                                Text("Phone: $phone"),
                                Text("Address: $displayAddress"),
                              ],
                            );
                          },
                        );
                      },
                    );
                  },
                ),

                const Divider(height: 30),

                const Text(
                  "Members",
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 10),

                StreamBuilder<QuerySnapshot>(
                  stream: groupRef.collection('members').snapshots(),
                  builder: (context, membersSnap) {
                    if (!membersSnap.hasData) {
                      return const Center(child: CircularProgressIndicator());
                    }

                    final members = membersSnap.data!.docs;
                    if (members.isEmpty) {
                      return const Text("No members yet.");
                    }

                    return Column(
                      children: members.map((m) {
                        final data = m.data() as Map<String, dynamic>? ?? {};
                        final village = data['village'] ?? '';
                        final district = data['district'] ?? '';
                        final state = data['state'] ?? '';
                        String memberAddress = '';
                        if (village.isNotEmpty ||
                            district.isNotEmpty ||
                            state.isNotEmpty) {
                          memberAddress =
                              "${village.isNotEmpty ? '$village, ' : ''}"
                              "${district.isNotEmpty ? '$district, ' : ''}"
                              "${state.isNotEmpty ? state : ''}";
                        }

                        return Card(
                          margin: const EdgeInsets.symmetric(vertical: 6),
                          color: Colors.white,
                          child: ListTile(
                            leading: const Icon(
                              Icons.person,
                              color: Colors.green,
                            ),
                            title: Text(data['name'] ?? 'Farmer'),
                            subtitle: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text("Qty: ${data['contributionQty']} kg"),
                                if (data['phone'] != null)
                                  Text("📞 ${data['phone']}"),
                                if (memberAddress.isNotEmpty)
                                  Text("📍 $memberAddress"),
                              ],
                            ),
                          ),
                        );
                      }).toList(),
                    );
                  },
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
