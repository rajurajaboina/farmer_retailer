//orders_page.dart
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

class OrdersPage extends StatefulWidget {
  final String userRole; // "farmer" or "retailer"
  const OrdersPage({Key? key, required this.userRole}) : super(key: key);

  @override
  State<OrdersPage> createState() => _OrdersPageState();
}

class _OrdersPageState extends State<OrdersPage> {
  final _auth = FirebaseAuth.instance;

  Stream<QuerySnapshot<Map<String, dynamic>>> _ordersStream() {
    final uid = _auth.currentUser?.uid;
    if (uid == null) return const Stream.empty();

    final field = widget.userRole == "farmer" ? "farmerId" : "retailerId";
    return FirebaseFirestore.instance
        .collection("orders")
        .where(field, isEqualTo: uid)
        .orderBy("orderedOn", descending: true)
        .snapshots();
  }

  /// ✅ Calculate total group quantity (members + admin crop)
  Future<double> _calculateGroupQuantity(String groupId) async {
    double total = 0.0;

    try {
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

      // 2️⃣ Admin crop quantity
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
    } catch (e) {
      debugPrint("Error calculating group quantity: $e");
    }

    return total;
  }

  // ✅ Fetch correct address depending on user role
  Future<Map<String, dynamic>> _getAddressAndLoc(
    Map<String, dynamic> d,
    bool isGroupOrder,
  ) async {
    try {
      // ------------ Case 1: Farmer Viewing → Show Retailer Address ------------
      if (widget.userRole == "farmer") {
        final village = d['retailerVillage'] ?? "";
        final district = d['retailerDistrict'] ?? "";
        final state = d['retailerState'] ?? "";

        String address = "$village, $district, $state"
            .replaceAll(RegExp(r", ,|,$"), "")
            .trim();

        // ❗ Try fetching retailer lat/lng from addresses collection
        final snap = await FirebaseFirestore.instance
            .collection('users')
            .doc(d['retailerId'])
            .collection('addresses')
            .orderBy('createdOn', descending: true)
            .limit(1)
            .get();

        GeoPoint? loc;
        if (snap.docs.isNotEmpty) {
          final a = snap.docs.first.data();
          if (a['latitude'] != null && a['longitude'] != null) {
            loc = GeoPoint(a['latitude'], a['longitude']);
          }
        }

        return {"address": address, "loc": loc};
      }

      // ------------ Case 2: Retailer Viewing → Show Farmer/Admin Address ------------

      // If GROUP ORDER → must fetch admin crop location
      if (isGroupOrder && d['groupId'] != null) {
        final groupDoc = await FirebaseFirestore.instance
            .collection('groups')
            .doc(d['groupId'])
            .get();

        if (groupDoc.exists) {
          final g = groupDoc.data() ?? {};
          final adminCropId = g['cropId'];

          if (adminCropId != null) {
            final cropDoc = await FirebaseFirestore.instance
                .collection('crops')
                .doc(adminCropId)
                .get();

            if (cropDoc.exists) {
              final crop = cropDoc.data()!;
              final village = crop['village'] ?? "";
              final district = crop['district'] ?? "";
              final state = crop['state'] ?? "";
              final GeoPoint? loc = crop['loc'];

              final address = "$village, $district, $state"
                  .replaceAll(RegExp(r", ,|,$"), "")
                  .trim();

              return {"address": address, "loc": loc};
            }
          }
        }
      }

      // If INDIVIDUAL CROP ORDER → fetch crop location
      if (d['cropId'] != null) {
        final cropDoc = await FirebaseFirestore.instance
            .collection('crops')
            .doc(d['cropId'])
            .get();

        if (cropDoc.exists) {
          final crop = cropDoc.data()!;
          final village = crop['village'] ?? "";
          final district = crop['district'] ?? "";
          final state = crop['state'] ?? "";
          final GeoPoint? loc = crop['loc'];

          final address = "$village, $district, $state"
              .replaceAll(RegExp(r", ,|,$"), "")
              .trim();

          return {"address": address, "loc": loc};
        }
      }
    } catch (e) {
      debugPrint("Error fetching address/loc: $e");
    }

    return {"address": "Address not available", "loc": null};
  }

  /// 🗺️ Open location on Google Maps
  Future<void> _openMap(double lat, double lng) async {
    final Uri googleMapsUrl = Uri.parse(
      'https://www.google.com/maps/search/?api=1&query=$lat,$lng',
    );
    if (await canLaunchUrl(googleMapsUrl)) {
      await launchUrl(googleMapsUrl, mode: LaunchMode.externalApplication);
    } else {
      debugPrint('Could not open map');
    }
  }

  Future<void> _cancelOrder(DocumentSnapshot<Map<String, dynamic>> doc) async {
    try {
      final data = doc.data()!;
      final orderId = doc.id;
      final uid = _auth.currentUser!.uid;
      final role = widget.userRole; // "farmer" or "retailer"

      // Confirm
      final confirm = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text("Cancel Order?"),
          content: const Text("Are you sure you want to cancel this order?"),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text("No"),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text("Yes, Cancel"),
            ),
          ],
        ),
      );

      if (confirm != true) return;

      // Update order status + cancellation metadata
      await FirebaseFirestore.instance
          .collection("orders")
          .doc(orderId)
          .update({
            "status": "cancelled",
            "cancelledOn": FieldValue.serverTimestamp(),
            "cancelledBy": uid,
            "cancelledByRole": role,
          });

      // Reopen group or crop
      if (data["type"] == "retailer_group_request") {
        final gid = data["groupId"];
        if (gid != null) {
          await FirebaseFirestore.instance.collection("groups").doc(gid).update(
            {"orderPlaced": false},
          );
        }
      } else if (data["type"] == "retailer_crop_request") {
        final cropId = data["cropId"];
        if (cropId != null) {
          await FirebaseFirestore.instance
              .collection("crops")
              .doc(cropId)
              .update({"orderPlaced": false});
        }
      }

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Order cancelled successfully")),
      );
    } catch (e) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text("Error cancelling order: $e")));
    }
  }

  // 🔹 Build each order card
  // 🔹 Build each order card
  // 🔹 Build each order card
  Widget _buildOrderCard(DocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data()!;
    final type = d['type'] ?? "-";
    final status = d['status'] ?? "confirmed";
    final orderDate = d['orderedOn'] != null
        ? (d['orderedOn'] as Timestamp).toDate().toString().split(".").first
        : "-";

    final cancelledOn = d['cancelledOn'] != null
        ? (d['cancelledOn'] as Timestamp).toDate().toString().split(".").first
        : null;

    final cancelledBy = d['cancelledByRole'] ?? '';

    // User information
    final farmerName = d['farmerName'] ?? "-";
    final farmerPhone = d['farmerPhone'] ?? "-";
    final farmerEmail = d['farmerEmail'] ?? "-";

    final retailerName = d['retailerName'] ?? "-";
    final retailerPhone = d['retailerPhone'] ?? "-";
    final retailerEmail = d['retailerEmail'] ?? "-";

    // --------------------------------------------------------
    //   🌾 FIXED — DYNAMIC CROP NAME RESOLUTION LOGIC
    // --------------------------------------------------------
    String cropName = "-";

    // 1️⃣ Direct field (most orders have this)
    if (d['cropName'] != null && d['cropName'].toString().trim().isNotEmpty) {
      cropName = d['cropName'];
    }
    // 2️⃣ If order created from farmer offer → offerData.cropName
    else if (d['offerData'] != null &&
        d['offerData']['cropName'] != null &&
        d['offerData']['cropName'].toString().trim().isNotEmpty) {
      cropName = d['offerData']['cropName'];
    }
    // 3️⃣ Group order stored crop name
    else if (d['groupCropName'] != null &&
        d['groupCropName'].toString().trim().isNotEmpty) {
      cropName = d['groupCropName'];
    }
    // 4️⃣ If cropId exists → fetch crop name from crops collection
    else if (d['cropId'] != null && d['cropId'].toString().isNotEmpty) {
      cropName = "Fetching…";

      FirebaseFirestore.instance
          .collection('crops')
          .doc(d['cropId'])
          .get()
          .then((cropDoc) {
            if (cropDoc.exists && cropDoc.data()!['cropName'] != null) {
              setState(() {
                cropName = cropDoc.data()!['cropName'];
              });
            }
          });
    }
    // 5️⃣ Last fallback
    else {
      cropName = "Unknown Crop";
    }

    // --------------------------------------------------------

    final groupName = d['groupName'] ?? '';
    final price = d['price'] ?? "-";
    final groupId = d['groupId'];
    final isGroupOrder = type.toString().contains("group");
    final partnerIsRetailer = widget.userRole == "farmer";

    return FutureBuilder(
      future: Future.wait([
        isGroupOrder && groupId != null
            ? _calculateGroupQuantity(groupId)
            : Future.value(
                double.tryParse(d['quantity']?.toString() ?? '0') ?? 0.0,
              ),
        _getAddressAndLoc(d, isGroupOrder),
      ]),
      builder: (context, snap) {
        if (!snap.hasData) {
          return const Padding(
            padding: EdgeInsets.all(20),
            child: Center(child: CircularProgressIndicator()),
          );
        }

        final quantity = snap.data![0] as double;
        final addrData = snap.data![1] as Map<String, dynamic>;
        final address = addrData["address"];
        final GeoPoint? loc = addrData["loc"];

        return Opacity(
          opacity: status == "cancelled" ? 0.45 : 1.0,
          child: Card(
            color: Colors.green.shade50,
            margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            elevation: 3,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Header
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        isGroupOrder
                            ? "👥 Group Order: $groupName"
                            : "🌾 Crop Order: $cropName",
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color: Colors.black87,
                        ),
                      ),
                      Chip(
                        label: Text(
                          status.toUpperCase(),
                          style: const TextStyle(color: Colors.white),
                        ),
                        backgroundColor: status == "confirmed"
                            ? Colors.green
                            : status == "pending"
                            ? Colors.orange
                            : Colors.red,
                      ),
                    ],
                  ),

                  const SizedBox(height: 8),

                  Text("Quantity: ${quantity.toStringAsFixed(1)} kg"),
                  Text("Price: ₹$price/kg"),
                  Text(
                    "Order Type: ${isGroupOrder ? "Grouped Crop" : "Individual Crop"}",
                    style: TextStyle(
                      fontWeight: FontWeight.w500,
                      color: isGroupOrder
                          ? Colors.orange.shade700
                          : Colors.green.shade700,
                    ),
                  ),

                  const Divider(height: 20, thickness: 0.6),

                  // Partner Info
                  Text(
                    partnerIsRetailer
                        ? "Buyer (Retailer) Details 🧑‍💼"
                        : "Seller (Farmer) Details 🌾",
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    "Name: ${partnerIsRetailer ? retailerName : farmerName}",
                  ),
                  Text(
                    "Phone: ${partnerIsRetailer ? retailerPhone : farmerPhone}",
                  ),
                  Text(
                    "Email: ${partnerIsRetailer ? retailerEmail : farmerEmail}",
                  ),

                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(child: Text("Address: $address")),
                      if (loc != null)
                        IconButton(
                          icon: const Icon(Icons.map, color: Colors.green),
                          tooltip: "View on Map",
                          onPressed: () =>
                              _openMap(loc.latitude, loc.longitude),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),

                  Align(
                    alignment: Alignment.centerRight,
                    child: Text(
                      "Ordered On: $orderDate",
                      style: const TextStyle(
                        fontSize: 12,
                        color: Colors.black54,
                      ),
                    ),
                  ),

                  if (status == "cancelled") ...[
                    const SizedBox(height: 6),
                    Align(
                      alignment: Alignment.centerRight,
                      child: Text(
                        "Cancelled On: ${cancelledOn ?? '-'}",
                        style: const TextStyle(
                          fontSize: 12,
                          color: Colors.red,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    Align(
                      alignment: Alignment.centerRight,
                      child: Text(
                        "Cancelled By: ${cancelledBy.isEmpty ? '-' : cancelledBy}",
                        style: const TextStyle(fontSize: 12, color: Colors.red),
                      ),
                    ),
                  ],

                  const SizedBox(height: 10),

                  // CANCEL BUTTON / DISABLED BUTTON
                  if (status != "cancelled")
                    Align(
                      alignment: Alignment.centerRight,
                      child: ElevatedButton(
                        onPressed: () => _cancelOrder(doc),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.red,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 18,
                            vertical: 10,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                        child: const Text(
                          "Cancel Order",
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    )
                  else
                    Align(
                      alignment: Alignment.centerRight,
                      child: ElevatedButton(
                        onPressed: null,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.grey.shade400,
                          disabledForegroundColor: Colors.white,
                          disabledBackgroundColor: Colors.grey,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 18,
                            vertical: 10,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                        child: const Text(
                          "Cancelled",
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  // 🧱 Main Build
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.green.shade50,
      appBar: AppBar(
        title: Text(
          widget.userRole == "farmer"
              ? "My Orders (Farmer)"
              : "My Orders (Retailer)",
        ),
        backgroundColor: Colors.green.shade700,
      ),
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: _ordersStream(),
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }

          if (snap.hasError) {
            return Center(child: Text("Error: ${snap.error}"));
          }

          final docs = snap.data?.docs ?? [];
          if (docs.isEmpty) {
            return const Center(child: Text("No orders found yet."));
          }

          return ListView.builder(
            itemCount: docs.length,
            itemBuilder: (context, index) => _buildOrderCard(docs[index]),
          );
        },
      ),
    );
  }
}
