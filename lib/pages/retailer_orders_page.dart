import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

class RetailerOrdersPage extends StatefulWidget {
  const RetailerOrdersPage({Key? key}) : super(key: key);

  @override
  State<RetailerOrdersPage> createState() => _RetailerOrdersPageState();
}

class _RetailerOrdersPageState extends State<RetailerOrdersPage>
    with SingleTickerProviderStateMixin {
  final _auth = FirebaseAuth.instance;
  late TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
  }

  // 🔹 Real-time order stream for this retailer
  Stream<QuerySnapshot<Map<String, dynamic>>> _ordersStream() {
    final uid = _auth.currentUser?.uid;
    return FirebaseFirestore.instance
        .collection('orders')
        .doc(uid)
        .collection('retailer_orders')
        .orderBy('acceptedOn', descending: true)
        .snapshots();
  }

  // 🔹 Build each order card
  Widget _buildOrderCard(Map<String, dynamic> data, String id) {
    final cropName = data['cropName'] ?? 'Unknown';
    final isGroup = data['isGroup'] == true;
    final farmerId = data['farmerUid'] ?? '';
    final status = data['status'] ?? 'accepted';
    final acceptedOn = (data['acceptedOn'] as Timestamp?)?.toDate();
    final dateStr = acceptedOn != null
        ? "${acceptedOn.day}/${acceptedOn.month}/${acceptedOn.year}"
        : 'N/A';

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      elevation: 3,
      color: Colors.green.shade50,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      child: ListTile(
        leading: Icon(
          isGroup ? Icons.group : Icons.local_florist,
          color: Colors.green.shade800,
          size: 32,
        ),
        title: Text(
          cropName,
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(isGroup ? "Group Order" : "Individual Crop"),
            Text("Farmer ID: $farmerId"),
            Text(
              "Status: ${status.toUpperCase()}",
              style: TextStyle(
                color: status == 'completed'
                    ? Colors.blue
                    : Colors.green.shade700,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              "Accepted On: $dateStr",
              style: const TextStyle(color: Colors.black54, fontSize: 12),
            ),
          ],
        ),
        trailing: status == 'accepted'
            ? ElevatedButton.icon(
                onPressed: () async {
                  await FirebaseFirestore.instance
                      .collection('orders')
                      .doc(_auth.currentUser!.uid)
                      .collection('retailer_orders')
                      .doc(id)
                      .update({'status': 'completed'});

                  await FirebaseFirestore.instance
                      .collection('orders')
                      .doc(farmerId)
                      .collection('farmer_orders')
                      .where('linkedId', isEqualTo: data['linkedId'])
                      .limit(1)
                      .get()
                      .then((snap) {
                        if (snap.docs.isNotEmpty) {
                          snap.docs.first.reference.update({
                            'status': 'completed',
                          });
                        }
                      });

                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text("✅ Order marked as completed"),
                    ),
                  );
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.green.shade700,
                ),
                icon: const Icon(Icons.check),
                label: const Text("Mark Complete"),
              )
            : const Icon(Icons.verified, color: Colors.blue),
      ),
    );
  }

  // 🔹 Build filtered list of active or completed orders
  Widget _buildOrdersList(String type) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _ordersStream(),
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }

        if (!snap.hasData || snap.data!.docs.isEmpty) {
          return const Center(child: Text('No orders yet.'));
        }

        final docs = snap.data!.docs
            .where((d) => d.data()['status'] == type)
            .toList();

        if (docs.isEmpty) {
          return Center(
            child: Text(
              'No ${type == 'accepted' ? 'active' : 'completed'} orders yet.',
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
        title: const Text('My Orders 🧾'),
        backgroundColor: Colors.green.shade700,
        bottom: TabBar(
          controller: _tabController,
          tabs: const [
            Tab(text: 'Active Orders'),
            Tab(text: 'Completed Orders'),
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
