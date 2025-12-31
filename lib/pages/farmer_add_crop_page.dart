//farmer_add_crop_page.dart
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:geolocator/geolocator.dart';
import 'package:geocoding/geocoding.dart';
import 'package:flutter/services.dart' show rootBundle;

class FarmerAddCropPage extends StatefulWidget {
  const FarmerAddCropPage({Key? key}) : super(key: key);

  @override
  State<FarmerAddCropPage> createState() => _FarmerAddCropPageState();
}

class _FarmerAddCropPageState extends State<FarmerAddCropPage> {
  final _formKey = GlobalKey<FormState>();
  final TextEditingController _quantityController = TextEditingController();
  final TextEditingController _priceController = TextEditingController();

  File? _imageFile;
  bool _isUploading = false;
  Map<String, dynamic>? _farmerData;
  Map<String, dynamic>? _selectedAddress;

  List<Map<String, dynamic>> _allCrops = [];
  List<Map<String, dynamic>> _filteredCrops = [];
  String? _selectedCropName;
  String? _selectedCropType;

  @override
  void initState() {
    super.initState();
    _fetchFarmerData();
    _loadAllowedCrops();
  }

  Future<void> _fetchFarmerData() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user != null) {
      final doc = await FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .get();
      if (doc.exists) setState(() => _farmerData = doc.data());
    }
  }

  Future<void> _loadAllowedCrops() async {
    final String response = await rootBundle.loadString(
      'assets/crops_list.json',
    );
    final data = json.decode(response) as List;
    setState(() {
      _allCrops = data.map((e) => Map<String, dynamic>.from(e)).toList();
      _filteredCrops = _allCrops;
    });
  }

  void _filterCrops(String query) {
    setState(() {
      if (query.isEmpty) {
        _filteredCrops = _allCrops;
      } else {
        _filteredCrops = _allCrops
            .where(
              (crop) => crop['cropName'].toString().toLowerCase().contains(
                query.toLowerCase(),
              ),
            )
            .toList();
      }
    });
  }

  Future<void> _pickImage() async {
    final picker = ImagePicker();
    final picked = await picker.pickImage(source: ImageSource.gallery);
    if (picked != null) setState(() => _imageFile = File(picked.path));
  }

  /// 📍 Detect current location and create a new address
  Future<void> _detectAndSaveAddress() async {
    try {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Detecting your location...")),
      );

      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }

      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("Location permission denied")),
        );
        return;
      }

      // Get precise location
      final pos = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
      );

      // Get address data
      final placemarks = await placemarkFromCoordinates(
        pos.latitude,
        pos.longitude,
      );
      if (placemarks.isEmpty) throw Exception("Unable to detect address");

      final place = placemarks.first;

      // 🌾 Extract fields safely
      String state = place.administrativeArea ?? "";
      String district = place.subAdministrativeArea?.trim().isNotEmpty == true
          ? place.subAdministrativeArea!
          : (place.locality ?? "");
      String village = place.subLocality?.trim().isNotEmpty == true
          ? place.subLocality!
          : (place.locality ?? place.name ?? "");

      // 🧹 Clean duplicates (e.g., Vijayawada repeating)
      if (district.toLowerCase() == village.toLowerCase()) {
        village = "";
      }

      // 🧩 Construct cleaned address
      final address = {
        "state": state.trim(),
        "district": district.trim(),
        "village": village.isEmpty ? district.trim() : village.trim(),
        "latitude": pos.latitude,
        "longitude": pos.longitude,
        "createdOn": FieldValue.serverTimestamp(),
      };

      final uid = FirebaseAuth.instance.currentUser!.uid;
      await FirebaseFirestore.instance
          .collection("users")
          .doc(uid)
          .collection("addresses")
          .add(address);

      setState(() => _selectedAddress = address);

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            "✅ Address Saved: ${address['village']}, ${address['district']}, ${address['state']}",
          ),
        ),
      );
    } catch (e) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text("Error: $e")));
    }
  }

  /// 🏡 Show saved addresses in dialog
  Future<void> _showAddressSelector() async {
    final uid = FirebaseAuth.instance.currentUser!.uid;
    final snap = await FirebaseFirestore.instance
        .collection("users")
        .doc(uid)
        .collection("addresses")
        .orderBy("createdOn", descending: true)
        .get();

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text("Select Address"),
        content: SizedBox(
          height: 300,
          width: double.maxFinite,
          child: ListView(
            children: [
              for (var doc in snap.docs)
                ListTile(
                  leading: const Icon(Icons.location_on, color: Colors.green),
                  title: Text(doc['village'] ?? "Unknown"),
                  subtitle: Text(
                    "${doc['district'] ?? ''}, ${doc['state'] ?? ''}",
                  ),
                  onTap: () {
                    setState(() => _selectedAddress = doc.data());
                    Navigator.pop(context);
                  },
                ),
              const Divider(),
              ListTile(
                leading: const Icon(
                  Icons.add_location_alt,
                  color: Colors.orange,
                ),
                title: const Text("Add New Address"),
                onTap: () async {
                  Navigator.pop(context);
                  await _detectAndSaveAddress();
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _uploadCrop() async {
    if (_selectedCropName == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Please select a crop 🌾')));
      return;
    }

    if (!_formKey.currentState!.validate()) return;
    if (_imageFile == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Please select an image')));
      return;
    }

    if (_selectedAddress == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Please select or add an address")),
      );
      return;
    }

    setState(() => _isUploading = true);

    try {
      final user = FirebaseAuth.instance.currentUser!;
      final ref = FirebaseStorage.instance.ref().child(
        'crop_images/${DateTime.now().millisecondsSinceEpoch}.jpg',
      );
      await ref.putFile(_imageFile!);
      final imageUrl = await ref.getDownloadURL();

      await FirebaseFirestore.instance.collection('crops').add({
        'farmerId': user.uid,
        'farmerName': _farmerData?['name'] ?? '',
        'farmerContact': _farmerData?['phone'] ?? '',
        'cropName': _selectedCropName ?? '',
        'cropType': _selectedCropType ?? '',
        'quantity': _quantityController.text.trim(),
        'minPrice': _priceController.text.trim(),
        'imageUrl': imageUrl,
        'timestamp': FieldValue.serverTimestamp(),
        'state': _selectedAddress?['state'] ?? '',
        'district': _selectedAddress?['district'] ?? '',
        'village': _selectedAddress?['village'] ?? '',
        'loc': GeoPoint(
          _selectedAddress?['latitude'] ?? 0.0,
          _selectedAddress?['longitude'] ?? 0.0,
        ),
      });

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('✅ Crop added successfully!')),
      );

      _quantityController.clear();
      _priceController.clear();
      setState(() {
        _imageFile = null;
        _selectedAddress = null;
        _selectedCropName = null;
        _selectedCropType = null;
      });
    } catch (e) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Error: $e')));
    } finally {
      setState(() => _isUploading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.green.shade50,
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            pinned: true,
            backgroundColor: Colors.green.shade700,
            expandedHeight: 110,
            flexibleSpace: FlexibleSpaceBar(
              titlePadding: const EdgeInsets.only(left: 16, bottom: 16),
              title: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  const Text(
                    "Add Your Crop 🌾",
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 18,
                      color: Colors.white,
                    ),
                  ),
                  if (_farmerData != null)
                    Text(
                      "👋 Welcome, ${_farmerData!['name']}",
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 13,
                      ),
                    ),
                ],
              ),
            ),
          ),

          // 🔍 Search bar
          SliverPersistentHeader(
            pinned: true,
            delegate: _StickySearchBar(
              child: Container(
                color: Colors.green.shade50,
                padding: const EdgeInsets.all(12),
                child: TextField(
                  onChanged: _filterCrops,
                  decoration: InputDecoration(
                    hintText: 'Search crop name...',
                    prefixIcon: const Icon(Icons.search, color: Colors.green),
                    filled: true,
                    fillColor: Colors.white,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
            ),
          ),

          // 🌾 Crop grid
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3,
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                  childAspectRatio: 1,
                ),
                itemCount: _filteredCrops.length,
                itemBuilder: (context, i) {
                  final crop = _filteredCrops[i];
                  final isSelected = _selectedCropName == crop['cropName'];
                  return GestureDetector(
                    onTap: () => setState(() {
                      _selectedCropName = crop['cropName'];
                      _selectedCropType = crop['category'];
                    }),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      decoration: BoxDecoration(
                        color: isSelected
                            ? Colors.green.shade100
                            : Colors.white,
                        border: Border.all(
                          color: isSelected
                              ? Colors.green
                              : Colors.grey.shade300,
                          width: 2,
                        ),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Image.asset(crop['image'], height: 40),
                          const SizedBox(height: 8),
                          Text(
                            crop['cropName'],
                            style: TextStyle(
                              color: isSelected
                                  ? Colors.green.shade800
                                  : Colors.black,
                              fontWeight: FontWeight.w600,
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ),

          // 📋 Crop form
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Form(
                key: _formKey,
                child: Column(
                  children: [
                    if (_selectedCropName != null)
                      Chip(
                        backgroundColor: _selectedCropType == 'Non-Perishable'
                            ? Colors.green.shade200
                            : Colors.orange.shade200,
                        label: Text("$_selectedCropName ($_selectedCropType)"),
                      ),
                    const SizedBox(height: 15),
                    TextFormField(
                      controller: _quantityController,
                      decoration: const InputDecoration(
                        labelText: "Quantity (kg)",
                        border: OutlineInputBorder(),
                        prefixIcon: Icon(Icons.scale),
                      ),
                      keyboardType: TextInputType.number,
                      validator: (v) => v!.isEmpty ? "Enter quantity" : null,
                    ),
                    const SizedBox(height: 15),
                    TextFormField(
                      controller: _priceController,
                      decoration: const InputDecoration(
                        labelText: "Minimum Price (₹/kg)",
                        border: OutlineInputBorder(),
                        prefixIcon: Icon(Icons.currency_rupee),
                      ),
                      keyboardType: TextInputType.number,
                      validator: (v) => v!.isEmpty ? "Enter price" : null,
                    ),
                    const SizedBox(height: 15),

                    // 🏡 Address selection
                    ListTile(
                      tileColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      leading: const Icon(
                        Icons.location_on,
                        color: Colors.green,
                      ),
                      title: Text(
                        _selectedAddress == null
                            ? "Select Address"
                            : "${_selectedAddress!['village']}, ${_selectedAddress!['district']}, ${_selectedAddress!['state']}",
                      ),
                      trailing: const Icon(
                        Icons.chevron_right,
                        color: Colors.green,
                      ),
                      onTap: _showAddressSelector,
                    ),

                    const SizedBox(height: 20),
                    GestureDetector(
                      onTap: _pickImage,
                      child: Container(
                        height: 180,
                        width: double.infinity,
                        decoration: BoxDecoration(
                          border: Border.all(color: Colors.green),
                          borderRadius: BorderRadius.circular(12),
                          color: Colors.green.shade50,
                        ),
                        child: _imageFile == null
                            ? const Center(
                                child: Text("Tap to select crop image"),
                              )
                            : Image.file(_imageFile!, fit: BoxFit.cover),
                      ),
                    ),
                    const SizedBox(height: 25),
                    ElevatedButton(
                      onPressed: _isUploading ? null : _uploadCrop,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.green,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                          vertical: 14,
                          horizontal: 60,
                        ),
                      ),
                      child: _isUploading
                          ? const CircularProgressIndicator(color: Colors.white)
                          : const Text(
                              "Upload Crop",
                              style: TextStyle(fontSize: 18),
                            ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StickySearchBar extends SliverPersistentHeaderDelegate {
  final Widget child;
  _StickySearchBar({required this.child});

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) => child;

  @override
  double get maxExtent => 70;
  @override
  double get minExtent => 70;
  @override
  bool shouldRebuild(_StickySearchBar oldDelegate) => false;
}
