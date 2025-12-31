//retailer_requests_page.dart
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

class RetailerRequestsPage extends StatefulWidget {
  const RetailerRequestsPage({Key? key}) : super(key: key);

  @override
  State<RetailerRequestsPage> createState() => _RetailerRequestsPageState();
}

class _RetailerRequestsPageState extends State<RetailerRequestsPage>
    with SingleTickerProviderStateMixin {
  final _auth = FirebaseAuth.instance;
  late TabController _tabController;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
  }

  Stream<QuerySnapshot<Map<String, dynamic>>> _requestsStream(String type) {
    final uid = _auth.currentUser?.uid;
    if (uid == null) return const Stream.empty();

    return FirebaseFirestore.instance
        .collection('retailer_requests')
        .where('retailerUid', isEqualTo: uid)
        .where('type', isEqualTo: type)
        .orderBy('sentOn', descending: true)
        .snapshots();
  }

  // GROUP QUANTITY CALCULATOR
  Future<double> _calculateGroupQty(String groupId) async {
    double total = 0.0;

    try {
      // members
      final membersSnap = await FirebaseFirestore.instance
          .collection('groups')
          .doc(groupId)
          .collection('members')
          .get();

      for (var doc in membersSnap.docs) {
        final q = doc['contributionQty'];
        total += (q is num) ? q.toDouble() : double.tryParse('$q') ?? 0.0;
      }

      // admin crop
      final group = await FirebaseFirestore.instance
          .collection('groups')
          .doc(groupId)
          .get();
      final g = group.data() ?? {};
      final adminCropId = g['cropId'];

      if (adminCropId != null) {
        final cropDoc = await FirebaseFirestore.instance
            .collection('crops')
            .doc(adminCropId)
            .get();
        if (cropDoc.exists) {
          final crop = cropDoc.data()!;
          final adminQty =
              double.tryParse(crop['quantity']?.toString() ?? '0') ?? 0.0;
          total += adminQty;
        }
      }
    } catch (e) {
      debugPrint("Qty error: $e");
    }

    return total;
  }

  // ACCEPT OFFER
  Future<void> _acceptOffer(DocumentSnapshot doc) async {
    setState(() => _loading = true);
    try {
      final data = doc.data() as Map<String, dynamic>;
      final retailerId = _auth.currentUser!.uid;

      // 1️⃣ Mark this offer as accepted
      await doc.reference.update({
        'status': 'accepted',
        'acceptedOn': FieldValue.serverTimestamp(),
      });

      // 2️⃣ 🔥 CLOSE THE REQUIREMENT so other farmers cannot see it
      await FirebaseFirestore.instance
          .collection('requirements')
          .doc(retailerId)
          .collection('entries')
          .doc(data['requirementId'])
          .update({
            'status': 'closed',
            'closedOn': FieldValue.serverTimestamp(),
          });

      // 3️⃣ Fetch retailer & farmer data
      final retailerDoc = await FirebaseFirestore.instance
          .collection('users')
          .doc(retailerId)
          .get();

      final farmerDoc = await FirebaseFirestore.instance
          .collection('users')
          .doc(data['farmerUid'])
          .get();

      final retailerData = retailerDoc.data() ?? {};
      final farmerData = farmerDoc.data() ?? {};
      final offer = data['offerData'] ?? {};

      // -------- address logic stays same --------
      final farmerVillage = offer['village'] ?? farmerData['village'] ?? '';
      final farmerDistrict = offer['district'] ?? farmerData['district'] ?? '';
      final farmerState = offer['state'] ?? farmerData['state'] ?? '';

      final structuredFarmerAddress =
          "$farmerVillage, $farmerDistrict, $farmerState"
              .replaceAll(RegExp(r', ,|,$'), '')
              .trim();

      final addressSnap = await FirebaseFirestore.instance
          .collection('users')
          .doc(retailerId)
          .collection('addresses')
          .orderBy('createdOn', descending: true)
          .limit(1)
          .get();

      Map<String, dynamic>? retailerAddress = addressSnap.docs.isNotEmpty
          ? addressSnap.docs.first.data()
          : null;

      final retailerVillage = retailerAddress?['village'] ?? '';
      final retailerDistrict = retailerAddress?['district'] ?? '';
      final retailerState = retailerAddress?['state'] ?? '';

      final structuredRetailerAddress =
          "$retailerVillage, $retailerDistrict, $retailerState"
              .replaceAll(RegExp(r', ,|,$'), '')
              .trim();

      // 4️⃣ Mark crop/group as ordered
      if (data['type'] == 'farmer_crop_offer') {
        if (offer['cropId'] != null) {
          await FirebaseFirestore.instance
              .collection('crops')
              .doc(offer['cropId'])
              .update({'orderPlaced': true});
        }
      }

      if (data['type'] == 'farmer_group_offer') {
        if (offer['groupId'] != null) {
          await FirebaseFirestore.instance
              .collection('groups')
              .doc(offer['groupId'])
              .update({'orderPlaced': true});
        }
      }

      // 5️⃣ Create new order entry
      await FirebaseFirestore.instance.collection('orders').add({
        'retailerId': retailerId,
        'retailerName': retailerData['name'] ?? '',
        'retailerPhone': retailerData['phone'] ?? '',
        'retailerEmail': retailerData['email'] ?? '',
        'retailerAddress': structuredRetailerAddress,
        'retailerVillage': retailerVillage,
        'retailerDistrict': retailerDistrict,
        'retailerState': retailerState,

        'farmerId': data['farmerUid'],
        'farmerName': farmerData['name'] ?? '',
        'farmerPhone': farmerData['phone'] ?? '',
        'farmerEmail': farmerData['email'] ?? '',
        'farmerAddress': structuredFarmerAddress,
        'farmerVillage': farmerVillage,
        'farmerDistrict': farmerDistrict,
        'farmerState': farmerState,

        'type': data['type'],
        'cropName': data['cropName'],
        'quantity': data['requirementQty'],
        'price': data['requirementPrice'],
        'status': 'confirmed',
        'orderedOn': FieldValue.serverTimestamp(),
      });

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('✅ Offer accepted and order created!')),
      );
    } catch (e) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Error: $e')));
    } finally {
      setState(() => _loading = false);
    }
  }

  Future<void> _rejectOffer(DocumentSnapshot doc) async {
    await doc.reference.update({'status': 'rejected'});
  }

  Future<Map<String, dynamic>> _getOfferLocation(
    Map<String, dynamic> data,
    Map<String, dynamic> offer,
    bool isGroupOffer,
  ) async {
    try {
      // If GROUP OFFER → get admin crop location
      if (isGroupOffer && offer['groupId'] != null) {
        final groupDoc = await FirebaseFirestore.instance
            .collection('groups')
            .doc(offer['groupId'])
            .get();

        if (groupDoc.exists) {
          final group = groupDoc.data()!;
          final adminCropId = group['cropId'];

          if (adminCropId != null) {
            final cropDoc = await FirebaseFirestore.instance
                .collection('crops')
                .doc(adminCropId)
                .get();

            if (cropDoc.exists) {
              final crop = cropDoc.data()!;
              return {
                "village": crop["village"] ?? "",
                "district": crop["district"] ?? "",
                "state": crop["state"] ?? "",
              };
            }
          }
        }
      }

      // If CROP OFFER → get crop location
      if (!isGroupOffer && offer['cropId'] != null) {
        final cropDoc = await FirebaseFirestore.instance
            .collection('crops')
            .doc(offer['cropId'])
            .get();

        if (cropDoc.exists) {
          final crop = cropDoc.data()!;
          return {
            "village": crop["village"] ?? "",
            "district": crop["district"] ?? "",
            "state": crop["state"] ?? "",
          };
        }
      }
    } catch (e) {
      debugPrint("Location fetch error: $e");
    }

    // fallback → existing fields
    return {
      "village": data["farmerVillage"] ?? "",
      "district": data["farmerDistrict"] ?? "",
      "state": data["farmerState"] ?? "",
    };
  }

  // ---------------------------------------------------------------------------
  // 🔥 UPDATED OFFER CARD — ONLY ADDRESS LOGIC CHANGED
  // ---------------------------------------------------------------------------

  Widget _buildOfferCard(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>;
    final offer = data['offerData'] ?? {};
    final offerType = data['type'];
    final status = data['status'];

    final bool isGroupOffer = offerType == "farmer_group_offer";

    return FutureBuilder(
      future: Future.wait([
        // current qty
        isGroupOffer && offer['groupId'] != null
            ? _calculateGroupQty(offer['groupId'])
            : Future.value(
                double.tryParse(offer['quantity']?.toString() ?? '0') ?? 0,
              ),

        // location
        _getOfferLocation(data, offer, isGroupOffer),
      ]),
      builder: (context, snap) {
        if (!snap.hasData) {
          return const Center(child: CircularProgressIndicator());
        }

        final qty = snap.data![0] as double;
        final loc = snap.data![1] as Map<String, dynamic>;

        final address = "${loc['village']}, ${loc['district']}, ${loc['state']}"
            .replaceAll(RegExp(r", ,|,$"), "")
            .trim();

        return Card(
          margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          color: Colors.green.shade50,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  data['cropName'] ?? "",
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text("Req Qty: ${data['requirementQty']} kg"),
                Text("Expected Price: ₹${data['requirementPrice']}/kg"),
                const Divider(),

                if (offerType == "farmer_crop_offer")
                  Text(
                    "🌾 Offered Crop: ${offer['cropName']} • "
                    "Qty ${qty.toStringAsFixed(1)} kg • "
                    "Price ₹${offer['minPrice'] ?? '-'}",
                  ),

                if (offerType == "farmer_group_offer")
                  Text(
                    "👥 Offered Group: ${offer['groupName']} (${offer['cropName']})\n"
                    "Current Group Qty: ${qty.toStringAsFixed(1)} kg\n"
                    "Min Price: ₹${offer['minPriceExpected'] ?? '-'}",
                  ),

                const SizedBox(height: 10),

                Text(
                  "👨‍🌾 Farmer/Admin: ${data['farmerName'] ?? ''}",
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                  ),
                ),

                Text("📍 $address"),

                const SizedBox(height: 10),

                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Chip(
                      label: Text(
                        status.toUpperCase(),
                        style: const TextStyle(color: Colors.white),
                      ),
                      backgroundColor: status == "accepted"
                          ? Colors.green
                          : status == "rejected"
                          ? Colors.red
                          : Colors.orange,
                    ),
                    if (status == "pending")
                      Row(
                        children: [
                          IconButton(
                            icon: const Icon(
                              Icons.check_circle,
                              color: Colors.green,
                            ),
                            onPressed: () => _acceptOffer(doc),
                          ),
                          IconButton(
                            icon: const Icon(
                              Icons.cancel,
                              color: Colors.redAccent,
                            ),
                            onPressed: () => _rejectOffer(doc),
                          ),
                        ],
                      ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildTabContent(String type) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _requestsStream(type),
      builder: (context, snap) {
        if (!snap.hasData)
          return const Center(child: CircularProgressIndicator());
        final docs = snap.data!.docs;
        if (docs.isEmpty) return const Center(child: Text("No requests yet."));
        return ListView.builder(
          itemCount: docs.length,
          itemBuilder: (ctx, i) => _buildOfferCard(docs[i]),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.green.shade50,
      appBar: AppBar(
        backgroundColor: Colors.green.shade700,
        title: const Text("Requests 📬"),
        bottom: TabBar(
          controller: _tabController,
          tabs: const [
            Tab(text: "Crop Offers"),
            Tab(text: "Group Offers"),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          _buildTabContent("farmer_crop_offer"),
          _buildTabContent("farmer_group_offer"),
        ],
      ),
    );
  }
}
