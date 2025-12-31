// retailer_dashboard_screen.dart
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:firebase_auth/firebase_auth.dart';
import 'retailer_crop_details_page.dart';
import 'retailer_profile_page.dart';
import 'role_selection_page.dart';
import 'retailer_requests_page.dart';
import 'orders_page.dart';
import 'retailer_requirement_page.dart'; // ✅ NEW IMPORT

class RetailerDashboardScreen extends StatefulWidget {
  const RetailerDashboardScreen({Key? key}) : super(key: key);

  @override
  State<RetailerDashboardScreen> createState() =>
      _RetailerDashboardScreenState();
}

class _RetailerDashboardScreenState extends State<RetailerDashboardScreen> {
  List<Map<String, dynamic>> _allCrops = [];
  List<Map<String, dynamic>> _filtered = [];
  bool _loading = false;
  final _auth = FirebaseAuth.instance;
  final TextEditingController _searchController = TextEditingController();

  int _selectedIndex = 0; // 👇 controls bottom navigation index

  @override
  void initState() {
    super.initState();
    _loadCropsList();
  }

  Future<void> _loadCropsList() async {
    setState(() => _loading = true);
    try {
      final String s = await rootBundle.loadString('assets/crops_list.json');
      final data = json.decode(s) as List;
      _allCrops = data.map((e) => Map<String, dynamic>.from(e)).toList();
      _filtered = List.from(_allCrops);
    } catch (e) {
      _allCrops = [];
      _filtered = [];
    } finally {
      setState(() => _loading = false);
    }
  }

  void _filter(String q) {
    final low = q.trim().toLowerCase();
    setState(() {
      _filtered = _allCrops.where((c) {
        final n = (c['cropName'] ?? '').toString().toLowerCase();
        return n.contains(low);
      }).toList();
    });
  }

  void _logout() async {
    await _auth.signOut();
    if (!mounted) return;
    Navigator.pushAndRemoveUntil(
      context,
      MaterialPageRoute(builder: (_) => const RoleSelectionPage()),
      (_) => false,
    );
  }

  void _openProfile() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const RetailerProfilePage()),
    );
  }

  Widget _buildCropDashboard() {
    return SafeArea(
      child: CustomScrollView(
        slivers: [
          // Info banner
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(12.0),
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.green.shade100),
                  boxShadow: const [
                    BoxShadow(
                      color: Colors.black12,
                      blurRadius: 4,
                      offset: Offset(0, 1),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    const Icon(Icons.info_outline, color: Colors.green),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        '🌾 Crops we support for direct purchase from farmers',
                        style: TextStyle(
                          color: Colors.green.shade800,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),

          // Search bar
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: TextField(
                controller: _searchController,
                onChanged: _filter,
                decoration: InputDecoration(
                  hintText: 'Search crop name...',
                  prefixIcon: const Icon(Icons.search, color: Colors.green),
                  filled: true,
                  fillColor: Colors.white,
                  contentPadding: const EdgeInsets.symmetric(
                    vertical: 12,
                    horizontal: 8,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
          ),

          // Grid view of crops
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            sliver: _loading
                ? const SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.symmetric(vertical: 40),
                      child: Center(child: CircularProgressIndicator()),
                    ),
                  )
                : SliverGrid(
                    delegate: SliverChildBuilderDelegate((ctx, i) {
                      final crop = _filtered[i];
                      final name = crop['cropName'] ?? 'Crop';
                      final image = (crop['image'] ?? crop['imageUrl'] ?? '')
                          .toString()
                          .trim();

                      // Defensive UI: ensure content doesn't overflow by constraining image/text
                      return GestureDetector(
                        onTap: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) =>
                                  RetailerCropDetailsPage(cropName: name),
                            ),
                          );
                        },
                        child: Card(
                          elevation: 3,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Container(
                            padding: const EdgeInsets.all(8),
                            // Use Column with flexible children so content adapts height
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                // Constraint the image height to avoid overflow on small devices
                                SizedBox(
                                  height: 56,
                                  child: Center(
                                    child: () {
                                      if (image.isEmpty) {
                                        return const Icon(
                                          Icons.image_not_supported,
                                          size: 44,
                                          color: Colors.green,
                                        );
                                      }
                                      if (image.startsWith('assets/')) {
                                        return Image.asset(
                                          image,
                                          height: 56,
                                          fit: BoxFit.contain,
                                          errorBuilder: (context, _, __) =>
                                              const Icon(
                                                Icons.broken_image,
                                                size: 44,
                                                color: Colors.green,
                                              ),
                                        );
                                      }
                                      // treat as network url
                                      return Image.network(
                                        image,
                                        height: 56,
                                        fit: BoxFit.contain,
                                        errorBuilder:
                                            (context, error, stackTrace) =>
                                                const Icon(
                                                  Icons.broken_image,
                                                  size: 44,
                                                  color: Colors.green,
                                                ),
                                        loadingBuilder:
                                            (context, child, progress) {
                                              if (progress == null)
                                                return child;
                                              return const SizedBox(
                                                height: 44,
                                                width: 44,
                                                child: Center(
                                                  child:
                                                      CircularProgressIndicator(),
                                                ),
                                              );
                                            },
                                      );
                                    }(),
                                  ),
                                ),

                                const SizedBox(height: 8),

                                // Crop name - allow wrapping but limit lines to prevent overflow
                                Flexible(
                                  fit: FlexFit.loose,
                                  child: Text(
                                    name,
                                    textAlign: TextAlign.center,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    }, childCount: _filtered.length),
                    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 3,
                      mainAxisSpacing: 12,
                      crossAxisSpacing: 12,
                      // reduce childAspectRatio so items have slightly more vertical room
                      childAspectRatio: 0.88,
                    ),
                  ),
          ),
          // Give some bottom spacing so bottom nav doesn't overlap last items
          const SliverToBoxAdapter(child: SizedBox(height: 24)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // 4 tabs: Crops, Requests, Orders, Requirement
    final List<Widget> _pages = [
      _buildCropDashboard(),
      const RetailerRequestsPage(),
      const OrdersPage(userRole: "retailer"),
      const RetailerRequirementPage(), // ✅ new tab added
    ];

    return Scaffold(
      backgroundColor: Colors.green.shade50,
      appBar: AppBar(
        backgroundColor: Colors.green.shade700,
        centerTitle: true,
        title: const Text('Retailer Dashboard 🛒'),
        actions: [
          IconButton(
            onPressed: _openProfile,
            icon: const Icon(Icons.person_outline),
            tooltip: "Profile",
          ),
          IconButton(
            onPressed: _logout,
            icon: const Icon(Icons.logout),
            tooltip: "Logout",
          ),
        ],
      ),
      body: _pages[_selectedIndex],

      // ✅ Bottom Navigation Bar (4 tabs)
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: _selectedIndex,
        onTap: (index) => setState(() => _selectedIndex = index),
        backgroundColor: Colors.green.shade100,
        selectedItemColor: Colors.green.shade700,
        unselectedItemColor: Colors.grey.shade700,
        type: BottomNavigationBarType.fixed,
        items: const [
          BottomNavigationBarItem(
            icon: Icon(Icons.local_florist),
            label: "Crops",
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.mail_outline),
            label: "Requests",
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.shopping_cart),
            label: "My Orders",
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.assignment_add),
            label: "Requirement",
          ),
        ],
      ),
    );
  }
}
