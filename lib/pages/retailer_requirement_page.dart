// retailer_requirement_page.dart
import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:geolocator/geolocator.dart';
import 'package:geocoding/geocoding.dart';

class RetailerRequirementPage extends StatefulWidget {
  const RetailerRequirementPage({Key? key}) : super(key: key);

  @override
  State<RetailerRequirementPage> createState() =>
      _RetailerRequirementPageState();
}

class _RetailerRequirementPageState extends State<RetailerRequirementPage> {
  final _auth = FirebaseAuth.instance;
  final _formKey = GlobalKey<FormState>();

  List<String> _cropNames = [];
  String? _selectedCrop;

  final TextEditingController _qtyController = TextEditingController();
  final TextEditingController _priceController = TextEditingController();

  // Selected/saved address (same structure used in AddCrop page)
  Map<String, dynamic>? _selectedAddress;

  GeoPoint? _deviceLoc;
  bool _detecting = false;
  bool _saving = false;

  // load crop names
  @override
  void initState() {
    super.initState();
    _loadCropNames();
  }

  Future<void> _loadCropNames() async {
    try {
      final data =
          json.decode(await rootBundle.loadString('assets/crops_list.json'))
              as List;
      setState(() {
        _cropNames = data.map((e) => e['cropName'].toString()).toSet().toList()
          ..sort();
      });
    } catch (e) {
      debugPrint("Error loading crops list: $e");
    }
  }

  bool _isIndiaPlacemark(Placemark p) {
    final country = (p.country ?? '').toLowerCase();
    final code = (p.isoCountryCode ?? '').toUpperCase();
    return country.contains('india') || code == 'IN';
  }

  // Detect & save address (same behavior as farmer Add Crop page)
  Future<void> _detectAndSaveAddress() async {
    try {
      setState(() => _detecting = true);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Detecting your location...")),
      );

      if (!await Geolocator.isLocationServiceEnabled()) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Please enable location services')),
        );
        setState(() => _detecting = false);
        return;
      }

      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Location permission denied')),
        );
        setState(() => _detecting = false);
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
        throw Exception('Unable to detect address');
      }

      final place = placemarks.first;
      if (!_isIndiaPlacemark(place)) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Detected location is outside India.')),
        );
        setState(() => _detecting = false);
        return;
      }

      String state = place.administrativeArea ?? "";
      String district = place.subAdministrativeArea?.trim().isNotEmpty == true
          ? place.subAdministrativeArea!
          : (place.locality ?? "");
      String village = place.subLocality?.trim().isNotEmpty == true
          ? place.subLocality!
          : (place.locality ?? place.name ?? "");
      if (district.toLowerCase() == village.toLowerCase()) village = "";

      final address = {
        'state': state.trim(),
        'district': district.trim(),
        'village': village.isEmpty ? district.trim() : village.trim(),
        'latitude': pos.latitude,
        'longitude': pos.longitude,
        'createdOn': FieldValue.serverTimestamp(),
      };

      final uid = _auth.currentUser!.uid;
      // save under users/<uid>/addresses
      await FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .collection('addresses')
          .add(address);

      setState(() {
        _selectedAddress = address;
        _deviceLoc = GeoPoint(pos.latitude, pos.longitude);
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            "✅ Address saved: ${address['village']}, ${address['district']}, ${address['state']}",
          ),
        ),
      );
    } catch (e) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Error detecting location: $e')));
    } finally {
      setState(() => _detecting = false);
    }
  }

  // Show saved addresses + detect option (same pattern)
  Future<void> _showAddressSelector() async {
    final uid = _auth.currentUser!.uid;
    final snap = await FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .collection('addresses')
        .orderBy('createdOn', descending: true)
        .get();

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Select Address'),
        content: SizedBox(
          height: 340,
          width: double.maxFinite,
          child: ListView(
            children: [
              for (var doc in snap.docs)
                ListTile(
                  leading: const Icon(Icons.location_on, color: Colors.green),
                  title: Text(doc['village'] ?? 'Unknown'),
                  subtitle: Text(
                    '${doc['district'] ?? ''}, ${doc['state'] ?? ''}',
                  ),
                  onTap: () {
                    setState(() {
                      _selectedAddress = {
                        'state': doc['state'] ?? '',
                        'district': doc['district'] ?? '',
                        'village': doc['village'] ?? '',
                        'latitude': doc['latitude'] ?? 0.0,
                        'longitude': doc['longitude'] ?? 0.0,
                        'createdOn': doc['createdOn'],
                      };
                      _deviceLoc = GeoPoint(
                        (doc['latitude'] as num?)?.toDouble() ?? 0.0,
                        (doc['longitude'] as num?)?.toDouble() ?? 0.0,
                      );
                    });
                    Navigator.pop(context);
                  },
                ),
              const Divider(),
              ListTile(
                leading: const Icon(
                  Icons.add_location_alt,
                  color: Colors.orange,
                ),
                title: const Text('Add New Address (Detect)'),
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
            ? 'Select Address'
            : '${_selectedAddress!['village']}, ${_selectedAddress!['district']}, ${_selectedAddress!['state']}',
      ),
      trailing: const Icon(Icons.chevron_right, color: Colors.green),
      onTap: _showAddressSelector,
    );
  }

  // Save requirement — requires selected address (Option A)
  Future<void> _saveRequirement() async {
    if (!_formKey.currentState!.validate()) return;

    if (_selectedAddress == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please select or detect an address first 📍'),
        ),
      );
      return;
    }

    setState(() => _saving = true);
    try {
      final uid = _auth.currentUser!.uid;
      final data = {
        'cropName': _selectedCrop,
        'quantity': _qtyController.text,
        'price': _priceController.text,
        'state': _selectedAddress!['state'] ?? '',
        'district': _selectedAddress!['district'] ?? '',
        'village': _selectedAddress!['village'] ?? '',
        'geoLoc':
            _deviceLoc ??
            GeoPoint(
              (_selectedAddress!['latitude'] as num?)?.toDouble() ?? 0.0,
              (_selectedAddress!['longitude'] as num?)?.toDouble() ?? 0.0,
            ),
        'createdAt': FieldValue.serverTimestamp(),
        'status': 'open',
      };

      await FirebaseFirestore.instance
          .collection('requirements')
          .doc(uid)
          .collection('entries')
          .add(data);

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('✅ Requirement added successfully!')),
      );

      _formKey.currentState!.reset();
      setState(() {
        _selectedCrop = null;
        _selectedAddress = null;
        _deviceLoc = null;
        _qtyController.clear();
        _priceController.clear();
      });
    } catch (e) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Error saving requirement: $e')));
    } finally {
      setState(() => _saving = false);
    }
  }

  @override
  void dispose() {
    _qtyController.dispose();
    _priceController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.green.shade50,
      appBar: AppBar(
        backgroundColor: Colors.green.shade700,
        title: const Text('Add Requirement 🧾'),
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Crop Name',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 6),
                DropdownButtonFormField<String>(
                  value: _selectedCrop,
                  items: _cropNames
                      .map((e) => DropdownMenuItem(value: e, child: Text(e)))
                      .toList(),
                  onChanged: (v) => setState(() => _selectedCrop = v),
                  decoration: const InputDecoration(
                    filled: true,
                    fillColor: Colors.white,
                    border: OutlineInputBorder(),
                  ),
                  validator: (v) => v == null ? 'Select a crop' : null,
                ),
                const SizedBox(height: 16),

                TextFormField(
                  controller: _qtyController,
                  decoration: const InputDecoration(
                    labelText: 'Quantity Needed (kg)',
                    border: OutlineInputBorder(),
                    filled: true,
                    fillColor: Colors.white,
                  ),
                  keyboardType: TextInputType.number,
                  validator: (v) =>
                      v == null || v.isEmpty ? 'Enter quantity' : null,
                ),
                const SizedBox(height: 16),

                TextFormField(
                  controller: _priceController,
                  decoration: const InputDecoration(
                    labelText: 'Expected Price (₹/kg)',
                    border: OutlineInputBorder(),
                    filled: true,
                    fillColor: Colors.white,
                  ),
                  keyboardType: TextInputType.number,
                  validator: (v) =>
                      v == null || v.isEmpty ? 'Enter price' : null,
                ),
                const SizedBox(height: 16),

                const Text(
                  'Address',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 6),
                _addressTile(),
                const SizedBox(height: 16),

                const SizedBox(height: 24),
                Center(
                  child: ElevatedButton.icon(
                    icon: const Icon(Icons.save),
                    label: _saving
                        ? const Text('Saving...')
                        : const Text('Submit Requirement'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.green.shade700,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 24,
                        vertical: 14,
                      ),
                    ),
                    onPressed: _saving ? null : _saveRequirement,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  _selectedAddress == null
                      ? 'No address selected.'
                      : 'Selected: ${_selectedAddress!['village']}, ${_selectedAddress!['district']}, ${_selectedAddress!['state']}',
                  style: const TextStyle(color: Colors.black54),
                ),
                const SizedBox(height: 20),
                TextButton.icon(
                  onPressed: _detecting ? null : _detectAndSaveAddress,
                  icon: const Icon(Icons.my_location),
                  label: _detecting
                      ? const Text('Detecting...')
                      : const Text('Detect & Save Current Location'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
