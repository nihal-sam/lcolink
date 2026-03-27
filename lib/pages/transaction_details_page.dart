import 'package:flutter/material.dart';

class TransactionDetailsPage extends StatelessWidget {
  final Map<String, dynamic> transactionData;

  const TransactionDetailsPage({super.key, required this.transactionData});

  @override
  Widget build(BuildContext context) {
    // --- 1. PARSE DATA FROM JSON STRUCTURE ---
    final customer = transactionData['customer'] ?? {};
    final String status = transactionData['status'] ?? "Pending";
    final dynamic detailData = transactionData['detail'];
    final dynamic packageData = transactionData['package']; // Extract Package Data

    // Status Color Logic
    Color statusColor;
    IconData statusIcon;
    if (status.toLowerCase() == "active" || status.toLowerCase() == "success") {
      statusColor = Colors.green;
      statusIcon = Icons.check_circle;
    } else if (status.toLowerCase() == "f.l" || status.toLowerCase() == "disconnected") {
      statusColor = Colors.red;
      statusIcon = Icons.cancel;
    } else {
      statusColor = Colors.orange;
      statusIcon = Icons.access_time_filled;
    }

    return Scaffold(
      backgroundColor: const Color(0xFFFFF0A1),
      appBar: AppBar(
        title: const Text("Account Details", style: TextStyle(fontFamily: 'Sora', fontWeight: FontWeight.bold, color: Colors.black)),
        backgroundColor: const Color(0xFFFFD600),
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios, color: Colors.black, size: 20),
          onPressed: () => Navigator.pop(context),
        ),
        centerTitle: true,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            // --- STATUS CARD ---
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 25, horizontal: 20),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
                boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.05), blurRadius: 10, offset: const Offset(0, 4))],
                border: Border.all(color: statusColor.withOpacity(0.2), width: 1.5),
              ),
              child: Column(
                children: [
                  Icon(statusIcon, color: statusColor, size: 45),
                  const SizedBox(height: 10),
                  Text(
                    "₹ ${transactionData['payment']}",
                    style: TextStyle(fontSize: 32, fontWeight: FontWeight.w800, color: statusColor, fontFamily: 'Sora'),
                  ),
                  const SizedBox(height: 5),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                    decoration: BoxDecoration(color: statusColor.withOpacity(0.1), borderRadius: BorderRadius.circular(20)),
                    child: Text(
                      status.toUpperCase(),
                      style: TextStyle(color: statusColor, fontWeight: FontWeight.bold, letterSpacing: 1.2, fontSize: 12),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),

            // --- ACCOUNT INFO ---
            _buildInfoCard("Account Info", [
              _buildRow("MSO / Type", transactionData['type'] ?? "-"),
              _buildRow("Smartcard / Ref", transactionData['receipt'] ?? "-"), // Mapped from Smartcard
              _buildRow("Account ID", "${transactionData['id'] ?? '-'}"),
              _buildRow("Created", _formatDate(transactionData['created_at'])),
            ]),
            const SizedBox(height: 15),

            // --- PACKAGE DETAILS (If Available) ---
            if (packageData != null && packageData is Map)
              Padding(
                padding: const EdgeInsets.only(bottom: 15),
                child: _buildInfoCard("Package Details", [
                  _buildRow("Plan Name", packageData['package'] ?? "-", isBold: true),
                  if (packageData['pack_detail'] != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8.0),
                      child: Text(
                        packageData['pack_detail'].toString().replaceAll(',', ', '), // Add spacing
                        style: TextStyle(fontSize: 11, color: Colors.grey[700], height: 1.4, fontFamily: 'Sora'),
                      ),
                    )
                ]),
              ),

            // --- CUSTOMER INFO ---
            _buildInfoCard("Customer Info", [
              _buildRow("Name", customer['name'] ?? "-"),
              _buildRow("Customer Code", "${customer['id'] ?? '-'}"),
              _buildRow("Mobile", "${customer['mobile'] ?? '-'}"),
            ]),
            const SizedBox(height: 15),

            // --- BREAKDOWN (Dues/Pays/Cons) ---
            if (detailData is Map)
              _buildDuesBreakdown(detailData)
            else
              const Center(child: Text("No allocation details available", style: TextStyle(color: Colors.grey))),

            const SizedBox(height: 40),
          ],
        ),
      ),
    );
  }

  Widget _buildDuesBreakdown(Map<dynamic, dynamic> detail) {
    // Parse the lists from the specific JSON structure provided
    List<dynamic> dues = detail['dues'] ?? [];
    List<dynamic> pays = detail['pays'] ?? [];
    List<dynamic> cons = detail['cons'] ?? [];

    // Calculate max length to iterate safely
    int count = [dues.length, pays.length, cons.length].reduce((a, b) => a > b ? a : b);

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.05), blurRadius: 10)],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text("Financial Allocation", style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, fontFamily: 'Sora')),
          const Divider(height: 25),

          // Header
          Container(
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
            decoration: BoxDecoration(color: Colors.grey.shade100, borderRadius: BorderRadius.circular(8)),
            child: const Row(
              children: [
                Expanded(flex: 2, child: Text("Due ID", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11))),
                Expanded(flex: 2, child: Text("Paid", textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11))),
                Expanded(flex: 2, child: Text("Cons", textAlign: TextAlign.right, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11))),
              ],
            ),
          ),
          const SizedBox(height: 10),

          // Dynamic List
          if (count > 0)
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: count,
              separatorBuilder: (ctx, i) => const Divider(height: 15, color: Colors.black12),
              itemBuilder: (context, index) {
                String d = index < dues.length ? dues[index].toString() : "-";
                String p = index < pays.length ? "₹${pays[index]}" : "-";
                String c = index < cons.length ? "₹${cons[index]}" : "-";

                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4.0, vertical: 4),
                  child: Row(
                    children: [
                      Expanded(flex: 2, child: Text(d, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12))),
                      Expanded(flex: 2, child: Text(p, textAlign: TextAlign.center, style: const TextStyle(color: Colors.green, fontWeight: FontWeight.bold, fontSize: 12))),
                      Expanded(flex: 2, child: Text(c, textAlign: TextAlign.right, style: const TextStyle(color: Colors.redAccent, fontSize: 12))),
                    ],
                  ),
                );
              },
            )
          else
            const Center(child: Padding(
              padding: EdgeInsets.all(10.0),
              child: Text("No transaction history", style: TextStyle(color: Colors.grey)),
            )),

          // Footer Totals (Optional based on JSON 'balance')
          if (detail['balance'] != null)
            Padding(
              padding: const EdgeInsets.only(top: 15.0),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  const Text("Current Balance: ", style: TextStyle(fontWeight: FontWeight.bold)),
                  Text("₹${detail['balance']}", style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.red, fontSize: 16)),
                ],
              ),
            )
        ],
      ),
    );
  }

  Widget _buildInfoCard(String title, List<Widget> children) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20), boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.05), blurRadius: 10)]),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold, fontFamily: 'Sora', color: Colors.black87)),
          const SizedBox(height: 4),
          Container(width: 30, height: 3, decoration: BoxDecoration(color: const Color(0xFFFFD600), borderRadius: BorderRadius.circular(2))),
          const SizedBox(height: 15),
          ...children,
        ],
      ),
    );
  }

  Widget _buildRow(String label, String value, {bool isBold = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6.0),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: const TextStyle(color: Colors.grey, fontSize: 12, fontFamily: 'Sora', fontWeight: FontWeight.w500)),
          const SizedBox(width: 10),
          Expanded(child: Text(value, textAlign: TextAlign.right, style: TextStyle(fontWeight: isBold ? FontWeight.bold : FontWeight.w600, fontSize: 13, fontFamily: 'Sora', color: Colors.black87))),
        ],
      ),
    );
  }

  String _formatDate(String? dateStr) {
    if (dateStr == null) return "-";
    if (dateStr.contains("T")) return dateStr.split("T")[0];
    return dateStr;
  }
}