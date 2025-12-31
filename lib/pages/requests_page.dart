//requests_page.dart
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

class RequestsPage extends StatefulWidget {
  const RequestsPage({Key? key}) : super(key: key);

  @override
  State<RequestsPage> createState() => _RequestsPageState();
}

class _RequestsPageState extends State<RequestsPage>
    with SingleTickerProviderStateMixin {
  final _auth = FirebaseAuth.instance;
  bool _loading = false;
  late TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
  }

  // --------------------------------------------------------------------------
  // 1️⃣ GROUP JOIN REQUESTS — Farmers → Group Admin
  // --------------------------------------------------------------------------
  Stream<QuerySnapshot> _myGroupsStream() {
    final uid = _auth.currentUser!.uid;
    return FirebaseFirestore.instance
        .collection('groups')
        .where('creatorUid', isEqualTo: uid)
        .snapshots();
  }

  Future<List<QueryDocumentSnapshot>> _getGroupRequests(String groupId) async {
    final reqs = await FirebaseFirestore.instance
        .collection('groups')
        .doc(groupId)
        .collection('requests')
        .where('status', isEqualTo: 'pending')
        .get();

    return reqs.docs.where((doc) {
      final data = doc.data() as Map<String, dynamic>;
      final type = data['type'];
      return (type == null || type == 'farmer_join_request');
    }).toList();
  }

  Future<void> _acceptGroupJoin(String groupId, DocumentSnapshot reqDoc) async {
    setState(() => _loading = true);
    try {
      final req = reqDoc.data() as Map<String, dynamic>;
      final fromUid = req['fromUid'];
      final cropId = req['cropId'];
      final cropQtyVal = req['cropQuantity'];

      final cropQty = (cropQtyVal is num)
          ? cropQtyVal.toDouble()
          : double.tryParse(cropQtyVal?.toString() ?? '0') ?? 0.0;

      if (fromUid == null || cropId == null) throw "Invalid request data.";

      final groupRef = FirebaseFirestore.instance
          .collection('groups')
          .doc(groupId);
      final memberRef = groupRef.collection('members').doc(fromUid);

      final userDoc = await FirebaseFirestore.instance
          .collection('users')
          .doc(fromUid)
          .get();
      final userData = userDoc.data() ?? {};

      final village = req['village'] ?? '';
      final district = req['district'] ?? '';
      final state = req['state'] ?? '';

      // ✅ Update or add member safely
      final memberSnap = await memberRef.get();
      if (memberSnap.exists) {
        final prevVal = memberSnap.data()?['contributionQty'];
        final prev = (prevVal is num)
            ? prevVal.toDouble()
            : double.tryParse(prevVal?.toString() ?? '0') ?? 0.0;

        await memberRef.update({
          'contributionQty': prev + cropQty,
          'lastUpdated': FieldValue.serverTimestamp(),
          'village': village,
          'district': district,
          'state': state,
        });
      } else {
        await memberRef.set({
          'farmerId': fromUid,
          'name': userData['name'] ?? '',
          'phone': userData['phone'] ?? '',
          'contributionQty': cropQty,
          'joinedOn': FieldValue.serverTimestamp(),
          'village': village,
          'district': district,
          'state': state,
        });
      }

      // ✅ Update group total
      final groupSnap = await groupRef.get();
      final g = groupSnap.data() ?? {};
      final prevVal = g['groupTargetQty'];
      final prevQty = (prevVal is num)
          ? prevVal.toDouble()
          : double.tryParse(prevVal?.toString() ?? '0') ?? 0.0;

      await groupRef.update({
        'groupTargetQty': prevQty + cropQty,
        'members': FieldValue.arrayUnion([fromUid]),
      });

      // ✅ Link crop to group
      await FirebaseFirestore.instance.collection('crops').doc(cropId).update({
        'groupId': groupId,
        'grouped': true,
      });

      await reqDoc.reference.update({
        'status': 'accepted',
        'respondedOn': FieldValue.serverTimestamp(),
        'respondedBy': _auth.currentUser!.uid,
      });

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("✅ Farmer added to group successfully!")),
      );
    } catch (e) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text("Error: $e")));
    } finally {
      setState(() => _loading = false);
    }
  }

  Widget _buildGroupJoinRequests() {
    return StreamBuilder<QuerySnapshot>(
      stream: _myGroupsStream(),
      builder: (context, groupsSnap) {
        if (groupsSnap.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (!groupsSnap.hasData || groupsSnap.data!.docs.isEmpty) {
          return const Center(
            child: Text("You are not an admin of any groups."),
          );
        }

        final groups = groupsSnap.data!.docs;
        return ListView.builder(
          padding: const EdgeInsets.all(12),
          itemCount: groups.length,
          itemBuilder: (context, index) {
            final group = groups[index];
            final gdata = group.data() as Map<String, dynamic>;
            final groupId = group.id;
            final groupName = gdata['groupName'] ?? 'Unnamed Group';
            final cropName = gdata['cropName'] ?? '';

            return ExpansionTile(
              title: Text("$groupName ($cropName)"),
              subtitle: const Text("Pending join requests"),
              children: [
                FutureBuilder<List<QueryDocumentSnapshot>>(
                  future: _getGroupRequests(groupId),
                  builder: (context, snap) {
                    if (snap.connectionState == ConnectionState.waiting) {
                      return const LinearProgressIndicator();
                    }

                    final reqs = snap.data ?? [];
                    if (reqs.isEmpty) {
                      return const Padding(
                        padding: EdgeInsets.all(8.0),
                        child: Text("No pending requests"),
                      );
                    }

                    return Column(
                      children: reqs.map((r) {
                        final data = r.data() as Map<String, dynamic>;
                        final name = data['fromName'] ?? 'Farmer';
                        final phone = data['fromPhone'] ?? '';
                        final qty = data['cropQuantity']?.toString() ?? '-';
                        final village = data['village'] ?? '';
                        final district = data['district'] ?? '';
                        final state = data['state'] ?? '';

                        return Card(
                          margin: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 6,
                          ),
                          child: ListTile(
                            title: Text(name),
                            subtitle: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text("Qty: $qty kg"),
                                if (village.isNotEmpty)
                                  Text("📍 $village, $district, $state"),
                                if (phone.isNotEmpty) Text("📞 $phone"),
                              ],
                            ),
                            trailing: _loading
                                ? const SizedBox(
                                    width: 40,
                                    height: 40,
                                    child: CircularProgressIndicator(),
                                  )
                                : Wrap(
                                    spacing: 8,
                                    children: [
                                      IconButton(
                                        icon: const Icon(
                                          Icons.check_circle,
                                          color: Colors.green,
                                          size: 30,
                                        ),
                                        onPressed: () =>
                                            _acceptGroupJoin(groupId, r),
                                      ),
                                      IconButton(
                                        icon: const Icon(
                                          Icons.cancel,
                                          color: Colors.red,
                                          size: 30,
                                        ),
                                        onPressed: () => r.reference.update({
                                          'status': 'rejected',
                                        }),
                                      ),
                                    ],
                                  ),
                          ),
                        );
                      }).toList(),
                    );
                  },
                ),
              ],
            );
          },
        );
      },
    );
  }

  // --------------------------------------------------------------------------
  // 2️⃣ RETAILER REQUESTS — Retailer → Farmer / Group Admin
  // --------------------------------------------------------------------------
  Stream<QuerySnapshot<Map<String, dynamic>>> _retailerRequests() {
    final uid = _auth.currentUser?.uid;
    if (uid == null) return const Stream.empty();

    return FirebaseFirestore.instance
        .collectionGroup('requests')
        .where('toUid', isEqualTo: uid)
        .where(
          'type',
          whereIn: ['retailer_crop_request', 'retailer_group_request'],
        )
        .orderBy('sentOn', descending: true)
        .snapshots();
  }

  Future<double> _calculateGroupTotal(String groupId) async {
    double total = 0.0;

    final groupDoc = await FirebaseFirestore.instance
        .collection('groups')
        .doc(groupId)
        .get();

    final membersSnap = await FirebaseFirestore.instance
        .collection('groups')
        .doc(groupId)
        .collection('members')
        .get();

    for (var m in membersSnap.docs) {
      final val = m.data()['contributionQty'];
      total += (val is num)
          ? val.toDouble()
          : double.tryParse(val?.toString() ?? '0') ?? 0.0;
    }

    final gData = groupDoc.data() ?? {};
    final adminCropId = gData['cropId'];
    if (adminCropId != null) {
      final adminCrop = await FirebaseFirestore.instance
          .collection('crops')
          .doc(adminCropId)
          .get();
      if (adminCrop.exists) {
        final adminVal = adminCrop.data()?['quantity'];
        total += (adminVal is num)
            ? adminVal.toDouble()
            : double.tryParse(adminVal?.toString() ?? '0') ?? 0.0;
      }
    }

    return total;
  }

  Future<void> _acceptRetailerRequest(DocumentSnapshot doc) async {
    setState(() => _loading = true);
    try {
      final data = doc.data() as Map<String, dynamic>;
      final farmerId = _auth.currentUser!.uid;
      final retailerId = data['fromUid'];

      // ✅ Mark request as accepted
      await doc.reference.update({
        'status': 'accepted',
        'acceptedOn': FieldValue.serverTimestamp(),
      });

      // Fetch users
      final farmerDoc = await FirebaseFirestore.instance
          .collection('users')
          .doc(farmerId)
          .get();
      final retailerDoc = await FirebaseFirestore.instance
          .collection('users')
          .doc(retailerId)
          .get();

      final farmerData = farmerDoc.data() ?? {};
      final retailerData = retailerDoc.data() ?? {};

      final village = data['village'] ?? '';
      final district = data['district'] ?? '';
      final state = data['state'] ?? '';

      double qty = 0;
      double price = 0;
      String cropName = data['cropName'] ?? '-';
      String groupId = '';

      // ***************************************************************
      // 🧩 GROUP ORDER
      // ***************************************************************
      if (data['type'] == 'retailer_group_request') {
        groupId = data['groupId'] ?? '';
        qty = await _calculateGroupTotal(groupId);

        final groupDoc = await FirebaseFirestore.instance
            .collection('groups')
            .doc(groupId)
            .get();
        final groupData = groupDoc.data() ?? {};
        price =
            double.tryParse(groupData['minPriceExpected'].toString()) ?? 0.0;

        // 🔥🔥 NEW: Lock the group permanently
        await FirebaseFirestore.instance
            .collection('groups')
            .doc(groupId)
            .update({'orderPlaced': true});

        // Create order
        await FirebaseFirestore.instance.collection('orders').add({
          'farmerId': farmerId,
          'farmerName': farmerData['name'] ?? '',
          'farmerPhone': farmerData['phone'] ?? '',
          'farmerEmail': farmerData['email'] ?? '',
          'farmerVillage': farmerData['village'] ?? '',
          'farmerDistrict': farmerData['district'] ?? '',
          'farmerState': farmerData['state'] ?? '',

          'retailerId': retailerId,
          'retailerName': retailerData['name'] ?? '',
          'retailerPhone': retailerData['phone'] ?? '',
          'retailerEmail': retailerData['email'] ?? '',
          'retailerVillage': village,
          'retailerDistrict': district,
          'retailerState': state,

          'groupId': groupId,
          'groupName': groupData['groupName'] ?? '',
          'cropName': groupData['cropName'] ?? cropName,
          'quantity': qty,
          'price': price,
          'type': 'retailer_group_request',
          'status': 'confirmed',
          'orderedOn': FieldValue.serverTimestamp(),
        });
      }
      // ***************************************************************
      // 🌾 INDIVIDUAL CROP ORDER
      // ***************************************************************
      else {
        final cropId = data['cropId'];

        final cropDoc = await FirebaseFirestore.instance
            .collection('crops')
            .doc(cropId)
            .get();
        final cropData = cropDoc.data() ?? {};

        qty = double.tryParse(cropData['quantity']?.toString() ?? '0') ?? 0.0;
        price = double.tryParse(cropData['minPrice']?.toString() ?? '0') ?? 0.0;

        // 🔥🔥 NEW: Lock the crop permanently
        await FirebaseFirestore.instance.collection('crops').doc(cropId).update(
          {'orderPlaced': true},
        );

        // Create order
        await FirebaseFirestore.instance.collection('orders').add({
          'farmerId': farmerId,
          'farmerName': farmerData['name'] ?? '',
          'farmerPhone': farmerData['phone'] ?? '',
          'farmerEmail': farmerData['email'] ?? '',
          'farmerVillage': farmerData['village'] ?? '',
          'farmerDistrict': farmerData['district'] ?? '',
          'farmerState': farmerData['state'] ?? '',

          'retailerId': retailerId,
          'retailerName': retailerData['name'] ?? '',
          'retailerPhone': retailerData['phone'] ?? '',
          'retailerEmail': retailerData['email'] ?? '',
          'retailerVillage': village,
          'retailerDistrict': district,
          'retailerState': state,

          'cropId': cropId,
          'cropName': cropData['cropName'] ?? cropName,
          'quantity': qty,
          'price': price,
          'type': 'retailer_crop_request',
          'status': 'confirmed',
          'orderedOn': FieldValue.serverTimestamp(),
        });
      }

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("✅ Request accepted and order created!")),
      );
    } catch (e) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text("Error: $e")));
    } finally {
      setState(() => _loading = false);
    }
  }

  Widget _buildRetailerRequests() {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _retailerRequests(),
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }

        final docs = snap.data?.docs ?? [];
        if (docs.isEmpty) {
          return const Center(child: Text("No retailer requests yet."));
        }

        return ListView.builder(
          itemCount: docs.length,
          itemBuilder: (context, i) {
            final d = docs[i].data();
            final type = d['type'];
            final name = d['fromName'] ?? 'Retailer';
            final status = d['status'] ?? 'pending';
            final village = d['village'] ?? '';
            final district = d['district'] ?? '';
            final state = d['state'] ?? '';
            final title = type == 'retailer_group_request'
                ? "${d['groupName'] ?? 'Group'} • ₹${d['minPrice'] ?? '-'}"
                : "${d['cropName'] ?? '-'} • ₹${d['minPrice'] ?? '-'}";
            final qty = d['groupQuantity'] ?? d['cropQuantity'] ?? '-';

            return Card(
              margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              color: Colors.green.shade50,
              child: ListTile(
                title: Text(title),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text("From: $name"),
                    Text("Qty: $qty kg"),
                    if (village.isNotEmpty)
                      Text("📍 $village, $district, $state"),
                  ],
                ),
                trailing: status == 'pending'
                    ? Wrap(
                        spacing: 8,
                        children: [
                          IconButton(
                            icon: const Icon(
                              Icons.check_circle,
                              color: Colors.green,
                            ),
                            onPressed: () => _acceptRetailerRequest(docs[i]),
                          ),
                          IconButton(
                            icon: const Icon(Icons.cancel, color: Colors.red),
                            onPressed: () => docs[i].reference.update({
                              'status': 'rejected',
                            }),
                          ),
                        ],
                      )
                    : Chip(
                        label: Text(
                          status.toUpperCase(),
                          style: const TextStyle(color: Colors.white),
                        ),
                        backgroundColor: status == 'accepted'
                            ? Colors.green
                            : Colors.red,
                      ),
              ),
            );
          },
        );
      },
    );
  }

  // --------------------------------------------------------------------------
  // MAIN BUILD
  // --------------------------------------------------------------------------
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text("Requests 📬"),
        backgroundColor: Colors.green.shade700,
        bottom: TabBar(
          controller: _tabController,
          tabs: const [
            Tab(text: "Group Join Requests"),
            Tab(text: "Retailer Requests"),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [_buildGroupJoinRequests(), _buildRetailerRequests()],
      ),
    );
  }
}
