import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:file_saver/file_saver.dart';
import 'package:rcspos/screens/posconfigpage.dart';
import 'package:rcspos/services/posconfig_service.dart';

class PdfExportService {
  
  static Future<void> exportOrdersPdf(
    BuildContext context,
    List<Map<String, dynamic>> orders,
  ) async {
    final pdf = pw.Document();
       final logoData = await rootBundle.load('assets/rcslogo.png');
    final logoImage = pw.MemoryImage(logoData.buffer.asUint8List());

final posService = POSConfigService();
final shopAddress = await posService.getShopAddress();
final shopOwner = await posService.getShopOwnerName();

// await PdfExportService.exportOrdersPdf(
//   context,
//   orders,
//   shopAddress: shopAddress,
//   shopOwner: shopOwner,
// );

    // Table headers
    final headers = [
      "Order ID",
      "Customer",
      "Phone",
      "Total Amount",
      "Tax",
      "Payment Method",
      "Paid Amount",
      "Date"
    ];

    // Table data
    final data = orders.map((order) {
      final orderDate = DateTime.parse(order['date'] ?? order['timestamp']);

      return [
        order['order_id']?.toString() ?? "",
        order['customer_name']?.toString() ?? "",
        order['customer_phone']?.toString() ?? "",
        (order['total'] ?? 0.0).toStringAsFixed(2),
        (order['tax'] ?? 0.0).toStringAsFixed(2),
        order['payment_method']?.toString() ?? "",
        (order['paid_amount'] ?? 0.0).toStringAsFixed(2),
        DateFormat('dd-MM-yyyy hh:mm a').format(orderDate),
      ];
    }).toList();

    // Add content to PDF
    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,

header: (pw.Context context) {
  final now = DateFormat('dd-MM-yyyy hh:mm a').format(DateTime.now());
  return pw.Column(
    children: [
      pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        crossAxisAlignment: pw.CrossAxisAlignment.center,
        children: [
          // ✅ Left: Shop Address
          pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text("Shop Address:", style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold)),
              pw.Text(shopAddress, style: pw.TextStyle(fontSize: 9)),
              pw.Text("Owner: $shopOwner", style: pw.TextStyle(fontSize: 9)),
            ],
          ),

          // Center logosss
          pw.Image(logoImage, width: 100, height: 50),

          // Right text
          pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.end,
            children: [
              // pw.Text("The Mall System", style: pw.TextStyle(fontSize: 9)),
              pw.Text("RCS POS", style: pw.TextStyle(fontSize: 9)),
              pw.Text("Generated on", style: pw.TextStyle(fontSize: 9)),
              pw.Text("$now",style: pw.TextStyle(fontSize: 9))
            ],
          ),
        ],
      ),

      pw.Divider(thickness: 1, color: PdfColors.black),
      pw.SizedBox(height: 1),

      // Title
      pw.Text(
        "ORDERS REPORT",
        style: pw.TextStyle(
          fontSize: 12,
          fontWeight: pw.FontWeight.bold,
        ),
        textAlign: pw.TextAlign.center,
      ),

      pw.SizedBox(height: 1),
    ],
  );
},

        build: (pw.Context context) => [
         
          pw.SizedBox(height: 10),
          pw.Table.fromTextArray(
            headers: headers,
            data: data,
            border: pw.TableBorder.all(width: 0.9, color: PdfColors.grey),
            headerStyle: pw.TextStyle(
              fontWeight: pw.FontWeight.bold,
              fontSize: 10,
            ),
            headerDecoration: const pw.BoxDecoration(color: PdfColors.grey300),
            cellStyle: const pw.TextStyle(fontSize: 9),
            cellHeight: 20,
            columnWidths: {
              0: const pw.FixedColumnWidth(80),
              1: const pw.FixedColumnWidth(80),
              2: const pw.FixedColumnWidth(85),
              3: const pw.FixedColumnWidth(80),
              4: const pw.FixedColumnWidth(80),
              5: const pw.FixedColumnWidth(80),
              6: const pw.FixedColumnWidth(80),
              7: const pw.FixedColumnWidth(90),
            },
            cellAlignments: {
              0: pw.Alignment.centerLeft,
              1: pw.Alignment.centerLeft,
              2: pw.Alignment.centerLeft,
              3: pw.Alignment.centerLeft,
              4: pw.Alignment.centerLeft,
              5: pw.Alignment.centerLeft,
              6: pw.Alignment.centerLeft,
              7: pw.Alignment.centerLeft,
            },
          )
        ],

        footer: (pw.Context context) {
  final now = DateFormat('dd-MM-yyyy hh:mm a').format(DateTime.now());
  return pw.Container(
    margin: const pw.EdgeInsets.only(top: 10),
    child: pw.Row(
      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
      children: [
        pw.Text(
          'Page ${context.pageNumber} of ${context.pagesCount}',
          style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700),
        ),
        pw.Text(
          'Generated on $now',
          style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700),
        ),
      ],
    ),
  );
},


  ),
    );

    // Save PDF locally
    final bytes = await pdf.save();
    final directory = await getApplicationDocumentsDirectory();
    final path =
        "${directory.path}/orders_${DateFormat('ddMMyyyy_HHmmss').format(DateTime.now())}.pdf";
    final file = File(path);
    await file.writeAsBytes(bytes);

    // Save with FileSaver
    await FileSaver.instance.saveFile(
      name: "orders_${DateFormat('ddMMyyyy_HHmmss').format(DateTime.now())}",
      bytes: Uint8List.fromList(bytes),
      mimeType: MimeType.pdf,
    );

    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Orders exported to PDF: $path')),
      );
    }
  }
}
