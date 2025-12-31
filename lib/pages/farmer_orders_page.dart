import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

class FarmerOrdersPage extends StatefulWidget {
  const FarmerOrdersPage({Key? key}) : super(key: key);

  @override
  State<FarmerOrdersPage> createState() => _FarmerOrdersPageState();
}

class _FarmerOrdersPageState extends State<FarmerOrdersPage>
    with SingleTickerProviderStateMixin {
  final _auth = FirebaseAuth.instance;
  late TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
  }

  Stream<QuerySnapshot<Map<String, dynamic>>> _ordersStream() {
    final uid = _auth.currentUser?.uid;
    return FirebaseFirestore.instance
        .collection('orders')
        .doc(uid)
        .collection('farmer_orders')
        .orderBy('acceptedOn', descending: true)
        .snapshots();
  }

  // 🧾 Build each order card
  Widget _buildOrderCard(Map<String, dynamic> data, String id) {
    final cropName = data['cropName'] ?? 'Unknown';
    final isGroup = data['isGroup'] == true;
    final retailerId = data['retailerUid'] ?? '';
    final status = data['status'] ?? 'accepted';
    final acceptedOn = (data['acceptedOn'] as Timestamp?)?.toDate();
    final dateStr = acceptedOn != null
        ? "${acceptedOn.day}/${acceptedOn.month}/${acceptedOn.year}"
        : 'N/A';

    return FutureBuilder<DocumentSnapshot>(
      future: FirebaseFirestore.instance
          .collection('users')
          .doc(retailerId)
          .get(),
      builder: (context, snapshot) {
        final retailerData =
            snapshot.data?.data() as Map<String, dynamic>? ?? {};
        final retailerName = retailerData['name'] ?? 'Retailer';
        final retailerPhone = retailerData['phone'] ?? 'N/A';
        final retailerEmail = retailerData['email'] ?? 'N/A';

        return Card(
          margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          elevation: 3,
          color: Colors.green.shade50,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
          child: Padding(
            padding: const EdgeInsets.all(12.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      isGroup ? Icons.groups : Icons.local_florist,
                      color: Colors.green.shade800,
                      size: 30,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        cropName,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: status == 'completed'
                            ? Colors.blue.shade600
                            : Colors.green.shade600,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        status == 'completed' ? "Completed" : "Active",
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ],
                ),
                const Divider(height: 20, thickness: 1),
                Row(
                  children: [
                    const Icon(Icons.person, color: Colors.green),
                    const SizedBox(width: 6),
                    Text(
                      retailerName,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    const Icon(Icons.phone, color: Colors.green),
                    const SizedBox(width: 6),
                    Text(retailerPhone),
                  ],
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    const Icon(Icons.email_outlined, color: Colors.green),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        retailerEmail,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    const Icon(Icons.calendar_today, color: Colors.green),
                    const SizedBox(width: 6),
                    Text("Accepted On: $dateStr"),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  // 🧱 Build list of orders (active/completed)
  Widget _buildOrdersList(String type) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _ordersStream(),
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }

        if (!snap.hasData || snap.data!.docs.isEmpty) {
          return const Center(child: Text("No orders yet."));
        }

        final docs = snap.data!.docs
            .where((d) => d.data()['status'] == type)
            .toList();

        if (docs.isEmpty) {
          return Center(
            child: Text(
              "No ${type == 'accepted' ? 'active' : 'completed'} orders yet.",
            ),
          );
        }

        return ListView.builder(
          itemCount: docs.length,
          itemBuilder: (context, i) {
            final data = docs[i].data();
            return _buildOrderCard(data, docs[i].id);
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.green.shade50,
      appBar: AppBar(
        title: const Text("My Orders 📦"),
        backgroundColor: Colors.green.shade700,
        bottom: TabBar(
          controller: _tabController,
          tabs: const [
            Tab(text: "Active Orders"),
            Tab(text: "Completed Orders"),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [_buildOrdersList('accepted'), _buildOrdersList('completed')],
      ),
    );
  }
}
