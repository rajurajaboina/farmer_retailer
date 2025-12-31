// retailer_crop_details_page.dart
import 'dart:math' as math;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:geocoding/geocoding.dart';

class RetailerCropDetailsPage extends StatefulWidget {
  final String cropName;
  const RetailerCropDetailsPage({Key? key, required this.cropName})
    : super(key: key);

  @override
  State<RetailerCropDetailsPage> createState() =>
      _RetailerCropDetailsPageState();
}

class _RetailerCropDetailsPageState extends State<RetailerCropDetailsPage>
    with SingleTickerProviderStateMixin {
  final _auth = FirebaseAuth.instance;

  GeoPoint? _deviceGeo; // base location for nearby filtering
  bool _locInProgress = false;
  bool _nearbyCrops = false;
  bool _nearbyGroups = false;
  bool _sending = false;

  Map<String, dynamic>? _selectedAddress;

  final Set<String> _requestedCrops = {};
  final Set<String> _requestedGroups = {};

  late TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this)
      ..addListener(() => setState(() {}));
  }

  // ------------------- DISTANCE FUNCTIONS -------------------
  double _deg2rad(double deg) => deg * (math.pi / 180);
  double _distanceKm(double lat1, double lon1, double lat2, double lon2) {
    const R = 6371.0;
    final dLat = _deg2rad(lat2 - lat1);
    final dLon = _deg2rad(lon2 - lon1);
    final a =
        math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(_deg2rad(lat1)) *
            math.cos(_deg2rad(lat2)) *
            math.sin(dLon / 2) *
            math.sin(dLon / 2);
    final c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
    return R * c;
  }

  // ==========================================================
  //              ADDRESS DETECTION & SELECTION
  // (Copied/adapted from FarmerAddCropPage logic)
  // ==========================================================
  Future<void> _detectAndSaveAddress() async {
    try {
      setState(() => _locInProgress = true);

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Detecting your location... 📍")),
      );

      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }

      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("Location permission denied.")),
        );
        setState(() => _locInProgress = false);
        return;
      }

      final pos = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
      );

      final placemarks = await placemarkFromCoordinates(
        pos.latitude,
        pos.longitude,
      );

      if (placemarks.isEmpty) {
        throw Exception('Unable to reverse-geocode location');
      }

      final place = placemarks.first;

      String state = place.administrativeArea ?? "";
      // Use subAdministrativeArea if available; otherwise fallback to locality
      String district = (place.subAdministrativeArea?.trim().isNotEmpty == true)
          ? place.subAdministrativeArea!
          : (place.locality ?? "");
      // village prefer subLocality then locality then name
      String village = (place.subLocality?.trim().isNotEmpty == true)
          ? place.subLocality!
          : (place.locality ?? place.name ?? "");

      // clean duplicates (district == village)
      if (district.toLowerCase() == village.toLowerCase()) {
        village = "";
      }

      final address = <String, dynamic>{
        "state": state.trim(),
        "district": district.trim(),
        "village": village.isEmpty ? district.trim() : village.trim(),
        "latitude": pos.latitude,
        "longitude": pos.longitude,
        "createdOn": FieldValue.serverTimestamp(),
      };

      final uid = _auth.currentUser!.uid;
      await FirebaseFirestore.instance
          .collection("users")
          .doc(uid)
          .collection("addresses")
          .add(address);

      // Immediately set the selected address and base geo
      setState(() {
        _selectedAddress = {
          "state": address["state"],
          "district": address["district"],
          "village": address["village"],
          "latitude": address["latitude"],
          "longitude": address["longitude"],
          "createdOn": DateTime.now(), // local placeholder
        };
        _deviceGeo = GeoPoint(
          (address["latitude"] as num).toDouble(),
          (address["longitude"] as num).toDouble(),
        );
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            "✅ Address Saved: ${_selectedAddress!['village']}, ${_selectedAddress!['district']}, ${_selectedAddress!['state']}",
          ),
        ),
      );
    } catch (e) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text("Error detecting address: $e")));
    } finally {
      setState(() => _locInProgress = false);
    }
  }

  Future<void> _showAddressSelector() async {
    final uid = _auth.currentUser!.uid;

    // Fetch saved addresses (most recent first)
    final snap = await FirebaseFirestore.instance
        .collection("users")
        .doc(uid)
        .collection("addresses")
        .orderBy("createdOn", descending: true)
        .get();

    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text("Select Address"),
        content: SizedBox(
          height: 350,
          width: double.maxFinite,
          child: Column(
            children: [
              Expanded(
                child: snap.docs.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Text("No saved addresses found."),
                            const SizedBox(height: 12),
                            ElevatedButton.icon(
                              onPressed: () async {
                                Navigator.pop(ctx);
                                await _detectAndSaveAddress();
                              },
                              icon: const Icon(Icons.my_location),
                              label: const Text("Detect Current Location"),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: Colors.green.shade700,
                              ),
                            ),
                          ],
                        ),
                      )
                    : ListView(
                        children: snap.docs.map((doc) {
                          final d = doc.data();
                          return ListTile(
                            leading: const Icon(
                              Icons.location_on,
                              color: Colors.green,
                            ),
                            title: Text(d["village"] ?? "Village"),
                            subtitle: Text(
                              "${d['district'] ?? ''}, ${d['state'] ?? ''}",
                            ),
                            onTap: () {
                              // set selected address & base geo
                              setState(() {
                                _selectedAddress = {
                                  "village": d["village"],
                                  "district": d["district"],
                                  "state": d["state"],
                                  "latitude": (d["latitude"] as num).toDouble(),
                                  "longitude": (d["longitude"] as num)
                                      .toDouble(),
                                  "createdOn": d["createdOn"],
                                };
                                _deviceGeo = GeoPoint(
                                  (d["latitude"] as num).toDouble(),
                                  (d["longitude"] as num).toDouble(),
                                );
                              });
                              Navigator.pop(ctx);
                            },
                          );
                        }).toList(),
                      ),
              ),
              const Divider(),
              ListTile(
                leading: const Icon(
                  Icons.add_location_alt,
                  color: Colors.orange,
                ),
                title: const Text("Add / Detect New Address"),
                onTap: () async {
                  Navigator.pop(ctx);
                  await _detectAndSaveAddress();
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _addressTile() {
    return ListTile(
      tileColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      leading: const Icon(Icons.location_on, color: Colors.green),
      title: Text(
        _selectedAddress == null
            ? "Select Address"
            : "${_selectedAddress!['village']}, ${_selectedAddress!['district']}, ${_selectedAddress!['state']}",
      ),
      trailing: const Icon(Icons.chevron_right, color: Colors.green),
      onTap: _showAddressSelector,
    );
  }

  // ---------- Send crop request ----------
  Future<void> _sendCropRequest({
    required String cropId,
    required String farmerId,
  }) async {
    if (_selectedAddress == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please select an address first 📍')),
      );
      return;
    }
    setState(() => _sending = true);
    try {
      final uid = _auth.currentUser!.uid;
      final retailerDoc = await FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .get();
      final retailer = retailerDoc.data() ?? {};
      final cropDoc = await FirebaseFirestore.instance
          .collection('crops')
          .doc(cropId)
          .get();
      final crop = cropDoc.data() ?? {};

      await FirebaseFirestore.instance
          .collection('crops')
          .doc(cropId)
          .collection('requests')
          .add({
            'fromUid': uid,
            'fromName': retailer['name'] ?? '',
            'fromPhone': retailer['phone'] ?? '',
            'fromEmail': retailer['email'] ?? '',
            'toUid': farmerId,
            'cropId': cropId,
            'cropName': crop['cropName'] ?? widget.cropName,
            'cropQuantity': crop['quantity'] ?? '-',
            'minPrice': crop['minPrice'] ?? '-',
            'status': 'pending',
            'type': 'retailer_crop_request',
            'state': _selectedAddress?['state'],
            'district': _selectedAddress?['district'],
            'village': _selectedAddress?['village'],
            'loc': GeoPoint(
              _selectedAddress?['latitude'] ?? 0.0,
              _selectedAddress?['longitude'] ?? 0.0,
            ),
            'sentOn': FieldValue.serverTimestamp(),
          });

      _requestedCrops.add(cropId);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('✅ Request sent')));
    } catch (e) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Error: $e')));
    } finally {
      setState(() => _sending = false);
    }
  }

  Future<double> _calculateGroupTotalQuantity(String groupId) async {
    double totalQty = 0;
    try {
      // Members qty
      final membersSnap = await FirebaseFirestore.instance
          .collection('groups')
          .doc(groupId)
          .collection('members')
          .get();
      for (var m in membersSnap.docs) {
        final q = (m.data()['contributionQty'] ?? 0);
        totalQty += (q is num) ? q.toDouble() : double.tryParse('$q') ?? 0.0;
      }

      // Admin crop qty
      final groupDoc = await FirebaseFirestore.instance
          .collection('groups')
          .doc(groupId)
          .get();
      final g = groupDoc.data() ?? {};
      final adminCropId = g['cropId'];
      if (adminCropId != null && adminCropId.toString().isNotEmpty) {
        final adminCrop = await FirebaseFirestore.instance
            .collection('crops')
            .doc(adminCropId)
            .get();
        if (adminCrop.exists) {
          final data = adminCrop.data() ?? {};
          final adminQty =
              double.tryParse(data['quantity']?.toString() ?? '0') ?? 0.0;
          totalQty += adminQty;
        }
      }
    } catch (e) {
      debugPrint("Error in total qty: $e");
    }
    return totalQty;
  }

  Future<void> _sendGroupRequest({
    required String groupId,
    required String adminUid,
  }) async {
    if (_selectedAddress == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please select an address first 📍')),
      );
      return;
    }
    setState(() => _sending = true);
    try {
      final uid = _auth.currentUser!.uid;
      final retailerDoc = await FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .get();
      final retailer = retailerDoc.data() ?? {};
      final totalQty = await _calculateGroupTotalQuantity(groupId);
      final groupDoc = await FirebaseFirestore.instance
          .collection('groups')
          .doc(groupId)
          .get();
      final g = groupDoc.data() ?? {};

      await FirebaseFirestore.instance
          .collection('groups')
          .doc(groupId)
          .collection('requests')
          .add({
            'fromUid': uid,
            'fromName': retailer['name'] ?? '',
            'fromPhone': retailer['phone'] ?? '',
            'fromEmail': retailer['email'] ?? '',
            'toUid': adminUid,
            'groupId': groupId,
            'groupName': g['groupName'] ?? 'Group',
            'cropName': g['cropName'] ?? widget.cropName,
            'groupQuantity': totalQty,
            'minPrice': g['minPriceExpected'] ?? '-',
            'status': 'pending',
            'type': 'retailer_group_request',
            'state': _selectedAddress?['state'],
            'district': _selectedAddress?['district'],
            'village': _selectedAddress?['village'],
            'loc': GeoPoint(
              _selectedAddress?['latitude'] ?? 0.0,
              _selectedAddress?['longitude'] ?? 0.0,
            ),
            'sentOn': FieldValue.serverTimestamp(),
          });

      _requestedGroups.add(groupId);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('✅ Group request sent')));
    } catch (e) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Error: $e')));
    } finally {
      setState(() => _sending = false);
    }
  }

  // ---------- CROPS TAB ----------
  Widget _buildCropsTab() {
    final stream = FirebaseFirestore.instance
        .collection('crops')
        .where('cropName', isEqualTo: widget.cropName)
        .snapshots();

    return StreamBuilder<QuerySnapshot>(
      stream: stream,
      builder: (context, snap) {
        if (!snap.hasData)
          return const Center(child: CircularProgressIndicator());

        final docs = snap.data!.docs;

        // filter out ordered or grouped crops
        final filtered = <QueryDocumentSnapshot>[];
        final base = _selectedAddress != null
            ? GeoPoint(
                (_selectedAddress!['latitude'] as num).toDouble(),
                (_selectedAddress!['longitude'] as num).toDouble(),
              )
            : _deviceGeo;

        for (var d in docs) {
          final data = d.data() as Map<String, dynamic>;

          if (data['orderPlaced'] == true) continue;

          final hasGroupId =
              data['groupId'] != null &&
              data['groupId'].toString().trim().isNotEmpty;
          final groupedFlag = data['grouped'] == true;
          if (hasGroupId || groupedFlag) continue;

          if (_nearbyCrops) {
            if (base == null) continue; // can't filter without base
            final loc = data['loc'] as GeoPoint?;
            if (loc == null) continue;
            final dist = _distanceKm(
              base.latitude,
              base.longitude,
              loc.latitude,
              loc.longitude,
            );
            if (dist <= 50.0) filtered.add(d);
          } else {
            filtered.add(d);
          }
        }

        if (filtered.isEmpty)
          return const Center(child: Text('No ungrouped crops available.'));

        return ListView.builder(
          itemCount: filtered.length,
          itemBuilder: (context, i) {
            final d = filtered[i];
            final data = d.data() as Map<String, dynamic>;
            final farmerName = data['farmerName'] ?? '';
            final qty = data['quantity']?.toString() ?? '-';
            final price = data['minPrice']?.toString() ?? '-';
            final village = data['village'] ?? '';
            final district = data['district'] ?? '';
            final state = data['state'] ?? '';
            final farmerId = data['farmerId'] ?? '';
            final cropId = d.id;
            final img = data['imageUrl'] ?? '';
            final loc = data['loc'] as GeoPoint?;
            double? dist;
            final baseGeo = _selectedAddress != null
                ? GeoPoint(
                    (_selectedAddress!['latitude'] as num).toDouble(),
                    (_selectedAddress!['longitude'] as num).toDouble(),
                  )
                : _deviceGeo;
            if (baseGeo != null && loc != null) {
              dist = _distanceKm(
                baseGeo.latitude,
                baseGeo.longitude,
                loc.latitude,
                loc.longitude,
              );
            }

            final already = _requestedCrops.contains(cropId);
            return Card(
              margin: const EdgeInsets.all(10),
              color: Colors.green.shade50,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (img.toString().isNotEmpty)
                    ClipRRect(
                      borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(12),
                      ),
                      child: Image.network(
                        img,
                        height: 130,
                        width: double.infinity,
                        fit: BoxFit.cover,
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.all(12.0),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                farmerName,
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              Text("Qty: $qty kg"),
                              Text("Min Price: ₹$price/kg"),
                              if (village.isNotEmpty)
                                Text("📍 $village, $district, $state"),
                              if (dist != null)
                                Text("${dist.toStringAsFixed(1)} km away"),
                            ],
                          ),
                        ),
                        ElevatedButton.icon(
                          onPressed: _sending || already
                              ? null
                              : () => _sendCropRequest(
                                  cropId: cropId,
                                  farmerId: farmerId,
                                ),
                          icon: const Icon(Icons.message),
                          label: Text(already ? "Requested" : "Send Request"),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: already
                                ? Colors.grey
                                : Colors.green.shade700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  // ---------- GROUPS TAB ----------
  Widget _buildGroupsTab() {
    final stream = FirebaseFirestore.instance
        .collection('groups')
        .where('cropName', isEqualTo: widget.cropName)
        .snapshots();

    return StreamBuilder<QuerySnapshot>(
      stream: stream,
      builder: (context, snap) {
        if (!snap.hasData)
          return const Center(child: CircularProgressIndicator());

        final docs = snap.data!.docs
            .where((e) => (e.data() as Map)['orderPlaced'] != true)
            .toList();

        final filtered = <QueryDocumentSnapshot>[];
        final base = _selectedAddress != null
            ? GeoPoint(
                (_selectedAddress!['latitude'] as num).toDouble(),
                (_selectedAddress!['longitude'] as num).toDouble(),
              )
            : _deviceGeo;

        for (var d in docs) {
          final data = d.data() as Map<String, dynamic>;
          final loc = data['creatorLocation'] as GeoPoint?;
          if (_nearbyGroups) {
            if (base == null) continue;
            if (loc == null) continue;
            final dist = _distanceKm(
              base.latitude,
              base.longitude,
              loc.latitude,
              loc.longitude,
            );
            if (dist <= 50.0) filtered.add(d);
          } else {
            filtered.add(d);
          }
        }

        if (filtered.isEmpty)
          return const Center(child: Text('No available groups found.'));

        return ListView.builder(
          itemCount: filtered.length,
          itemBuilder: (context, i) {
            final d = filtered[i];
            final data = d.data() as Map<String, dynamic>;
            final gid = d.id;
            final groupName = data['groupName'] ?? 'Group';
            final adminUid = data['creatorUid'] ?? '';
            final minPrice = data['minPriceExpected'] ?? '-';
            final village = data['village'] ?? '';
            final district = data['district'] ?? '';
            final state = data['state'] ?? '';
            final loc = data['creatorLocation'] as GeoPoint?;
            final already = _requestedGroups.contains(gid);

            return FutureBuilder<double>(
              future: _calculateGroupTotalQuantity(gid),
              builder: (context, qSnap) {
                final totalQty = qSnap.data ?? 0.0;
                return FutureBuilder<DocumentSnapshot>(
                  future: FirebaseFirestore.instance
                      .collection('users')
                      .doc(adminUid)
                      .get(),
                  builder: (context, adminSnap) {
                    String adminName = 'Admin';
                    if (adminSnap.hasData && adminSnap.data!.exists) {
                      adminName =
                          (adminSnap.data!.data()
                              as Map<String, dynamic>)['name'] ??
                          'Admin';
                    }

                    return Card(
                      margin: const EdgeInsets.all(10),
                      color: Colors.green.shade50,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text("Admin: $adminName"),
                                  Text(
                                    "Qty: ${totalQty.toStringAsFixed(1)} kg",
                                  ),
                                  Text("Min: ₹$minPrice/kg"),
                                  FutureBuilder<DocumentSnapshot>(
                                    future: FirebaseFirestore.instance
                                        .collection('crops')
                                        .doc(data['cropId'] ?? '')
                                        .get(),
                                    builder: (context, cropSnap) {
                                      if (!cropSnap.hasData ||
                                          !cropSnap.data!.exists)
                                        return const SizedBox.shrink();
                                      final cropData =
                                          cropSnap.data!.data()
                                              as Map<String, dynamic>? ??
                                          {};
                                      final v = cropData['village'] ?? '';
                                      final d = cropData['district'] ?? '';
                                      final s = cropData['state'] ?? '';
                                      if (v.isEmpty && d.isEmpty && s.isEmpty)
                                        return const SizedBox.shrink();
                                      return Text("📍 $v, $d, $s");
                                    },
                                  ),
                                ],
                              ),
                            ),
                            ElevatedButton.icon(
                              onPressed: _sending || already
                                  ? null
                                  : () => _sendGroupRequest(
                                      groupId: gid,
                                      adminUid: adminUid,
                                    ),
                              icon: const Icon(Icons.message),
                              label: Text(
                                already ? "Requested" : "Send Request",
                              ),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: already
                                    ? Colors.grey
                                    : Colors.orange.shade700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                );
              },
            );
          },
        );
      },
    );
  }

  // ---------- Toggle Row ----------
  Widget _toggleRow() {
    final idx = _tabController.index;
    return Container(
      color: Colors.green.shade50,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              idx == 0
                  ? 'Show nearby crops (≤50 km)'
                  : 'Show nearby groups (≤50 km)',
            ),
          ),
          if (_locInProgress)
            const SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          Switch(
            value: idx == 0 ? _nearbyCrops : _nearbyGroups,
            onChanged: (v) async {
              // If switching ON require selected address or allow detecting new address
              if (v) {
                if (_selectedAddress == null && _deviceGeo == null) {
                  // prompt user to select or detect address
                  final choose = await showDialog<bool>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      title: const Text('Select base address'),
                      content: const Text(
                        'Nearby filter requires a selected address. Choose one or detect your current location.',
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(ctx, false),
                          child: const Text('Cancel'),
                        ),
                        TextButton(
                          onPressed: () => Navigator.pop(ctx, true),
                          child: const Text('Select/Detect'),
                        ),
                      ],
                    ),
                  );
                  if (choose != true) {
                    // keep it off
                    setState(() {
                      if (idx == 0)
                        _nearbyCrops = false;
                      else
                        _nearbyGroups = false;
                    });
                    return;
                  }
                  // open selector (will allow detect if none)
                  await _showAddressSelector();
                  // if still null (user canceled) - don't enable
                  if (_selectedAddress == null && _deviceGeo == null) {
                    setState(() {
                      if (idx == 0)
                        _nearbyCrops = false;
                      else
                        _nearbyGroups = false;
                    });
                    return;
                  }
                }
              }
              setState(() {
                if (idx == 0)
                  _nearbyCrops = v;
                else
                  _nearbyGroups = v;
              });
            },
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.green.shade50,
      appBar: AppBar(
        backgroundColor: Colors.green.shade700,
        title: Text(widget.cropName),
        bottom: TabBar(
          controller: _tabController,
          tabs: const [
            Tab(text: 'Crops'),
            Tab(text: 'Grouped Crops'),
          ],
        ),
      ),
      body: Column(
        children: [
          _addressTile(),
          _toggleRow(),
          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: [_buildCropsTab(), _buildGroupsTab()],
            ),
          ),
        ],
      ),
    );
  }
}
