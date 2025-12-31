import 'dart:math';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

class FarmerViewRequirementsPage extends StatefulWidget {
  const FarmerViewRequirementsPage({Key? key}) : super(key: key);

  @override
  State<FarmerViewRequirementsPage> createState() =>
      _FarmerViewRequirementsPageState();
}

class _FarmerViewRequirementsPageState
    extends State<FarmerViewRequirementsPage> {
  final _auth = FirebaseAuth.instance;
  bool _loading = false;

  bool _nearbyOnly = false;
  GeoPoint? _farmerBaseLoc;

  @override
  void initState() {
    super.initState();
    _loadFarmerBaseLocation();
  }

  Future<void> _loadFarmerBaseLocation() async {
    final uid = _auth.currentUser!.uid;

    final snap = await FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .collection('addresses')
        .orderBy('createdOn', descending: true)
        .limit(1)
        .get();

    if (snap.docs.isNotEmpty) {
      final data = snap.docs.first.data();
      if (data['latitude'] != null && data['longitude'] != null) {
        setState(() {
          _farmerBaseLoc = GeoPoint(data['latitude'], data['longitude']);
        });
      }
    }
  }

  // ⭐ Distance calculation (FIXED)
  double _deg2rad(double d) => d * (pi / 180);

  double _distanceKm(double lat1, double lon1, double lat2, double lon2) {
    const R = 6371;

    final dLat = _deg2rad(lat2 - lat1);
    final dLon = _deg2rad(lon2 - lon1); // ✅ FIXED HERE

    final a =
        sin(dLat / 2) * sin(dLat / 2) +
        cos(_deg2rad(lat1)) *
            cos(_deg2rad(lat2)) *
            sin(dLon / 2) *
            sin(dLon / 2);

    final c = 2 * atan2(sqrt(a), sqrt(1 - a));

    return R * c;
  }

  Stream<QuerySnapshot<Map<String, dynamic>>> _openRequirementsStream() {
    return FirebaseFirestore.instance
        .collectionGroup('entries')
        .where('status', isEqualTo: 'open')
        .orderBy('createdAt', descending: true)
        .snapshots();
  }

  // (NO CHANGES BELOW THIS SECTION – except location parsing)

  Future<void> _selectCropOrGroup(
    Map<String, dynamic> reqData,
    String retailerUid,
    String reqId,
  ) async {
    final uid = _auth.currentUser!.uid;
    final reqCrop = reqData['cropName'];

    final rawCropSnap = await FirebaseFirestore.instance
        .collection('crops')
        .where('farmerId', isEqualTo: uid)
        .where('cropName', isEqualTo: reqCrop)
        .where('grouped', isEqualTo: false)
        .get();

    final crops = rawCropSnap.docs.where((doc) {
      final d = doc.data();
      return d['orderPlaced'] != true;
    }).toList();

    final rawGroupsSnap = await FirebaseFirestore.instance
        .collection('groups')
        .where('cropName', isEqualTo: reqCrop)
        .get();

    List<QueryDocumentSnapshot> adminGroups = [];

    for (var g in rawGroupsSnap.docs) {
      final data = g.data() as Map<String, dynamic>;

      if (data['creatorUid'] != uid) continue;
      if (data['orderPlaced'] == true) continue;

      adminGroups.add(g);
    }

    if (crops.isEmpty && adminGroups.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text("❗ No matching crop/group available to offer"),
        ),
      );
      return;
    }

    await showModalBottomSheet(
      context: context,
      builder: (_) => Padding(
        padding: const EdgeInsets.all(16),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                "Select Crop or Group to Offer",
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 12),

              if (crops.isNotEmpty) ...[
                const Text(
                  "🌾 Your Crops",
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                ...crops.map((c) {
                  final data = c.data();
                  return ListTile(
                    title: Text(data['cropName']),
                    subtitle: Text(
                      "Qty: ${data['quantity']} kg • ${data['village']}",
                    ),
                    onTap: () {
                      _sendOffer(
                        reqData,
                        retailerUid,
                        reqId,
                        selectedData: data,
                        selectedDoc: c,
                        type: 'farmer_crop_offer',
                      );
                    },
                  );
                }),
              ],

              if (adminGroups.isNotEmpty) ...[
                const SizedBox(height: 16),
                const Text(
                  "👥 Your Groups",
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                ...adminGroups.map((g) {
                  final data = g.data() as Map<String, dynamic>;
                  return ListTile(
                    title: Text(data['groupName']),
                    subtitle: Text(
                      "${data['cropName']} • Min ₹${data['minPriceExpected']}",
                    ),
                    onTap: () {
                      _sendOffer(
                        reqData,
                        retailerUid,
                        reqId,
                        selectedData: data,
                        selectedDoc: g,
                        type: 'farmer_group_offer',
                      );
                    },
                  );
                }),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _sendOffer(
    Map<String, dynamic> reqData,
    String retailerUid,
    String reqId, {
    required Map<String, dynamic> selectedData,
    required DocumentSnapshot selectedDoc,
    required String type,
  }) async {
    setState(() => _loading = true);

    try {
      final farmerId = _auth.currentUser!.uid;

      final farmerDoc = await FirebaseFirestore.instance
          .collection('users')
          .doc(farmerId)
          .get();
      final farmerData = farmerDoc.data() ?? {};

      final village = selectedData['village'] ?? farmerData['village'] ?? "";
      final district = selectedData['district'] ?? farmerData['district'] ?? "";
      final state = selectedData['state'] ?? farmerData['state'] ?? "";

      Map<String, dynamic> offerData = {
        ...selectedData,
        'village': village,
        'district': district,
        'state': state,
      };

      if (type == 'farmer_group_offer') {
        offerData['groupId'] = selectedDoc.id;
        offerData['cropId'] = selectedData['cropId'];
        offerData['minPriceExpected'] = selectedData['minPriceExpected'];
        offerData['groupName'] = selectedData['groupName'];
      }

      if (type == 'farmer_crop_offer') {
        offerData['cropId'] = selectedDoc.id;
        offerData['quantity'] =
            double.tryParse(selectedData['quantity']?.toString() ?? '0') ?? 0;
        offerData['minPrice'] =
            double.tryParse(selectedData['minPrice']?.toString() ?? '0') ?? 0;
      }

      await FirebaseFirestore.instance.collection('retailer_requests').add({
        'retailerUid': retailerUid,
        'farmerUid': farmerId,
        'requirementId': reqId,
        'type': type,
        'cropName': reqData['cropName'],
        'requirementQty': reqData['quantity'],
        'requirementPrice': reqData['price'],
        'offerData': offerData,
        'status': 'pending',
        'sentOn': FieldValue.serverTimestamp(),
        'farmerName': farmerData['name'] ?? '',
        'farmerPhone': farmerData['phone'] ?? '',
        'farmerEmail': farmerData['email'] ?? '',
        'farmerVillage': village,
        'farmerDistrict': district,
        'farmerState': state,
      });

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Offer sent successfully!')));
    } catch (e) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Error: $e')));
    } finally {
      setState(() => _loading = false);
    }
  }

  Widget _buildRequirementCard(
    QueryDocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    final data = doc.data();
    final crop = data['cropName'];
    final qty = data['quantity'];
    final price = data['price'];
    final state = data['state'];
    final district = data['district'];
    final village = data['village'];

    final retailerUid = doc.reference.parent.parent?.id ?? "unknown";
    final reqId = doc.id;

    return Card(
      color: Colors.green.shade50,
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              crop,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 4),
            Text("Quantity: $qty kg"),
            Text("Expected Price: ₹$price/kg"),
            Text("$village, $district, $state"),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: ElevatedButton.icon(
                icon: const Icon(Icons.send),
                label: Text(_loading ? "Sending..." : "Send Offer"),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.green.shade700,
                ),
                onPressed: _loading
                    ? null
                    : () => _selectCropOrGroup(data, retailerUid, reqId),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.green.shade50,
      appBar: AppBar(
        title: const Text("Retailer Requirements 📦"),
        backgroundColor: Colors.green.shade700,
      ),
      body: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              const Text("Nearby Only (≤ 50 km)"),
              Switch(
                value: _nearbyOnly,
                onChanged: (v) => setState(() => _nearbyOnly = v),
              ),
            ],
          ),
          Expanded(
            child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: _openRequirementsStream(),
              builder: (context, snap) {
                if (!snap.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }

                final docs = snap.data!.docs;

                List<QueryDocumentSnapshot<Map<String, dynamic>>> filtered = [];

                for (var r in docs) {
                  final data = r.data();

                  dynamic geo = data['geoLoc'];
                  GeoPoint? retailerLoc;

                  // ⭐ FIX: handle both GeoPoint and Map
                  if (geo is GeoPoint) {
                    retailerLoc = geo;
                  } else if (geo is Map &&
                      geo['latitude'] != null &&
                      geo['longitude'] != null) {
                    retailerLoc = GeoPoint(
                      (geo['latitude'] as num).toDouble(),
                      (geo['longitude'] as num).toDouble(),
                    );
                  }

                  if (!_nearbyOnly || _farmerBaseLoc == null) {
                    filtered.add(r);
                    continue;
                  }

                  if (retailerLoc != null) {
                    final dist = _distanceKm(
                      _farmerBaseLoc!.latitude,
                      _farmerBaseLoc!.longitude,
                      retailerLoc.latitude,
                      retailerLoc.longitude,
                    );

                    if (dist <= 50) filtered.add(r);
                  }
                }

                if (filtered.isEmpty) {
                  return const Center(
                    child: Text("No nearby requirements found (≤50km)."),
                  );
                }

                return ListView.builder(
                  itemCount: filtered.length,
                  itemBuilder: (context, index) =>
                      _buildRequirementCard(filtered[index]),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
